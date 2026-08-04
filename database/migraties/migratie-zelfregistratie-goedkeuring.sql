-- UITGEVOERD op 2026-08-04.
-- ============================================================
-- Migratie: zelfregistratie met goedkeuring door een beheerder
-- ============================================================
--
-- AANLEIDING
--   Een nieuwe lesgever moet zelf een account kunnen aanmaken met al zijn
--   gegevens. Dat account krijgt pas toegang nadat een beheerder het
--   goedkeurt.
--
-- WAAROM DIT MEER IS DAN EEN VLAGGETJE
--   Zelfregistratie opent de deur voor iedereen met het webadres. Twee
--   bestaande gaten worden daardoor van theoretisch naar uitbuitbaar:
--
--   1. maak_profiel_bij_registratie() nam de rol over uit
--      raw_user_meta_data. Die metadata komt uit de browser van wie zich
--      registreert, dus kon iemand zich met rol 'admin' aanmelden.
--
--   2. De policy "Profiel: eigen bijwerken" is rijgebonden (id =
--      auth.uid()) zonder kolombeperking. Een gewone lesgever kon dus met
--      een rechtstreekse API-oproep zijn eigen rol op 'admin' zetten.
--
--   Beide worden hier gedicht. Zonder deel 2 en 3 is deel 1 zinloos.
--
-- ============================================================


-- ── DEEL 1: goedkeuringsstatus ──────────────────────────────────
--
-- Aparte kolom in plaats van 'actief' hergebruiken. Die twee betekenen
-- iets anders: 'actief' is het aan/uit zetten van een bestaand teamlid,
-- goedkeuring gaat over een aanvraag die nog beoordeeld moet worden.
-- Samengevoegd zou je niet meer zien of iemand nooit is toegelaten of
-- juist bewust is stopgezet.
--
-- Standaard 'goedgekeurd', zodat alle bestaande profielen ongemoeid
-- blijven. Enkel de registratietrigger zet 'wacht'.

ALTER TABLE profielen
  ADD COLUMN IF NOT EXISTS goedkeuring text NOT NULL DEFAULT 'goedgekeurd';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'profielen_goedkeuring_check'
  ) THEN
    ALTER TABLE profielen
      ADD CONSTRAINT profielen_goedkeuring_check
      CHECK (goedkeuring IN ('wacht', 'goedgekeurd', 'geweigerd'));
  END IF;
END $$;

ALTER TABLE profielen
  ADD COLUMN IF NOT EXISTS aangevraagd_op    timestamptz,
  ADD COLUMN IF NOT EXISTS beoordeeld_op     timestamptz,
  ADD COLUMN IF NOT EXISTS beoordeeld_door   uuid REFERENCES profielen(id),
  ADD COLUMN IF NOT EXISTS weigeringsreden   text;

COMMENT ON COLUMN profielen.goedkeuring IS
  'wacht = aanvraag ingediend, nog niet beoordeeld; goedgekeurd = mag inloggen; '
  'geweigerd = afgewezen. Los van actief, dat een bestaand teamlid aan/uit zet.';


-- ── DEEL 2: registratietrigger niet meer de rol laten kiezen ────
--
-- De rol kwam uit metadata die de browser meestuurt. Bij zelfregistratie
-- is dat de browser van een wildvreemde. Elk nieuw account start daarom
-- als 'lesgever' met status 'wacht'; een beheerder past de rol nadien aan
-- (die heeft daar via "Profiel: admin alle bijwerken" wél recht toe).

CREATE OR REPLACE FUNCTION public.maak_profiel_bij_registratie()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO public.profielen (id, voornaam, achternaam, email, rol, goedkeuring, aangevraagd_op)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'voornaam',   'Nieuw'),
    COALESCE(NEW.raw_user_meta_data->>'achternaam', 'Teamlid'),
    NEW.email,
    -- Bewust NIET uit metadata: die is door de client te bepalen.
    'lesgever',
    'wacht',
    now()
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$function$;


-- ── DEEL 3: eigen rol en status niet zelf kunnen wijzigen ───────
--
-- RLS werkt per rij, niet per kolom: "Profiel: eigen bijwerken" laat een
-- gebruiker zijn hele eigen rij bijwerken, inclusief rol. Een trigger kan
-- wél per kolom kijken en houdt de gevoelige velden tegen.

CREATE OR REPLACE FUNCTION public.bewaak_profiel_velden()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  is_beheerder boolean;
BEGIN
  -- Wijzigingen buiten een gebruikerssessie (triggers, service_role,
  -- SQL-editor) laten we door: die komen niet uit een browser.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT rol IN ('admin', 'coordinator') INTO is_beheerder
    FROM public.profielen WHERE id = auth.uid();

  IF COALESCE(is_beheerder, false) THEN
    RETURN NEW;
  END IF;

  -- Geen beheerder: de gevoelige velden blijven wat ze waren.
  NEW.rol             := OLD.rol;
  NEW.actief          := OLD.actief;
  NEW.goedkeuring     := OLD.goedkeuring;
  NEW.beoordeeld_op   := OLD.beoordeeld_op;
  NEW.beoordeeld_door := OLD.beoordeeld_door;
  NEW.weigeringsreden := OLD.weigeringsreden;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS bewaak_profiel_velden_trigger ON profielen;
CREATE TRIGGER bewaak_profiel_velden_trigger
  BEFORE UPDATE ON profielen
  FOR EACH ROW EXECUTE FUNCTION public.bewaak_profiel_velden();


-- ── DEEL 4: uitnodigingen blijven werken ────────────────────────
--
-- Wie via een uitnodigingslink binnenkomt, is al door een beheerder
-- uitgenodigd en hoeft niet opnieuw goedgekeurd te worden. Maar door
-- deel 2 en 3 kan die gebruiker zijn eigen rol niet meer zetten.
--
-- Deze functie doet dat server-side: ze controleert het token tegen de
-- uitnodigingentabel en past pas daarna rol en goedkeuring toe. Het
-- token is dus de enige weg naar een andere rol dan 'lesgever'.

CREATE OR REPLACE FUNCTION public.verzilver_uitnodiging(p_token text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  uitn record;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Niet ingelogd.';
  END IF;

  SELECT * INTO uitn FROM public.uitnodigingen
   WHERE token = p_token
     AND COALESCE(gebruikt, false) = false
     AND (vervalt_op IS NULL OR vervalt_op > now())
   LIMIT 1;

  IF uitn IS NULL THEN
    RAISE EXCEPTION 'Uitnodiging ongeldig of verlopen.';
  END IF;

  -- Het e-mailadres moet overeenkomen: anders zou iemand met een
  -- onderschept token een account op een ander adres kunnen opwaarderen.
  IF lower(uitn.email) IS DISTINCT FROM
     lower((SELECT email FROM public.profielen WHERE id = auth.uid())) THEN
    RAISE EXCEPTION 'Uitnodiging hoort bij een ander e-mailadres.';
  END IF;

  UPDATE public.profielen
     SET rol              = uitn.rol,
         goedkeuring      = 'goedgekeurd',
         beoordeeld_op    = now(),
         uitgenodigd_door = uitn.uitgenodigd_door
   WHERE id = auth.uid();

  UPDATE public.uitnodigingen SET gebruikt = true WHERE id = uitn.id;

  RETURN uitn.rol;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.verzilver_uitnodiging(text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.verzilver_uitnodiging(text) FROM anon;
REVOKE EXECUTE ON FUNCTION public.verzilver_uitnodiging(text) FROM authenticated;
GRANT  EXECUTE ON FUNCTION public.verzilver_uitnodiging(text) TO authenticated;


-- ── DEEL 5: wachtende accounts zien niets ───────────────────────
--
-- Het inlogscherm weigert een wachtend account, maar dat is enkel de
-- voorkant. eigen_rol() teruggeven als NULL zorgt dat elke policy die op
-- de rol steunt óók dichtvalt, en de kampen-policy laat opengezette
-- kampen enkel nog aan goedgekeurde gebruikers zien.

CREATE OR REPLACE FUNCTION public.eigen_rol()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT rol FROM public.profielen
   WHERE id = auth.uid()
     AND goedkeuring = 'goedgekeurd'
     AND COALESCE(actief, true);
$function$;

ALTER POLICY "Kampen: lesgever eigen zien"
  ON kampen
  USING (
    eigen_rol() IN ('admin', 'coordinator')
    OR id IN (
      SELECT kamp_id FROM kamp_lesgevers WHERE lesgever_id = auth.uid()
    )
    OR (
      beschikbaarheid_open = true
      AND EXISTS (
        SELECT 1 FROM profielen
         WHERE id = auth.uid()
           AND goedkeuring = 'goedgekeurd'
           AND COALESCE(actief, true)
      )
    )
  );


-- ── CONTROLE ────────────────────────────────────────────────────
--
-- Verwacht: alle bestaande profielen staan op 'goedgekeurd'.
--   SELECT goedkeuring, count(*) FROM profielen GROUP BY goedkeuring;
--
-- Verwacht: de trigger staat er.
--   SELECT tgname FROM pg_trigger WHERE tgname = 'bewaak_profiel_velden_trigger';
--
-- Verwacht: false, false, true.
--   SELECT has_function_privilege('anon',          'public.verzilver_uitnodiging(text)', 'EXECUTE'),
--          has_function_privilege('public',        'public.verzilver_uitnodiging(text)', 'EXECUTE'),
--          has_function_privilege('authenticated', 'public.verzilver_uitnodiging(text)', 'EXECUTE');


-- ── NAGEKOMEN: motivatie bij een aanvraag ───────────────────────
--
-- Apart toegepast op 2026-08-04, hier bijgevoegd zodat dit bestand de
-- volledige wijziging beschrijft. Wie zich zelf aanmeldt kan een korte
-- toelichting meegeven; die helpt de beheerder bij het beoordelen.

ALTER TABLE profielen ADD COLUMN IF NOT EXISTS motivatie text;

COMMENT ON COLUMN profielen.motivatie IS
  'Vrije toelichting die iemand meegeeft bij een zelfregistratie-aanvraag. Helpt de beheerder bij het beoordelen.';

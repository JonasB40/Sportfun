-- UITGEVOERD op 2026-08-04.
-- ============================================================
-- Migratie: vervoermiddel per locatie + locatielijst voor lesgevers
-- ============================================================
--
-- AANLEIDING
--   De lesgever moet zelf zijn afstand tot elke kamplocatie kunnen
--   doorgeven én of hij met de fiets of de auto komt. Dat bepaalt het
--   kilometertarief (fiets € 0,37 vs auto € 0,4761) en vult voortaan
--   automatisch het contract, zodat de beheerder dat niet meer per
--   contract handmatig moet invullen.
--
-- WAT ER AL WAS
--   profielen.kilometers_per_locatie (jsonb) bestond al en werd door
--   genereerContractAutomatisch() gebruikt om de kilometers te berekenen
--   (afstand enkele reis x 2 x aantal gewerkte dagen). Er was alleen
--   nergens een scherm om die waarden in te vullen -- ook de beheerder
--   kreeg enkel een alleen-lezen tabel te zien. In de praktijk stond de
--   kolom dan ook bij élk profiel leeg.
--
-- DEEL 1 — vervoermiddel per locatie
--
--   Een aparte kolom in plaats van kilometers_per_locatie uit te breiden
--   naar objecten. Die kolom wordt al gelezen door bestaande code; van
--   {"Sombeke": 12} naar {"Sombeke": {"km": 12}} zou die stilzwijgend
--   laten breken. Twee losse maps blijven achterwaarts compatibel.
--
--   Vorm:  {"Sombeke": "fiets", "Hamme": "auto"}
--   Ontbreekt een locatie, dan valt de code terug op auto.

ALTER TABLE profielen
  ADD COLUMN IF NOT EXISTS vervoer_per_locatie jsonb NOT NULL DEFAULT '{}'::jsonb;

COMMENT ON COLUMN profielen.vervoer_per_locatie IS
  'Vervoermiddel per kamplocatie: {"Sombeke":"fiets","Hamme":"auto"}. '
  'Bepaalt het kilometertarief in het contract. Ontbreekt een locatie, dan geldt auto.';


-- DEEL 2 — locatielijst opvraagbaar maken
--
--   Om zijn afstanden in te vullen heeft de lesgever de lijst kamplocaties
--   nodig. De RLS-policy "Kampen: lesgever eigen zien" laat hem enkel
--   kampen lezen waaraan hij gekoppeld is of die opengesteld zijn, dus
--   SELECT DISTINCT locatie FROM kampen geeft hem een onvolledige lijst.
--
--   Het alternatief -- de policy verruimen zodat iedereen alle kampen mag
--   lezen -- geeft veel meer weg dan nodig (adressen, noodcontacten,
--   datums). Deze functie geeft alleen de locatienamen terug en niets
--   anders. SECURITY DEFINER omzeilt RLS binnen de functie; de GRANT
--   bepaalt wie ze mag aanroepen.

CREATE OR REPLACE FUNCTION public.kamp_locaties()
RETURNS setof text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT DISTINCT locatie
    FROM public.kampen
   WHERE locatie IS NOT NULL AND btrim(locatie) <> ''
   ORDER BY locatie;
$$;

-- Enkel ingelogde gebruikers. anon (niet-ingelogde bezoekers) heeft hier
-- niets te zoeken; PUBLIC krijgt in Postgres standaard EXECUTE, en Supabase
-- geeft anon en authenticated daarnaast een eigen grant. Alle drie moeten
-- dus expliciet ingetrokken worden voor we gericht teruggeven.
REVOKE EXECUTE ON FUNCTION public.kamp_locaties() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.kamp_locaties() FROM anon;
REVOKE EXECUTE ON FUNCTION public.kamp_locaties() FROM authenticated;
GRANT  EXECUTE ON FUNCTION public.kamp_locaties() TO authenticated;


-- ── CONTROLE ────────────────────────────────────────────────────
--
-- Verwacht: de kolom bestaat en staat overal op {}.
--   SELECT count(*) FILTER (WHERE vervoer_per_locatie = '{}'::jsonb) AS leeg,
--          count(*) AS totaal FROM profielen;
--
-- Verwacht: vijf locaties (Hamme, Sint Franciscus school, Sint-Niklaas,
-- Sombeke, Waasmunster).
--   SELECT * FROM kamp_locaties();
--
-- Verwacht: false, false, true -- anon mag niet, authenticated wel.
--   SELECT has_function_privilege('anon',          'public.kamp_locaties()', 'EXECUTE'),
--          has_function_privilege('public',        'public.kamp_locaties()', 'EXECUTE'),
--          has_function_privilege('authenticated', 'public.kamp_locaties()', 'EXECUTE');

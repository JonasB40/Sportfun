-- UITGEVOERD op 2026-08-04.
-- ============================================================
-- Migratie: activiteitenthema's beheerbaar maken
-- ============================================================
--
-- AANLEIDING
--   De beheerder moet zelf thema's kunnen toevoegen bij activiteiten.
--   Tot nu toe stonden er vijf vaste thema's hardgecodeerd op drie
--   plaatsen in de frontend: themaLabel() en bouwFicheFormulier() in
--   js/fiches.js, plus de filterlijst in fiches.html. Een thema toevoegen
--   vroeg dus een codewijziging op drie plekken tegelijk.
--
-- AANPAK
--   activiteiten_fiches.thema blijft een vrije tekstkolom met de sleutel
--   erin ('waterspelen'). Er komt geen foreign key bij: bestaande fiches
--   zouden dan breken zodra iemand een thema verwijdert, en een fiche
--   met een verweesd thema is minder erg dan een fiche die niet meer
--   opslaat. De frontend valt terug op de ruwe sleutel als er geen
--   thema-rij (meer) bij hoort.

CREATE TABLE IF NOT EXISTS activiteit_themas (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sleutel       text UNIQUE NOT NULL,
  naam          text NOT NULL,
  emoji         text,
  volgorde      integer NOT NULL DEFAULT 0,
  aangemaakt_op timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE activiteit_themas IS
  'Beheerbare lijst thema''s voor activiteitenfiches. sleutel komt overeen '
  'met activiteiten_fiches.thema; er is bewust geen foreign key.';
COMMENT ON COLUMN activiteit_themas.sleutel IS
  'Technische sleutel zoals opgeslagen in activiteiten_fiches.thema, bv. waterspelen.';


-- ── De vijf bestaande thema's overnemen ─────────────────────────
--
-- Exact dezelfde sleutels en labels als de hardgecodeerde lijst, zodat
-- de 12 bestaande fiches hun thema behouden.

INSERT INTO activiteit_themas (sleutel, naam, emoji, volgorde) VALUES
  ('waterspelen',         'Waterspelen',           '💧', 1),
  ('balspelen',           'Balspelen',             '⚽', 2),
  ('tikspellen',          'Tikspellen',            '🏃', 3),
  ('estafettes',          'Estafettes',            '🏁', 4),
  ('rustig_concentratie', 'Rustig / Concentratie', '🧩', 5)
ON CONFLICT (sleutel) DO NOTHING;


-- ── Toegang ─────────────────────────────────────────────────────
--
-- Iedereen die ingelogd is mag de lijst lezen -- lesgevers zien thema's
-- op fiches en filteren erop. Alleen beheerders en coördinatoren mogen
-- ze wijzigen.

ALTER TABLE activiteit_themas ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Themas: ingelogd lezen"       ON activiteit_themas;
DROP POLICY IF EXISTS "Themas: beheerder schrijven"  ON activiteit_themas;

CREATE POLICY "Themas: ingelogd lezen"
  ON activiteit_themas FOR SELECT
  USING (auth.uid() IS NOT NULL);

CREATE POLICY "Themas: beheerder schrijven"
  ON activiteit_themas FOR ALL
  USING (eigen_rol() IN ('admin', 'coordinator'))
  WITH CHECK (eigen_rol() IN ('admin', 'coordinator'));


-- ── CONTROLE ────────────────────────────────────────────────────
--
-- Verwacht: vijf rijen, in deze volgorde.
--   SELECT sleutel, naam, emoji, volgorde FROM activiteit_themas ORDER BY volgorde;
--
-- Verwacht: geen enkele rij -- elk thema op een fiche bestaat in de lijst.
--   SELECT DISTINCT f.thema FROM activiteiten_fiches f
--    WHERE f.thema IS NOT NULL
--      AND NOT EXISTS (SELECT 1 FROM activiteit_themas t WHERE t.sleutel = f.thema);

-- UITGEVOERD op 2026-08-04.
-- ============================================================
-- Migratie: reisafstand en vervoermiddel per kamp
-- ============================================================
--
-- AANLEIDING
--   De lesgever gaf zijn afstand eerder per LOCATIE op, in
--   profielen.kilometers_per_locatie. Dat werkt niet goed genoeg: twee
--   kampen op dezelfde plaats kunnen een andere reis betekenen, en de
--   lesgever zag enkel een kale plaatsnaam zonder te weten voor welk
--   kamp hij zat in te vullen.
--
--   Nu vult hij het per kamp in, met de kampnaam en locatie erbij.
--
-- WAAROM OP kamp_lesgevers
--   Die tabel legt de combinatie lesgever x kamp al vast. Een aparte
--   tabel zou dezelfde sleutel nog eens herhalen.
--
-- De oude kolommen kilometers_per_locatie en vervoer_per_locatie blijven
-- voorlopig staan. Ze worden nergens meer gelezen, maar weggooien kan
-- altijd nog; terugdraaien niet.

ALTER TABLE kamp_lesgevers
  ADD COLUMN IF NOT EXISTS kilometers numeric(6,1),
  ADD COLUMN IF NOT EXISTS vervoer    text;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'kamp_lesgevers_vervoer_check') THEN
    ALTER TABLE kamp_lesgevers ADD CONSTRAINT kamp_lesgevers_vervoer_check
      CHECK (vervoer IS NULL OR vervoer IN ('auto', 'fiets'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'kamp_lesgevers_kilometers_check') THEN
    ALTER TABLE kamp_lesgevers ADD CONSTRAINT kamp_lesgevers_kilometers_check
      CHECK (kilometers IS NULL OR (kilometers >= 0 AND kilometers <= 500));
  END IF;
END $$;

COMMENT ON COLUMN kamp_lesgevers.kilometers IS
  'Afstand thuis-kamp voor de heenreis, in kilometer, door de lesgever zelf opgegeven. Het contract rekent heen en terug.';
COMMENT ON COLUMN kamp_lesgevers.vervoer IS
  'auto of fiets. Bepaalt het kilometertarief in het contract.';

-- De lesgever moet zijn eigen reisgegevens kunnen bewaren. De bestaande
-- policy liet enkel beheerders schrijven op deze tabel.
DROP POLICY IF EXISTS "KampLesgevers: eigen reisgegevens bijwerken" ON kamp_lesgevers;
CREATE POLICY "KampLesgevers: eigen reisgegevens bijwerken"
  ON kamp_lesgevers FOR UPDATE
  USING (lesgever_id = auth.uid())
  WITH CHECK (lesgever_id = auth.uid());

-- ── CONTROLE ────────────────────────────────────────────────────
--   SELECT column_name FROM information_schema.columns
--    WHERE table_name='kamp_lesgevers' AND column_name IN ('kilometers','vervoer');

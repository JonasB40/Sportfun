-- UITGEVOERD op 2026-08-04.
-- ============================================================
-- Migratie: lesgevers mogen opengezette kampen zien, ook zonder koppeling
-- ============================================================
--
-- AANLEIDING
--   Een admin zette de beschikbaarheid open voor "STEMazing nov 26"
--   (beschikbaarheid_open = true), maar de lesgever zag het kamp niet
--   op haar Beschikbaarheidspagina. Een ander kamp waar ze WEL al aan
--   gekoppeld was ("STEMazing aug 26" — inmiddels weer gesloten) toonde
--   zich wel, wat de tegenstelling blootlegde.
--
-- OORZAAK
--   De RLS-policy "Kampen: lesgever eigen zien" laat een lesgever enkel
--   kampen lezen waaraan hij al gekoppeld is:
--
--     id IN (SELECT kamp_id FROM kamp_lesgevers WHERE lesgever_id = auth.uid())
--
--   Er staat geen uitzondering voor beschikbaarheid_open. De applicatie
--   in planner.js (haalToekomstigeKampenMetBeschikbaarheidOp) filtert wél
--   correct op beschikbaarheid_open = true, maar de database geeft de rij
--   al niet door vóór die filter ooit wordt toegepast — precies het kamp
--   dat opengezet wordt om NIEMAND nog gekoppeld te hebben, is het kamp
--   dat de policy verbergt. Dat ondermijnt de hele flow: beschikbaarheid
--   vooraf opvragen om te bepalen wíé je koppelt.
--
--   Deze strikte policy staat zo in schema.sql (het originele, verouderde
--   schema — zie de waarschuwing in de README). migraties/fix-rls.sql
--   had ooit een ruimere policy ("Kampen: ingelogd lezen": elke ingelogde
--   gebruiker leest alle kampen), maar op de huidige database staat weer
--   de strikte versie uit schema.sql. Vermoedelijk is schema.sql op enig
--   moment opnieuw uitgevoerd en heeft dat de fix ongedaan gemaakt.
--
-- DE FIX
--   Niet zomaar terug naar de brede policy van fix-rls.sql (die toont
--   ALLE kampen aan iedereen, ook gesloten en toekomstige kampen die nog
--   niet gedeeld moeten worden). In plaats daarvan een precieze aanvulling
--   die exact het gat dicht dat de app zelf al veronderstelt: een derde
--   voorwaarde voor beschikbaarheid_open = true.
-- ============================================================

ALTER POLICY "Kampen: lesgever eigen zien"
  ON kampen
  USING (
    eigen_rol() IN ('admin', 'coordinator')
    OR id IN (
      SELECT kamp_id FROM kamp_lesgevers WHERE lesgever_id = auth.uid()
    )
    OR beschikbaarheid_open = true
  );


-- ── CONTROLE ────────────────────────────────────────────────────
--
-- Verwacht: de nieuwe voorwaarde staat erbij.
--   SELECT qual FROM pg_policies
--    WHERE schemaname = 'public' AND tablename = 'kampen'
--      AND policyname = 'Kampen: lesgever eigen zien';
--
-- Test als lesgever (in de app, ingelogd als niet-beheerder): open een
-- kamp waaraan je niet gekoppeld bent voor beschikbaarheid, en controleer
-- dat het nu verschijnt op de Beschikbaarheidspagina.

-- ============================================================
-- Migratie: kilometertarief naar € 0,4761 (1/7/2026 – 30/6/2027)
-- ============================================================
--
-- AANLEIDING
--   Drie bronnen spraken elkaar tegen:
--     financieel.js        0,4449   "autotarief 1/7/2025 – 30/6/2026"
--     migratie-km-tarief-2026.sql   0,4449
--     financiele_limieten  0,4361   <- kwam met geen enkele periode overeen
--
--   De database wint: haalLimietenOp() leest daaruit en gebruikt de
--   constante alleen als terugval. Er werd dus met 0,4361 gerekend.
--
-- HET JUISTE TARIEF
--   De kilometervergoeding voor vrijwilligers loopt van 1 juli tot
--   30 juni, niet per kalenderjaar:
--     1/7/2024 – 30/6/2025   € 0,4415
--     1/7/2025 – 30/6/2026   € 0,4449
--     1/7/2026 – 30/6/2027   € 0,4761
--   Bron: Vlaams Steunpunt Vrijwilligerswerk.
--
--   Alle kampen van 2026 starten op of na 1 juli, dus voor elk lopend
--   contract geldt € 0,4761.
--
-- DEEL 1 is al uitgevoerd op 4 augustus 2026.
-- DEEL 2 moet nog; voer dat uit in de SQL-editor.
-- ============================================================


-- ── DEEL 1: limieten (REEDS UITGEVOERD) ─────────────────────────
--
-- max_per_jaar stond op 1761,00 terwijl het wettelijke plafond
-- 1760,83 is — 17 cent te soepel.

UPDATE financiele_limieten
   SET km_tarief    = 0.4761,
       max_per_jaar = 1760.83
 WHERE jaar = 2026;


-- ── DEEL 2: bestaande contracten (NOG UIT TE VOEREN) ────────────
--
-- Tien contracten staan op 0,4449, het tarief dat op 30 juni afliep,
-- terwijl hun kampen op of na 1 juli starten. Acht daarvan hebben
-- kilometers en zijn dus te laag berekend: samen 762,40 km, wat
-- € 339,19 opleverde in plaats van € 362,98 — € 23,79 te weinig.
--
-- Geen enkel contract is ondertekend of uitbetaald, dus dit is nog
-- zuiver recht te zetten zonder documenten opnieuw te moeten opmaken.
-- De WHERE-voorwaarden bewaken dat: raakt het contract intussen wel
-- ondertekend of betaald, dan blijft het ongemoeid en moet je het
-- handmatig bekijken.
--
-- Het contract op 0,3700 blijft staan: dat is het fietstarief.

UPDATE contracten
   SET km_tarief     = 0.4761,
       totaal_bedrag = round(
         vergoeding_per_dag * aantal_dagen
       + vergoeding_per_dag * (coalesce(voorbereidingsdag_dagen, 0)
                             + coalesce(opruimdag_dagen, 0)
                             + coalesce(opleidingsdag_dagen, 0)
                             + coalesce(evaluatiemoment_dagen, 0))
       + kilometers * 0.4761, 2)
 WHERE km_tarief   = 0.4449
   AND ondertekend = false
   AND coalesce(betaald, false) = false;


-- ── CONTROLE ────────────────────────────────────────────────────
--
-- Verwacht: enkel nog 0,4761 en het fietstarief 0,3700.
--   SELECT km_tarief, count(*) FROM contracten GROUP BY km_tarief;
--
-- Verwacht: geen enkele rij (elk totaal klopt met de formule).
--   SELECT id FROM contracten
--    WHERE totaal_bedrag IS DISTINCT FROM round(
--            vergoeding_per_dag * aantal_dagen
--          + vergoeding_per_dag * (coalesce(voorbereidingsdag_dagen,0)
--                                + coalesce(opruimdag_dagen,0)
--                                + coalesce(opleidingsdag_dagen,0)
--                                + coalesce(evaluatiemoment_dagen,0))
--          + kilometers * km_tarief, 2);
--
-- Verwacht: niemand boven het jaarplafond van 1760,83. Let op dat het
-- km-deel daar NIET in meetelt.
--   SELECT lesgever_id,
--          round(sum(vergoeding_per_dag * aantal_dagen
--                  + vergoeding_per_dag * (coalesce(voorbereidingsdag_dagen,0)
--                                        + coalesce(opruimdag_dagen,0)
--                                        + coalesce(opleidingsdag_dagen,0)
--                                        + coalesce(evaluatiemoment_dagen,0))), 2) AS forfait
--     FROM contracten GROUP BY lesgever_id HAVING sum(...) > 1760.83;


-- ── VOLGEND JAAR ────────────────────────────────────────────────
--
-- Op 1 juli 2027 verspringt het tarief opnieuw. Werk dan zowel deze
-- tabel als KM_TARIEF_2026 in public/js/financieel.js bij. Die twee
-- horen altijd gelijk te lopen.

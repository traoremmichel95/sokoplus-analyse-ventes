-- =============================================================================
-- SokoPlus Distribution — Étape SQL 5 : contrôler le nettoyage
-- Un analyste senior prouve que ses chiffres sont justes AVANT de les présenter.
-- Ce script ne fait que LIRE : il ne modifie rien.
-- =============================================================================

-- 1. Ce que le nettoyage a retiré, étape par étape
SELECT 1 AS ordre, 'clients bruts' AS etape, COUNT(*) AS nb FROM raw.clients
UNION ALL SELECT 2, 'clients uniques',       COUNT(*) FROM clean.dim_client
UNION ALL SELECT 3, 'commandes brutes',      COUNT(*) FROM raw.commandes
UNION ALL SELECT 4, 'commandes rattachées',  COUNT(*) FROM clean.commandes
UNION ALL SELECT 5, 'commandes livrées',     COUNT(*) FROM clean.commandes WHERE statut = 'Livrée'
UNION ALL SELECT 6, 'lignes brutes',         COUNT(*) FROM raw.lignes_commande
UNION ALL SELECT 7, 'lignes sans doublon',   COUNT(DISTINCT ligne_id) FROM raw.lignes_commande
UNION ALL SELECT 8, 'lignes retenues',       COUNT(*) FROM clean.fact_ventes
ORDER BY ordre;
-- ✅ attendu : 914 -> 900 clients ; 14 226 -> 14 217 -> 13 201 commandes ;
--              35 517 -> 35 367 -> 32 641 lignes


-- 2. Il ne reste que 6 villes, 3 canaux et 3 statuts
SELECT 'ville' AS colonne, ville AS valeur, COUNT(*) AS nb FROM clean.dim_client GROUP BY ville
UNION ALL SELECT 'canal',  canal,  COUNT(*) FROM clean.commandes GROUP BY canal
UNION ALL SELECT 'statut', statut, COUNT(*) FROM clean.commandes GROUP BY statut
ORDER BY colonne, valeur;
-- ✅ attendu : 12 lignes (3 canaux + 3 statuts + 6 villes)

-- 2 bis. Chaque ville correspond à un seul pays
SELECT ville, COUNT(DISTINCT pays) AS nb_pays
FROM clean.dim_client
GROUP BY ville
HAVING COUNT(DISTINCT pays) > 1;
-- ✅ attendu : 0 ligne


-- 3. Aucune date vide, et la bonne période
SELECT COUNT(*) FILTER (WHERE date_commande IS NULL) AS dates_vides,
       MIN(date_commande)                            AS premiere_date,
       MAX(date_commande)                            AS derniere_date
FROM clean.fact_ventes;
-- ✅ attendu : 0 vide, du 01/01/2025 au 31/12/2026


-- 4. CA brut − remises = CA net, et CA net − coût = marge
-- Chaque montant est arrondi au centime : on tolère 0,01 $ d'écart par ligne.
SELECT COUNT(*) FILTER (WHERE ABS(ca_brut - montant_remise - ca_net) > 0.01) AS ecarts_ca_net,
       COUNT(*) FILTER (WHERE ABS(ca_net - cout_total - marge_brute) > 0.01) AS ecarts_marge,
       COUNT(*) FILTER (WHERE ca_net IS NULL OR marge_brute IS NULL)         AS montants_vides
FROM clean.fact_ventes;
-- ✅ attendu : 0, 0, 0


-- 5. Les chiffres de référence par année
-- COUNT(DISTINCT ...) : une commande contient plusieurs lignes.
SELECT EXTRACT(YEAR FROM date_commande)::INT              AS annee,
       ROUND(SUM(ca_net))                                 AS ca_net,
       ROUND(SUM(marge_brute))                            AS marge_brute,
       ROUND(100 * SUM(marge_brute) / SUM(ca_net), 2)     AS taux_marge_pct,
       COUNT(DISTINCT commande_id)                        AS nb_commandes
FROM clean.fact_ventes
GROUP BY 1
ORDER BY 1;
-- ✅ attendu : CA net 2025 = 1 750 572 · CA net 2026 = 2 166 163


-- 6. Verdict : la comparaison avec les chiffres de référence du projet
WITH mesures AS (
    SELECT 'clients uniques' AS controle, 900 AS attendu,
           (SELECT COUNT(*) FROM clean.dim_client)::NUMERIC AS obtenu
    UNION ALL
    SELECT 'lignes retenues', 32641, (SELECT COUNT(*) FROM clean.fact_ventes)
    UNION ALL
    SELECT 'CA net 2025', 1750572,
           (SELECT ROUND(SUM(ca_net)) FROM clean.fact_ventes WHERE date_commande <  '2026-01-01')
    UNION ALL
    SELECT 'CA net 2026', 2166163,
           (SELECT ROUND(SUM(ca_net)) FROM clean.fact_ventes WHERE date_commande >= '2026-01-01')
)
SELECT controle, attendu, obtenu,
       CASE WHEN obtenu = attendu THEN 'OK' ELSE 'ECART' END AS verdict
FROM mesures;
-- ✅ attendu : 4 fois OK

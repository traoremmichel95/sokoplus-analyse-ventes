-- =============================================================================
-- SokoPlus Distribution — Étape SQL 3 : profiler les données brutes
-- Règle d'or : on ne nettoie JAMAIS sans avoir d'abord mesuré les problèmes.
-- Ce script ne fait que LIRE le schéma raw : il ne modifie rien.
-- =============================================================================

-- 0. Combien de lignes dans chaque table brute ?
SELECT 'clients' AS table_source, COUNT(*) AS nb FROM raw.clients
UNION ALL SELECT 'commandes', COUNT(*) FROM raw.commandes
UNION ALL SELECT 'lignes_commande', COUNT(*) FROM raw.lignes_commande;
-- Résultat : 914 clients, 14 226 commandes, 35 517 lignes de commande


-- 1. Quels client_id apparaissent plusieurs fois dans raw.clients ?
-- HAVING filtre APRÈS le regroupement (WHERE filtre avant).
SELECT client_id, COUNT(*) AS nb_lignes
FROM raw.clients
GROUP BY client_id
HAVING COUNT(*) > 1
ORDER BY client_id;
-- Résultat : 14 clients en double (2 lignes chacun), donc 900 clients uniques

-- 1 bis. Les deux lignes d'un même client sont-elles identiques ?
-- Si oui, on peut garder n'importe laquelle sans perdre d'information.
SELECT COUNT(*) AS doublons_exacts
FROM (
    SELECT client_id
    FROM raw.clients
    GROUP BY client_id, nom_client, type_client, ville, pays, email, date_inscription
    HAVING COUNT(*) > 1
) AS d;
-- Résultat : 14, tous les doublons sont des copies exactes


-- 2. De combien de façons différentes les villes sont-elles écrites ?
-- Les crochets rendent visibles les espaces au début ou à la fin.
SELECT '[' || ville || ']' AS ville_ecrite, COUNT(*) AS nb
FROM raw.clients
GROUP BY ville
ORDER BY LOWER(TRIM(ville)), ville;

SELECT COUNT(DISTINCT ville)              AS ecritures_brutes,
       COUNT(DISTINCT LOWER(TRIM(ville))) AS ecritures_sans_casse_ni_espaces
FROM raw.clients;
-- Résultat : 25 écritures différentes pour 6 villes réelles.
-- LOWER + TRIM ne suffit pas : il en reste 10, à cause des abréviations
-- (Kin, Brazza) et des accents absents (Yaounde, Lome).


-- 3. Combien de clients ont un type_client vide ? Un email vide ?
-- COALESCE traite NULL comme du texte vide : \copy charge un champ vide en NULL.
SELECT COUNT(*) FILTER (WHERE COALESCE(TRIM(type_client), '') = '') AS type_vide,
       COUNT(*) FILTER (WHERE COALESCE(TRIM(email), '') = '')       AS email_vide
FROM raw.clients;
-- Résultat : 21 types vides et 162 emails vides (161 après dédoublonnage)


-- 4. Les dates de commande sont-elles toutes au même format ?
-- ^ = début, $ = fin, \d{4} = exactement 4 chiffres
SELECT CASE
           WHEN date_commande ~ '^\d{4}-\d{2}-\d{2}$' THEN 'AAAA-MM-JJ'
           WHEN date_commande ~ '^\d{2}/\d{2}/\d{4}$' THEN 'JJ/MM/AAAA'
           ELSE 'autre ou vide'
       END      AS format_date,
       COUNT(*) AS nb
FROM raw.commandes
GROUP BY 1
ORDER BY nb DESC;
-- Résultat : 13 385 en AAAA-MM-JJ, 841 en JJ/MM/AAAA, aucune autre

-- 4 bis. Le format à barres est-il bien JOUR/MOIS et non MOIS/JOUR ?
SELECT MAX(LEFT(date_commande, 2))           AS max_1er_nombre,
       MAX(SUBSTRING(date_commande FROM 4 FOR 2)) AS max_2e_nombre
FROM raw.commandes
WHERE date_commande LIKE '%/%';
-- Résultat : 31 et 12, donc le jour est bien en premier


-- 5. Quelles valeurs prennent les colonnes statut et canal ?
SELECT 'statut' AS colonne, statut AS valeur, COUNT(*) AS nb
FROM raw.commandes GROUP BY statut
UNION ALL
SELECT 'canal', canal, COUNT(*)
FROM raw.commandes GROUP BY canal
ORDER BY colonne, nb DESC;
-- Résultat : statut = 8 écritures pour 3 valeurs réelles (Livrée, Annulée, Retournée)
--            canal  = 6 écritures pour 3 valeurs réelles
--            (« Terrain » = « Commercial terrain »)


-- 6. Y a-t-il des commandes dont le client n'existe pas (« orphelines ») ?
-- LEFT JOIN garde toutes les commandes ; sans client trouvé, cl.client_id est NULL.
SELECT c.commande_id, c.date_commande, c.client_id, c.statut
FROM raw.commandes c
LEFT JOIN raw.clients cl ON cl.client_id = c.client_id
WHERE cl.client_id IS NULL
ORDER BY c.commande_id;
-- Résultat : 9 commandes orphelines (client_id en C9xxx)


-- 7. Combien de lignes de commande sont en double (même ligne_id) ?
SELECT COUNT(*) - COUNT(DISTINCT ligne_id) AS lignes_en_double
FROM raw.lignes_commande;
-- Résultat : 150 lignes en double


-- 8. Quantités, prix et remises : quelles valeurs posent problème ?
SELECT COUNT(*) FILTER (WHERE quantite::INT = 0)                   AS qte_nulles,
       COUNT(*) FILTER (WHERE quantite::INT < 0)                   AS qte_negatives,
       COUNT(*) FILTER (WHERE quantite::INT >= 1000)               AS qte_aberrantes,
       MAX(quantite::INT) FILTER (WHERE quantite::INT < 1000)      AS qte_max_normale,
       COUNT(*) FILTER (WHERE prix_unitaire LIKE '%,%')            AS prix_avec_virgule,
       COUNT(*) FILTER (WHERE COALESCE(TRIM(remise_pct), '') = '') AS remises_vides
FROM raw.lignes_commande;
-- Résultat : 120 quantités nulles et 60 négatives (180 au total),
--            6 quantités aberrantes (toutes à 9999, alors que le maximum normal est 50),
--            1 006 prix avec une virgule, 1 422 remises vides
-- Ces nombres portent sur les lignes brutes, doublons compris.


-- =============================================================================
-- SYNTHÈSE : règles de nettoyage à appliquer à l'étape 4
-- =============================================================================
--  1. Clients    : garder une seule ligne par client_id (14 copies retirées).
--  2. Villes     : ramener les 25 écritures aux 6 noms officiels avec un CASE.
--  3. Type vide  : remplacer par 'Non renseigné'. On n'invente pas la valeur.
--     Email vide : mettre NULL.
--  4. Dates      : convertir les deux formats en DATE (jour en premier si barres).
--  5. Statut     : harmoniser en 'Livrée', 'Annulée', 'Retournée'.
--     Canal      : harmoniser en 'Commercial terrain', 'WhatsApp', 'Site web'.
--  6. Orphelines : exclure les 9 commandes sans client connu.
--  7. Lignes     : garder une seule ligne par ligne_id (150 copies retirées).
--  8. Quantités  : garder uniquement celles entre 1 et 999.
--     Prix       : remplacer la virgule par un point, puis convertir en nombre.
--     Remise vide: la considérer comme 0 (aucune remise accordée).
--  9. Périmètre  : ne garder que les commandes livrées (définition du brief).

-- =============================================================================
-- SokoPlus Distribution — Étape SQL 6 : répondre aux questions de la Direction
-- -----------------------------------------------------------------------------
-- « Nos ventes ont fortement progressé en 2026, mais notre rentabilité baisse.
--   Où perdons-nous de la marge, et que faire en 2027 ? »
-- Règle : un taux se calcule toujours sur des SOMMES (SUM / SUM),
--         jamais comme une moyenne de taux ligne par ligne.
-- =============================================================================

-- Q1. Indicateurs par année et évolution
-- LAG va chercher la valeur de la ligne précédente (ici, l'année d'avant).
WITH annuel AS (
    SELECT EXTRACT(YEAR FROM date_commande)::INT AS annee,
           SUM(ca_net)                           AS ca_net,
           SUM(marge_brute)                      AS marge_brute,
           COUNT(DISTINCT commande_id)           AS nb_commandes,
           COUNT(DISTINCT client_id)             AS clients_actifs
    FROM clean.fact_ventes
    GROUP BY 1
)
SELECT annee,
       ROUND(ca_net)                             AS ca_net,
       ROUND(100 * (ca_net / LAG(ca_net) OVER (ORDER BY annee) - 1), 1)           AS evol_ca_pct,
       ROUND(marge_brute)                        AS marge_brute,
       ROUND(100 * (marge_brute / LAG(marge_brute) OVER (ORDER BY annee) - 1), 1) AS evol_marge_pct,
       ROUND(100 * marge_brute / ca_net, 2)      AS taux_marge_pct,
       ROUND(100 * marge_brute / ca_net
             - LAG(100 * marge_brute / ca_net) OVER (ORDER BY annee), 2)          AS ecart_taux_pts,
       ROUND(ca_net / nb_commandes, 2)           AS panier_moyen,
       nb_commandes,
       clients_actifs
FROM annuel
ORDER BY annee;
-- Résultat : CA +23,7 %, marge +16,2 %, taux de marge 20,83 % -> 19,56 % (−1,27 point).
--            Panier moyen 287,03 -> 305,87 $ ; clients actifs 748 -> 847.
-- Lecture  : la croissance est réelle, mais chaque dollar vendu rapporte moins.


-- Q2. Taux de marge par pays, 2025 vs 2026 côte à côte
-- FILTER permet de calculer deux périodes dans la même ligne.
WITH pays AS (
    SELECT c.pays,
           100 * SUM(f.marge_brute) FILTER (WHERE f.date_commande <  '2026-01-01')
               / SUM(f.ca_net)      FILTER (WHERE f.date_commande <  '2026-01-01') AS taux_2025,
           100 * SUM(f.marge_brute) FILTER (WHERE f.date_commande >= '2026-01-01')
               / SUM(f.ca_net)      FILTER (WHERE f.date_commande >= '2026-01-01') AS taux_2026
    FROM clean.fact_ventes f
    JOIN clean.dim_client c ON c.client_id = f.client_id
    GROUP BY c.pays
)
SELECT pays,
       ROUND(taux_2025, 2)             AS taux_2025,
       ROUND(taux_2026, 2)             AS taux_2026,
       ROUND(taux_2026 - taux_2025, 2) AS ecart_pts
FROM pays
ORDER BY ecart_pts;
-- Résultat : Sénégal −3,59 points, Cameroun −3,23. Les quatre autres pays restent
--            entre −0,54 et +0,47 point.
-- Lecture  : la baisse n'est pas générale, elle se concentre sur deux pays.


-- Q3. Piste n°1, les remises : combinaisons pays / canal / semestre au-dessus de 8 %
-- HAVING filtre sur un résultat agrégé (WHERE ne le peut pas).
SELECT c.pays,
       f.canal,
       TO_CHAR(f.date_commande, 'YYYY') || '-S'
           || CASE WHEN EXTRACT(MONTH FROM f.date_commande) <= 6 THEN 1 ELSE 2 END AS semestre,
       ROUND(100 * SUM(f.montant_remise) / SUM(f.ca_brut), 1) AS taux_remise_pct,
       ROUND(SUM(f.montant_remise))                           AS remises_usd
FROM clean.fact_ventes f
JOIN clean.dim_client c ON c.client_id = f.client_id
GROUP BY 1, 2, 3
HAVING SUM(f.montant_remise) / SUM(f.ca_brut) > 0.08
ORDER BY taux_remise_pct DESC;
-- Résultat : 4 lignes seulement, toutes en 2026 et sur le canal Commercial terrain :
--            Sénégal (9,9 % au S1, 14,5 % au S2) et Cameroun (10,5 %, puis 14,2 %).

-- Q3 bis. Depuis quand ? Le même taux, trimestre par trimestre
SELECT TO_CHAR(f.date_commande, 'YYYY-"T"Q') AS trimestre,
       ROUND(100 * SUM(f.montant_remise) FILTER (WHERE c.pays = 'Sénégal')
                 / SUM(f.ca_brut)        FILTER (WHERE c.pays = 'Sénégal'), 1)  AS senegal,
       ROUND(100 * SUM(f.montant_remise) FILTER (WHERE c.pays = 'Cameroun')
                 / SUM(f.ca_brut)        FILTER (WHERE c.pays = 'Cameroun'), 1) AS cameroun,
       ROUND(100 * SUM(f.montant_remise) FILTER (WHERE c.pays NOT IN ('Sénégal', 'Cameroun'))
                 / SUM(f.ca_brut)        FILTER (WHERE c.pays NOT IN ('Sénégal', 'Cameroun')), 1) AS autres_pays
FROM clean.fact_ventes f
JOIN clean.dim_client c ON c.client_id = f.client_id
WHERE f.canal = 'Commercial terrain'
GROUP BY 1
ORDER BY 1;
-- Résultat : environ 5 % jusqu'au T1 2026, puis 14 à 15 % dès le T2 2026
--            au Sénégal et au Cameroun. Les autres pays ne bougent pas.
-- Lecture  : les remises des commerciaux terrain y ont triplé à partir d'avril 2026.


-- Q4. Piste n°2, les coûts : taux de marge par catégorie et par trimestre
SELECT p.categorie,
       TO_CHAR(f.date_commande, 'YYYY-"T"Q')                AS trimestre,
       ROUND(100 * SUM(f.marge_brute) / SUM(f.ca_net), 1)   AS taux_marge_pct,
       ROUND(100 * SUM(f.cout_total)  / SUM(f.ca_brut), 1)  AS cout_sur_ca_brut_pct
FROM clean.fact_ventes f
JOIN clean.dim_produit p ON p.produit_id = f.produit_id
GROUP BY 1, 2
ORDER BY 1, 2;
-- Résultat : l'Alimentaire tombe de 13,5 % (T2 2026) à 5,5 % (T3 et T4 2026).
--            Les autres catégories varient de moins de 2 points.
-- Lecture  : le coût rapporté au CA brut (donc AVANT remise) passe de 82 % à 89 %.
--            Ce n'est pas un effet des remises : les coûts d'achat ont augmenté
--            sans que les prix de vente suivent.


-- Q5. Tendance mensuelle : CA net, cumul annuel et moyenne mobile sur 3 mois
WITH mensuel AS (
    SELECT DATE_TRUNC('month', date_commande)::DATE AS mois,
           SUM(ca_net)                              AS ca_net
    FROM clean.fact_ventes
    GROUP BY 1
)
SELECT mois,
       ROUND(ca_net) AS ca_net,
       ROUND(SUM(ca_net) OVER (PARTITION BY EXTRACT(YEAR FROM mois) ORDER BY mois)) AS cumul_annuel,
       ROUND(AVG(ca_net) OVER (ORDER BY mois ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)) AS moyenne_mobile_3m
FROM mensuel
ORDER BY mois;
-- Résultat : décembre est le meilleur mois chaque année (213 277 $ en 2025, 248 131 $ en 2026).
-- Lecture  : tendance à la hausse avec un pic de fin d'année. Comparer un mois au même mois
--            de l'année précédente, pas au mois d'avant.
--            Les 2 premières moyennes mobiles portent sur moins de 3 mois.


-- Q6. Les 3 produits qui rapportent le plus de marge dans chaque catégorie en 2026
WITH classement AS (
    SELECT p.categorie,
           p.nom_produit,
           SUM(f.marge_brute) AS marge_brute,
           RANK() OVER (PARTITION BY p.categorie ORDER BY SUM(f.marge_brute) DESC) AS rang
    FROM clean.fact_ventes f
    JOIN clean.dim_produit p ON p.produit_id = f.produit_id
    WHERE f.date_commande >= '2026-01-01'
    GROUP BY p.categorie, p.nom_produit
)
SELECT categorie, rang, nom_produit, ROUND(marge_brute) AS marge_brute
FROM classement
WHERE rang <= 3
ORDER BY categorie, rang;
-- Résultat : en tête, le ventilateur sur pied (31 332 $), le mixeur (27 444 $)
--            et le réchaud à gaz (27 391 $).
-- Lecture  : le petit électroménager est le premier contributeur à la marge.


-- Q7. Loi de Pareto : combien de clients font 80 % du CA 2026 ?
-- On cumule du plus gros au plus petit. Un client compte tant que le cumul AVANT lui
-- n'a pas atteint 80 % : on inclut donc celui qui fait franchir le seuil.
WITH par_client AS (
    SELECT client_id, SUM(ca_net) AS ca
    FROM clean.fact_ventes
    WHERE date_commande >= '2026-01-01'
    GROUP BY client_id
),
cumul AS (
    SELECT client_id, ca,
           SUM(ca) OVER (ORDER BY ca DESC, client_id) AS ca_cumule,
           SUM(ca) OVER ()                            AS ca_total
    FROM par_client
)
SELECT COUNT(*) FILTER (WHERE ca_cumule - ca < 0.8 * ca_total)  AS clients_80_pct,
       COUNT(*)                                                 AS clients_actifs,
       ROUND(100.0 * COUNT(*) FILTER (WHERE ca_cumule - ca < 0.8 * ca_total) / COUNT(*), 1) AS part_clients_pct
FROM cumul;
-- Résultat : 202 clients sur 847, soit 23,8 % des clients actifs, font 80 % du CA.
-- Lecture  : proche du classique « 20/80 ». Perdre quelques gros clients coûterait cher.


-- Q8. Clients à risque : actifs en 2025, aucune commande depuis le 1er juillet 2026
WITH activite AS (
    SELECT client_id,
           MAX(date_commande)                                        AS derniere_commande,
           SUM(ca_net) FILTER (WHERE date_commande < '2026-01-01')   AS ca_2025
    FROM clean.fact_ventes
    GROUP BY client_id
    HAVING MAX(date_commande) < '2026-07-01'
       AND COUNT(*) FILTER (WHERE date_commande < '2026-01-01') > 0
)
SELECT COUNT(*) AS clients_a_risque, ROUND(SUM(ca_2025)) AS ca_2025_concerne
FROM activite;
-- Résultat : 124 clients, qui pesaient 214 304 $ en 2025 (12,2 % du CA 2025).

-- Q8 bis. Les 10 plus importants : la première liste d'appels des commerciaux
SELECT c.client_id, c.nom_client, c.pays,
       MAX(f.date_commande)                                               AS derniere_commande,
       ROUND(SUM(f.ca_net) FILTER (WHERE f.date_commande < '2026-01-01')) AS ca_2025
FROM clean.fact_ventes f
JOIN clean.dim_client c ON c.client_id = f.client_id
GROUP BY c.client_id, c.nom_client, c.pays
HAVING MAX(f.date_commande) < '2026-07-01'
   AND COUNT(*) FILTER (WHERE f.date_commande < '2026-01-01') > 0
ORDER BY ca_2025 DESC
LIMIT 10;
-- Résultat : en tête, Groupe Ekotto Plus (RDC, 20 570 $) et Dépôt Ondo Plus (Gabon, 20 465 $).


-- Q9. Réalisé vs objectif 2026 par pays
-- On agrège ventes et objectifs SÉPARÉMENT avant de les joindre : les joindre
-- directement répéterait chaque objectif autant de fois qu'il y a de ventes.
WITH realise AS (
    SELECT c.pays, SUM(f.ca_net) AS ca_net
    FROM clean.fact_ventes f
    JOIN clean.dim_client c ON c.client_id = f.client_id
    WHERE f.date_commande >= '2026-01-01'
    GROUP BY c.pays
),
objectif AS (
    SELECT pays, SUM(objectif_ca) AS objectif_ca
    FROM clean.objectifs
    GROUP BY pays
)
SELECT o.pays,
       ROUND(r.ca_net)                           AS realise,
       ROUND(o.objectif_ca)                      AS objectif,
       ROUND(r.ca_net - o.objectif_ca)           AS ecart,
       ROUND(100 * r.ca_net / o.objectif_ca, 1)  AS atteinte_pct,
       CASE WHEN r.ca_net >= o.objectif_ca THEN 'Atteint' ELSE 'Non atteint' END AS verdict
FROM objectif o
LEFT JOIN realise r ON r.pays = o.pays
ORDER BY atteinte_pct DESC;
-- Résultat : 2 pays sur 6 atteignent leur objectif : Sénégal (111,6 %) et Togo (105,8 %).
--            Cameroun 97,6 %, RDC 95,7 %, Congo 94,0 %, Gabon 93,2 %.
-- Lecture  : le Sénégal dépasse son objectif de CA, mais avec des remises triplées et la
--            plus forte baisse de marge. Un objectif fixé sur le seul CA cache ce problème.


-- =============================================================================
-- CONCLUSION SQL
-- =============================================================================
-- 1. Le CA progresse de 23,7 %, mais le taux de marge perd 1,27 point (20,83 % -> 19,56 %).
-- 2. Deux causes localisées : les remises des commerciaux terrain au Sénégal et au Cameroun,
--    triplées depuis avril 2026, et la hausse des coûts de l'alimentaire depuis juillet 2026,
--    non répercutée sur les prix de vente.
-- 3. Seuls 2 pays sur 6 atteignent leur objectif, et 124 clients actifs en 2025
--    (214 304 $ de CA) n'ont plus rien commandé depuis le 1er juillet 2026.

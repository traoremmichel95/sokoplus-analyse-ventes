-- =============================================================================
-- SokoPlus Distribution — Étape SQL 4 : nettoyer et construire le modèle en étoile
-- -----------------------------------------------------------------------------
--            dim_client           dim_produit
--                  \                 /
--                    fact_ventes  (1 ligne = 1 produit vendu dans une commande livrée)
--                         |
--                  objectifs (par pays et par mois, venant d'Excel)
-- Ce script peut être relancé : il recrée ses tables à partir de raw.
-- ⚠️ CASCADE supprime aussi les vues du script 07 : relancez le 07 ensuite.
-- =============================================================================

-- ------------------------------------------------------------- dim_client
DROP TABLE IF EXISTS clean.dim_client CASCADE;
CREATE TABLE clean.dim_client AS
WITH dedoublonne AS (
    -- 1. Une seule ligne par client_id. Les 14 doublons sont des copies exactes
    --    (script 03) : garder l'une ou l'autre revient au même.
    SELECT DISTINCT ON (client_id) *
    FROM raw.clients
    ORDER BY client_id
)
SELECT
    client_id,
    TRIM(nom_client)                                         AS nom_client,
    COALESCE(NULLIF(TRIM(type_client), ''), 'Non renseigné') AS type_client,
    -- 2. 25 écritures -> 6 villes. LOWER + TRIM règlent la casse et les espaces ;
    --    la liste règle les abréviations et les accents oubliés.
    --    ELSE garde une ville inconnue telle quelle : le script 05 la signalera.
    CASE
        WHEN LOWER(TRIM(ville)) IN ('kinshasa', 'kin')       THEN 'Kinshasa'
        WHEN LOWER(TRIM(ville)) IN ('brazzaville', 'brazza') THEN 'Brazzaville'
        WHEN LOWER(TRIM(ville)) = 'dakar'                    THEN 'Dakar'
        WHEN LOWER(TRIM(ville)) IN ('yaoundé', 'yaounde')    THEN 'Yaoundé'
        WHEN LOWER(TRIM(ville)) IN ('lomé', 'lome')          THEN 'Lomé'
        WHEN LOWER(TRIM(ville)) = 'libreville'               THEN 'Libreville'
        ELSE TRIM(ville)
    END                                                      AS ville,
    TRIM(pays)                                               AS pays,
    NULLIF(TRIM(email), '')                                  AS email,
    date_inscription::DATE                                   AS date_inscription
FROM dedoublonne;

ALTER TABLE clean.dim_client ADD PRIMARY KEY (client_id);

-- ------------------------------------------------------------ dim_produit (fourni)
-- Le catalogue a déjà été nettoyé dans Excel : on le type.
-- REPLACE(',', '.') : un CSV enregistré par un Excel français écrit "12,5"
DROP TABLE IF EXISTS clean.dim_produit CASCADE;
CREATE TABLE clean.dim_produit AS
SELECT
    TRIM(produit_id)                             AS produit_id,
    TRIM(nom_produit)                            AS nom_produit,
    TRIM(categorie)                              AS categorie,
    REPLACE(prix_achat, ',', '.')::NUMERIC(10,2) AS prix_achat_catalogue,
    REPLACE(prix_vente, ',', '.')::NUMERIC(10,2) AS prix_vente_catalogue,
    TRIM(fournisseur)                            AS fournisseur
FROM raw.produits_excel;

ALTER TABLE clean.dim_produit ADD PRIMARY KEY (produit_id);

-- -------------------------------------------------------------- commandes
DROP TABLE IF EXISTS clean.commandes CASCADE;
CREATE TABLE clean.commandes AS
SELECT
    c.commande_id,
    -- 3. Deux formats de date -> un vrai type DATE (jour en premier avec les barres)
    CASE
        WHEN c.date_commande ~ '^\d{4}-\d{2}-\d{2}$' THEN TO_DATE(c.date_commande, 'YYYY-MM-DD')
        WHEN c.date_commande ~ '^\d{2}/\d{2}/\d{4}$' THEN TO_DATE(c.date_commande, 'DD/MM/YYYY')
    END AS date_commande,
    c.client_id,
    -- 4. Canal : 6 écritures -> 3 valeurs
    CASE LOWER(TRIM(c.canal))
        WHEN 'commercial terrain' THEN 'Commercial terrain'
        WHEN 'terrain'            THEN 'Commercial terrain'
        WHEN 'whatsapp'           THEN 'WhatsApp'
        WHEN 'site web'           THEN 'Site web'
        ELSE TRIM(c.canal)
    END AS canal,
    -- 5. Statut : 8 écritures -> 3 valeurs. On compare le début du mot,
    --    ce qui évite le problème de l'accent (livrée / livree).
    CASE
        WHEN LOWER(TRIM(c.statut)) LIKE 'livr%'   THEN 'Livrée'
        WHEN LOWER(TRIM(c.statut)) LIKE 'annul%'  THEN 'Annulée'
        WHEN LOWER(TRIM(c.statut)) LIKE 'retour%' THEN 'Retournée'
        ELSE TRIM(c.statut)
    END AS statut
FROM raw.commandes c
-- 6. JOIN (jointure interne) : une commande sans client connu disparaît (9 orphelines)
JOIN clean.dim_client cl ON cl.client_id = c.client_id;

ALTER TABLE clean.commandes ADD PRIMARY KEY (commande_id);

-- ------------------------------------------------------------ fact_ventes
DROP TABLE IF EXISTS clean.fact_ventes CASCADE;
CREATE TABLE clean.fact_ventes AS
WITH lignes AS (
    SELECT DISTINCT ON (ligne_id)                         -- supprime les doublons
        ligne_id::INT                                     AS ligne_id,
        commande_id,
        produit_id,
        quantite::INT                                     AS quantite,
        -- 7. "12,50" -> 12.50. NUMERIC est exact (un FLOAT arrondirait les montants)
        REPLACE(prix_unitaire, ',', '.')::NUMERIC(10,2)   AS prix_unitaire,
        cout_unitaire::NUMERIC(10,2)                      AS cout_unitaire,
        -- 8. Remise vide = aucune remise = 0 (sinon ca_net deviendrait NULL)
        COALESCE(NULLIF(TRIM(remise_pct), ''), '0')::NUMERIC(5,4) AS remise_pct
    FROM raw.lignes_commande
    ORDER BY ligne_id
)
SELECT
    l.ligne_id,
    l.commande_id,
    c.date_commande,
    c.client_id,
    l.produit_id,
    c.canal,
    l.quantite,
    l.prix_unitaire,
    l.cout_unitaire,
    l.remise_pct,
    -- 9. Montants, selon les définitions validées dans le brief
    ROUND(l.quantite * l.prix_unitaire, 2)                      AS ca_brut,
    ROUND(l.quantite * l.prix_unitaire * l.remise_pct, 2)       AS montant_remise,
    ROUND(l.quantite * l.prix_unitaire * (1 - l.remise_pct), 2) AS ca_net,
    ROUND(l.quantite * l.cout_unitaire, 2)                      AS cout_total,
    ROUND(l.quantite * l.prix_unitaire * (1 - l.remise_pct)
          - l.quantite * l.cout_unitaire, 2)                    AS marge_brute
FROM lignes l
JOIN clean.commandes   c ON c.commande_id = l.commande_id
JOIN clean.dim_produit p ON p.produit_id  = l.produit_id
-- 10. Périmètre d'analyse : commandes livrées, quantités plausibles
WHERE c.statut = 'Livrée'
  AND l.quantite BETWEEN 1 AND 999;

ALTER TABLE clean.fact_ventes ADD PRIMARY KEY (ligne_id);
ALTER TABLE clean.fact_ventes ADD FOREIGN KEY (client_id)  REFERENCES clean.dim_client(client_id);
ALTER TABLE clean.fact_ventes ADD FOREIGN KEY (produit_id) REFERENCES clean.dim_produit(produit_id);
CREATE INDEX idx_fact_date ON clean.fact_ventes (date_commande);

-- -------------------------------------------------------------- objectifs (fourni)
DROP TABLE IF EXISTS clean.objectifs CASCADE;
CREATE TABLE clean.objectifs AS
SELECT
    TRIM(pays)  AS pays,
    TRIM(ville) AS ville,
    CASE                                    -- Excel peut exporter 2026-01-01 ou 01/01/2026
        WHEN mois ~ '^\d{4}-\d{2}-\d{2}' THEN TO_DATE(LEFT(mois, 10), 'YYYY-MM-DD')
        ELSE TO_DATE(LEFT(mois, 10), 'DD/MM/YYYY')
    END AS mois,
    REPLACE(REPLACE(objectif_ca, ' ', ''), ',', '.')::NUMERIC(12,2) AS objectif_ca
FROM raw.objectifs_excel;

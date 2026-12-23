# SokoPlus Distribution : pourquoi la marge baisse quand les ventes montent ?

**Projet de data analyse de bout en bout : Excel · SQL (PostgreSQL) · Python · Power BI · GitHub**

> Projet de fin de bootcamp DataLendo. Entreprise et données fictives.

![Tableau de bord Power BI, page 1 : vue d'ensemble](images/dashboard_page1.png)

## Le contexte
SokoPlus Distribution approvisionne des commerçants dans 6 capitales africaines, avec 48 produits et 3 canaux de vente. En 2026, le chiffre d'affaires a nettement progressé, mais la rentabilité baisse. La Directrice commerciale demande : **où perdons-nous de la marge, pourquoi, et que faire en 2027 ?**

## Les résultats en 30 secondes
| Constat | Chiffre |
|---|---|
| Croissance du CA net 2026 | **+23,7 %** (1 750 572 $ → 2 166 163 $) |
| Évolution du taux de marge | **−1,27 point** (20,83 % → 19,56 %) |
| Marge perdue, cause n°1 : remises terrain au Sénégal et au Cameroun | **≈ 34 000 $** depuis avril 2026 |
| Marge perdue, cause n°2 : hausse des coûts de l'Alimentaire non répercutée | **≈ 27 000 $** depuis juillet 2026 |
| Pays ayant atteint leur objectif | **2 sur 6** (Sénégal et Togo) ; 99,3 % au total |
| Clients qui font 80 % du CA 2026 | **202 sur 847** |

**Recommandations 2027 :**
1. Plafonner les remises terrain à 5 % à Dakar et Yaoundé.
2. Revoir les prix de l'Alimentaire et renégocier avec les fournisseurs.
3. Rappeler les 7 grands clients silencieux depuis juillet 2026.
4. Suivre le tableau de bord chaque mois, avec deux alertes.

→ [Synthèse complète](05_rapport/synthese.md) ([PDF](05_rapport/synthese.pdf))

## La démarche
```mermaid
flowchart LR
    A[ERP<br/>CSV bruts] --> C[(PostgreSQL<br/>raw → clean → analytics)]
    B[Fichiers Excel] -->|Power Query| C
    C --> D[Python<br/>pandas · Plotly · RFM]
    D -->|segments| C
    C --> E[Power BI]
    E --> F[Recommandations]
```

| Étape | Outil | Ce qui a été fait |
|---|---|---|
| 1 | [Excel](01_excel/) | Nettoyage du catalogue (48 produits, 5 catégories) et des objectifs (72 lignes) avec Power Query ; contrôle croisé du CA |
| 2 | [SQL](02_sql/) | Modèle en étoile en 3 couches ; 35 517 lignes brutes ramenées à 32 641 lignes fiables ; analyses par pays, canal et catégorie |
| 3 | [Python](03_python/analyse_sokoplus.ipynb) | Chiffrage en dollars des deux causes ; segmentation RFM de 882 clients |
| 4 | [Power BI](04_powerbi/) | Tableau de bord de 3 pages, 23 mesures DAX |

Le CA et la marge par année sont **identiques dans les quatre outils**.

## Aperçu
**Où la marge se perd** (Power BI, page 2)
![Diagnostic de la marge par pays, canal et catégorie](images/dashboard_page2.png)

**Quels clients protéger** (Power BI, page 3)
![Segments de clients et liste des clients à relancer](images/dashboard_page3.png)

**Le poids de chaque cause** (Python)
![Cascade du taux de marge entre 2025 et 2026](images/04_cascade_taux_de_marge.png)

## Reproduire le projet
**Prérequis :** PostgreSQL 15 ou plus, Python 3 et Power BI Desktop (Windows).

1. Installer les bibliothèques Python :
   ```bash
   python -m venv .venv
   .venv\Scripts\activate
   pip install -r requirements.txt
   ```
2. Copier `.env.example` sous le nom `.env`, puis y écrire son mot de passe PostgreSQL. Ce fichier n'est jamais publié.
3. Créer la base et lancer les scripts SQL, depuis la racine du projet :
   ```bash
   psql -U postgres -c "CREATE DATABASE sokoplus;"
   psql -U postgres -d sokoplus -f 02_sql/01_creer_schemas.sql
   psql -U postgres -d sokoplus -f 02_sql/02_charger_donnees.sql
   psql -U postgres -d sokoplus -f 02_sql/04_nettoyer_et_modeliser.sql
   psql -U postgres -d sokoplus -f 02_sql/05_controles_qualite.sql
   psql -U postgres -d sokoplus -f 02_sql/07_vues_powerbi.sql
   ```
   Les scripts `03` (qualité des données) et `06` (analyses) se lisent requête par requête.
4. Exécuter le notebook `03_python/analyse_sokoplus.ipynb`. Il écrit les segments de clients dans PostgreSQL.
5. Ouvrir `04_powerbi/SokoPlus_Dashboard.pbix`, puis cliquer sur **Actualiser**.

**Sans PostgreSQL :** le notebook lit directement les CSV de `data/processed/`, et le fichier `.pbix` s'ouvre avec ses données.

## Limites
- Les pertes de marge sont des **ordres de grandeur** : elles dépendent des références choisies (remises de 2025, coûts du 1er semestre 2026).
- Les données montrent où et quand la marge baisse, pas pourquoi les remises ont augmenté.

## Compétences démontrées
- **Préparation de données :** Power Query, dédoublonnage, contrôles qualité
- **SQL :** modèle en étoile, vues, analyses métier
- **Python :** pandas, Plotly, segmentation RFM, chiffrage d'impact
- **Power BI :** modélisation, DAX, conception de tableau de bord
- **Communication :** synthèse d'une page et recommandations pour une direction

## Auteur
**Traore Michel**


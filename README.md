# ShopTrack

Application Flutter de gestion de boutique avec cache local Drift et
synchronisation Supabase.

## Préparation

```bash
flutter pub get
flutter test
flutter run
```

## Migrations Supabase

La synchronisation atomique du stock dépend de la fonction
`apply_stock_movement`. L'historique du schéma se lit dans cet ordre ; ne pas
le rejouer aveuglément sur un projet déjà utilisé :

```text
supabase/migrations/202607270001_secure_sync.sql
supabase/migrations/202607280002_stock_sync_and_unique_barcodes.sql
supabase/migrations/202608090001_shop_settings.sql
supabase/migrations/202608090002_module_a_cycles.sql
supabase/migrations/202608130001_shop_takings.sql
supabase/migrations/202608130002_module_b_inventory.sql
supabase/migrations/202608130003_product_unit.sql
supabase/migrations/202608140001_product_prices.sql
supabase/migrations/202608170001_shop_members_owner.sql
supabase/migrations/202608170002_shops_readable_by_members.sql
supabase/migrations/202608170003_products_archive.sql
supabase/migrations/202608170004_rls_audit.sql
supabase/migrations/202608180001_stock_transfers_identite_produit.sql
supabase/migrations/202608190001_stock_transfers_annulation.sql
supabase/migrations/202608190002_stock_transfers_noms_boutiques.sql
supabase/migrations/202608210001_mouvement_stock_date_reelle.sql
supabase/migrations/202608210002_mouvement_stock_supprimer_ancienne_signature.sql
supabase/migrations/202608240001_abonnement_boutique.sql
supabase/migrations/202608270001_owner_seller_rls.sql
supabase/migrations/202608270002_commandes_acompte.sql
supabase/migrations/202608300001_mouvements_ajustement.sql
supabase/migrations/202608310001_vendeur_gestes_du_metier.sql
supabase/migrations/202608310002_retirer_archivage_vendeur.sql
supabase/migrations/202608310003_vendeur_corriger_article.sql
supabase/migrations/202608310004_upsert_caisse_et_cloture.sql
supabase/migrations/202608310005_vendeur_lire_sa_caisse.sql
supabase/migrations/202608310006_catalogue_au_patron.sql
supabase/migrations/202608310007_vendeuse_sert_le_client.sql
supabase/migrations/202609010001_decoration_au_patron.sql
supabase/migrations/202609010002_produit_ingredient.sql
supabase/migrations/202609010003_cout_commande.sql
supabase/migrations/202609010004_date_de_livraison.sql
supabase/migrations/202609010005_nommer_les_employes.sql
supabase/migrations/202609010006_retirer_vue_membres.sql
supabase/migrations/202609010007_rembourser_une_annulee.sql
supabase/migrations/202609020001_corriger_le_nom_client.sql
supabase/migrations/202609030001_heure_de_cloture.sql
supabase/migrations/202609300002_stock_transfers_owner_both_sides.sql
supabase/migrations/202610010001_product_photos_owner_upload.sql
supabase/migrations/202610280001_revoke_anon_public_grants.sql
supabase/migrations/202611130001_web_simple_product_edit.sql
supabase/migrations/202611130002_web_simple_sale.sql
supabase/migrations/202611130003_web_simple_close_day.sql
supabase/migrations/202612200001_web_simple_sans_reglages_et_jour_clos.sql
supabase/migrations/202612200002_vendeur_sans_couts.sql
```

### Fonctions serveur

```bash
supabase functions deploy creer-vendeur --project-ref bjrmapcwfzrrvutozyfx  # staging
```

La production liée au dépôt est en lecture seule par défaut : ne pas lancer
`supabase db push` depuis sa racine. Pour initialiser un projet de test vide,
suivre [la procédure de base initiale](supabase/baselines/README.md), cibler
explicitement sa référence et commencer par `--dry-run`.

La migration :

- empêche qu'une vente renvoyée deux fois redécompte le stock ;
- refuse un stock négatif ;
- ajoute l'unicité d'une clôture par boutique et par date ;
- active des politiques RLS limitées aux membres de la boutique.

Vérifier les politiques déjà présentes dans le tableau de bord Supabase avant
la production. Si des clôtures en double existent déjà, les corriger avant de
créer l'index unique.

## Signature Android

Une version `release` n'utilise plus la clé de débogage. Copier
`android/key.properties.example` vers `android/key.properties`, créer un
keystore privé, puis renseigner les quatre valeurs. Ne jamais versionner le
keystore ni `key.properties`.

## Validation avant production

Tester le même APK sur au moins deux téléphones :

1. accepter, refuser puis réactiver la permission caméra ;
2. scanner le QR d'un produit créé sur l'autre téléphone ;
3. vendre le même produit depuis deux téléphones ;
4. effectuer une vente hors ligne, revenir en ligne et vérifier l'écran
   **État de synchronisation** ;
5. clôturer avec un manque puis un surplus et vérifier le bilan et son PDF ;
6. confirmer qu'un vendeur ne peut ouvrir ni le bilan ni l'audit par une route
   directe.

Les sauvegardes JSON sont écrites dans le dossier applicatif
`Documents/ShopTrackBackups`, automatiquement à chaque clôture et manuellement
depuis le profil Patron.

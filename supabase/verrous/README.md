# Verrous à appliquer à la main

Ces fichiers retirent des droits. Ils sont hors de `supabase/migrations/` pour
que `supabase db push` ne les emporte pas.

| Fichier | Effet | Conditions |
|---|---|---|
| `202612200003_verrou_couts_vendeur.sql` | Un vendeur ne lit plus prix d'achat ni bénéfices par l'API | 1. `202612200002` appliquée ; 2. nouvelle app installée sur **tous** les téléphones vendeurs ; 3. leur file de synchronisation à zéro |

État au 20/12/2026 : appliqué sur staging, pas en production.

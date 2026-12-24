/// Tables qui portent un prix d'achat ou un bénéfice.
const tablesAvecCouts = {'products', 'sales', 'sale_items', 'daily_closings'};

/// Où lire une table selon le rôle.
///
/// Le vendeur lit une vue `vendeur_*` aux mêmes colonnes, coûts à zéro : le
/// serveur filtre des lignes, pas des colonnes, et la table elle-même lui est
/// fermée. Voir `supabase/migrations/202612200002_vendeur_sans_couts.sql`.
String tableSelonRole(String table, bool estPatron) =>
    estPatron || !tablesAvecCouts.contains(table) ? table : 'vendeur_$table';

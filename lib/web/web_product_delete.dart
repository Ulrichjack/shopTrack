import 'package:supabase_flutter/supabase_flutter.dart';

/// Tables qui citent un produit dans un passé déjà consulté. La plupart sont
/// en `on delete cascade` : supprimer le produit effacerait ces lignes sans
/// prévenir, donc on les cherche AVANT.
const tablesHistoriqueProduit = [
  'sale_items',
  'stock_movements',
  'inventory_counts',
  'inventory_losses',
  'stock_transfers',
  'stock_purchases',
  'supply_cycles',
];

/// Supprime un produit créé par erreur. Renvoie `false` s'il a une histoire :
/// il faut alors l'archiver. Une lecture qui échoue lève, et rien n'est effacé.
Future<bool> supprimerProduitSansHistoireWeb(
  SupabaseClient client, {
  required String shopId,
  required String productId,
}) async {
  final traces = await Future.wait([
    for (final table in tablesHistoriqueProduit)
      client.from(table).select('id').eq('product_id', productId).limit(1),
  ]);
  if (traces.any((lignes) => lignes.isNotEmpty)) return false;
  try {
    final resultat = await client
        .from('products')
        .delete()
        .eq('id', productId)
        .eq('shop_id', shopId)
        .select('id')
        .maybeSingle();
    if (resultat == null) throw StateError('Suppression non confirmée.');
  } on PostgrestException catch (erreur) {
    // Vendu à l'instant sur un autre appareil : la base refuse d'elle-même.
    if (erreur.code == '23503') return false;
    rethrow;
  }
  return true;
}

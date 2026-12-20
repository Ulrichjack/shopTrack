import 'package:supabase_flutter/supabase_flutter.dart';

import 'web_cameroun_time.dart';

/// Note d'une journée rouverte : la note d'origine, puis le comptage effacé.
///
/// Même texte que `reopenDay()` sur Android. Recompter ne doit jamais pouvoir
/// faire disparaître un manquant.
String noteReouverture(Map<String, dynamic> cloture, DateTime instant) {
  String deux(int n) => n.toString().padLeft(2, '0');
  final heure = heureCameroun(instant);
  final compte = cloture['physical_cash'] as num?;
  final ecart = cloture['cash_gap'] as num?;
  final ancienne = (cloture['note'] as String?)?.trim() ?? '';
  return [
    if (ancienne.isNotEmpty) ancienne,
    'Rouverte le ${deux(heure.day)}/${deux(heure.month)} '
        'à ${deux(heure.hour)}:${deux(heure.minute)}\n'
        // Un tiroir jamais compté n'est pas un tiroir à zéro.
        '(comptage précédent : ${compte == null ? 'non compté' : '${compte.round()} F'} — '
        'écart : ${ecart == null ? 'inconnu' : '${ecart.round()} F'})',
  ].join('\n');
}

/// Rouvre la journée en cours d'une boutique. Réservé au propriétaire.
///
/// Rejouable : si la réponse s'est perdue, la journée déjà rouverte est
/// acceptée telle quelle, sans ajouter une deuxième trace dans la note.
Future<void> rouvrirJourneeWeb(SupabaseClient client, String shopId) async {
  final jour = dateCamerounMaintenant();
  final date =
      '${jour.year}-${jour.month.toString().padLeft(2, '0')}-${jour.day.toString().padLeft(2, '0')}';
  final cloture = await client
      .from('daily_closings')
      .select('id,is_closed,physical_cash,cash_gap,note')
      .eq('shop_id', shopId)
      .eq('closing_date', date)
      .maybeSingle();
  if (cloture == null) throw StateError('Aucune clôture aujourd’hui.');
  if (cloture['is_closed'] != true) return;
  final resultat = await client
      .from('daily_closings')
      .update({
        'is_closed': false,
        'note': noteReouverture(cloture, DateTime.now()),
      })
      .eq('id', cloture['id'] as String)
      .eq('shop_id', shopId)
      .eq('is_closed', true)
      .select('id')
      .maybeSingle();
  if (resultat == null) throw StateError('Réouverture non confirmée.');
}

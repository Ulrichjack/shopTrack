import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'web_theme.dart';

/// Ce qu'annonce le formulaire avant d'enregistrer.
String resumeCorrection(int affiche, int compte) {
  final ecart = compte - affiche;
  if (ecart == 0) return 'Aucun changement.';
  return 'Le stock passera de $affiche à $compte '
      '(${ecart > 0 ? '+' : '−'}${ecart.abs()}).';
}

/// Correction du stock par la quantité réellement présente en rayon.
///
/// On envoie l'ÉCART, jamais la quantité : écrire un nombre absolu effacerait
/// une vente passée entre l'ouverture du formulaire et l'enregistrement.
class WebStockCorrectionForm extends StatefulWidget {
  const WebStockCorrectionForm({
    super.key,
    required this.shopId,
    required this.produit,
  });

  final String shopId;
  final Map<String, dynamic> produit;

  @override
  State<WebStockCorrectionForm> createState() => _WebStockCorrectionFormState();
}

class _WebStockCorrectionFormState extends State<WebStockCorrectionForm> {
  final _quantite = TextEditingController();
  late int _affiche;
  String _id = const Uuid().v4();
  bool _tentative = false;
  bool _enCours = false;
  String? _erreur;

  @override
  void initState() {
    super.initState();
    _affiche = (widget.produit['quantity'] as num?)?.toInt() ?? 0;
  }

  @override
  void dispose() {
    _quantite.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    if (_enCours) return;
    final compte = int.tryParse(_quantite.text.trim());
    if (compte == null || compte > 1000000) {
      setState(() => _erreur = 'Entre la quantité comptée en rayon.');
      return;
    }
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    final client = Supabase.instance.client;
    try {
      // Une tentative dont la réponse s'est perdue a pu passer quand même :
      // repartir alors du stock réel, avec un nouvel identifiant.
      var dejaApplique = false;
      if (_tentative) {
        final operation = await client
            .from('stock_sync_operations')
            .select('id')
            .eq('id', _id)
            .eq('shop_id', widget.shopId)
            .maybeSingle();
        dejaApplique = operation != null;
      }
      final ligne = await client
          .from('products')
          .select('quantity')
          .eq('id', widget.produit['id'] as String)
          .eq('shop_id', widget.shopId)
          .isFilter('archived_at', null)
          .single();
      final reel = (ligne['quantity'] as num).toInt();
      if (dejaApplique) {
        _id = const Uuid().v4();
        _tentative = false;
      }
      if (reel == compte) {
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      if (reel != _affiche) {
        if (mounted) {
          setState(() {
            _erreur =
                'Le stock a changé entre-temps : il est maintenant de $reel '
                '(et non $_affiche). Vérifie ton comptage, puis enregistre.';
            _affiche = reel;
          });
        }
        return;
      }
      _tentative = true;
      await client.rpc(
        'apply_stock_movement',
        params: {
          'p_movement_id': _id,
          'p_shop_id': widget.shopId,
          'p_product_id': widget.produit['id'],
          'p_quantity_delta': compte - reel,
          'p_type': 'correction',
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _erreur =
              'Correction non confirmée. Vérifie Internet puis réessaie.',
        );
      }
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compte = int.tryParse(_quantite.text.trim());
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Corriger le stock',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(widget.produit['name'] as String? ?? 'Produit'),
          const SizedBox(height: 4),
          Text(
            'Stock affiché : $_affiche. Pour une livraison, utilise plutôt '
            '« Ajouter du stock ».',
            style: const TextStyle(color: WebPalette.muted),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _quantite,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Quantité réelle en rayon',
            ),
          ),
          if (compte != null) ...[
            const SizedBox(height: 10),
            Text(resumeCorrection(_affiche, compte)),
          ],
          if (_erreur != null) ...[
            const SizedBox(height: 12),
            Text(_erreur!, style: const TextStyle(color: WebPalette.danger)),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _enCours ? null : _enregistrer,
            icon: const Icon(Icons.fact_check_outlined),
            label: Text(
              _enCours ? 'Enregistrement…' : 'Enregistrer la correction',
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'web_shop_settings.dart';
import 'web_theme.dart';

/// Ajoute une boutique au compte connecté. Renvoie son identifiant.
///
/// Comme sur Android, elle hérite des réglages de la boutique active.
class WebShopCreateForm extends StatefulWidget {
  const WebShopCreateForm({super.key, required this.boutiqueActive});

  final String boutiqueActive;

  @override
  State<WebShopCreateForm> createState() => _WebShopCreateFormState();
}

class _WebShopCreateFormState extends State<WebShopCreateForm> {
  /// Fixes pour tout le formulaire : un nouvel essai après une coupure
  /// termine la même boutique au lieu d'en créer une deuxième.
  final _shopId = const Uuid().v4();
  final _membreId = const Uuid().v4();
  final _nom = TextEditingController();
  bool _enCours = false;
  String? _erreur;

  @override
  void dispose() {
    _nom.dispose();
    super.dispose();
  }

  Future<void> _creer() async {
    if (_enCours) return;
    final nom = _nom.text.trim();
    if (nom.isEmpty || nom.length > 80) {
      setState(() => _erreur = 'Donne un nom à la boutique (80 caractères max).');
      return;
    }
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    final client = Supabase.instance.client;
    try {
      final userId = client.auth.currentUser!.id;
      final reglages = await chargerReglagesWeb(client, widget.boutiqueActive);
      final existante = await client
          .from('shops')
          .select('id')
          .eq('id', _shopId)
          .maybeSingle();
      if (existante == null) {
        await client.from('shops').insert({
          'id': _shopId,
          'owner_id': userId,
          'name': nom,
        });
      } else {
        await client.from('shops').update({'name': nom}).eq('id', _shopId);
      }
      final membre = await client
          .from('shop_members')
          .select('id')
          .eq('shop_id', _shopId)
          .eq('user_id', userId)
          .maybeSingle();
      if (membre == null) {
        await client.from('shop_members').insert({
          'id': _membreId,
          'shop_id': _shopId,
          'user_id': userId,
          'role': 'owner',
        });
      }
      await enregistrerReglagesWeb(client, shopId: _shopId, reglages: reglages);
      if (mounted) Navigator.of(context).pop(_shopId);
    } catch (_) {
      if (mounted) {
        setState(
          () => _erreur =
              'Création non confirmée. Vérifie Internet puis réessaie ici, '
              'sans fermer cette fenêtre.',
        );
      }
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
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
          'Ajouter une boutique',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Son stock, ses ventes et sa caisse seront séparés. Elle reprend les '
          'réglages de la boutique ouverte en ce moment.',
          style: TextStyle(color: WebPalette.muted),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _nom,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Nom de la boutique'),
        ),
        if (_erreur != null) ...[
          const SizedBox(height: 12),
          Text(_erreur!, style: const TextStyle(color: WebPalette.danger)),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _enCours ? null : _creer,
          icon: const Icon(Icons.add_business_outlined),
          label: Text(_enCours ? 'Création…' : 'Créer la boutique'),
        ),
      ],
    ),
  );
}

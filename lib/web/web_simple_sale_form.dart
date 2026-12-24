import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../features/products/presentation/screens/barcode_scanner_screen.dart';
import 'web_product_detail.dart';
import 'web_theme.dart';

class _LignePanier {
  const _LignePanier(this.produit, this.quantite, this.prix);
  final Map<String, dynamic> produit;
  final int quantite;
  final int prix;
}

/// Vente connectée du mode simple. Le serveur calcule seul le coût et le
/// bénéfice, verrouille le stock et écrit les lignes dans une transaction.
class WebSimpleSaleForm extends StatefulWidget {
  const WebSimpleSaleForm({
    super.key,
    required this.shopId,
    required this.produits,
  });

  final String shopId;
  final List<Map<String, dynamic>> produits;

  @override
  State<WebSimpleSaleForm> createState() => _WebSimpleSaleFormState();
}

class _WebSimpleSaleFormState extends State<WebSimpleSaleForm> {
  final _recherche = TextEditingController();
  final _panier = <String, _LignePanier>{};
  final _saleId = const Uuid().v4();
  bool _enCours = false;
  bool _panierVerrouille = false;
  String? _erreur;

  @override
  void dispose() {
    _recherche.dispose();
    super.dispose();
  }

  String _fcfa(int montant) =>
      '${NumberFormat.decimalPattern('fr_FR').format(montant)} FCFA';

  int _disponible(Map<String, dynamic> produit) =>
      (produit['quantity'] as num?)?.toInt() ?? 0;

  void _signaler(String message, {bool erreur = false}) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: erreur ? WebPalette.danger : null,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  /// Même geste que l'app Android : le scan ouvre le panneau d'ajout du
  /// produit trouvé, quantité 1, prêt à valider.
  Future<void> _scanner() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (!mounted || code == null || code.trim().isEmpty) return;
    final trouve = produitPourCode(widget.produits, code);
    if (trouve == null) {
      setState(() => _recherche.text = code.trim());
      _signaler('Aucun produit avec ce code.', erreur: true);
      return;
    }
    await _panneauAjout(trouve);
  }

  /// Panneau qui monte du bas, copie de `new_sale_screen.dart` (Android) :
  /// prix négociable, quantité avec − / saisie / +, « Ajouter au panier ».
  /// La quantité s'AJOUTE à celle déjà dans le panier.
  Future<void> _panneauAjout(Map<String, dynamic> produit) async {
    if (_panierVerrouille) return;
    final id = produit['id'] as String;
    final dejaDansPanier = _panier[id]?.quantite ?? 0;
    final maximum = _disponible(produit) - dejaDansPanier;
    if (maximum <= 0) {
      _signaler(
        'Stock insuffisant : tout le stock est déjà dans le panier.',
        erreur: true,
      );
      return;
    }
    final prix = TextEditingController(
      text: (_panier[id]?.prix ?? (produit['sell_price'] as num).round())
          .toString(),
    );
    final quantite = TextEditingController(text: '1');
    final choix = await showModalBottomSheet<(int, int)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (feuille) => StatefulBuilder(
        builder: (feuille, changer) {
          final q = int.tryParse(quantite.text.trim()) ?? 0;
          final p = int.tryParse(prix.text.trim());
          final valide = q >= 1 && q <= maximum && p != null && p >= 0;
          void regler(int n) => changer(() => quantite.text = '$n');
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.viewInsetsOf(feuille).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  produit['name'] as String? ?? 'Produit',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Disponible pour ajout : $maximum',
                  style: const TextStyle(color: WebPalette.muted),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: prix,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => changer(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Prix de vente (F)',
                    prefixIcon: Icon(Icons.payments_outlined, size: 20),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Quantité',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Une de moins',
                      onPressed: q > 1 ? () => regler(q - 1) : null,
                      icon: Icon(
                        Icons.remove_circle_outline,
                        size: 34,
                        color: q > 1 ? WebPalette.danger : WebPalette.line,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 88,
                      child: TextField(
                        controller: quantite,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (_) => changer(() {}),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: const InputDecoration(
                          labelText: null,
                          contentPadding: EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton(
                      tooltip: 'Une de plus',
                      onPressed: q < maximum ? () => regler(q + 1) : null,
                      icon: Icon(
                        Icons.add_circle_outline,
                        size: 34,
                        color: q < maximum ? WebPalette.pine : WebPalette.line,
                      ),
                    ),
                  ],
                ),
                if (q > maximum)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Il n’en reste que $maximum.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: WebPalette.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: valide
                        ? () => Navigator.of(feuille).pop((q, p))
                        : null,
                    child: const Text('Ajouter au panier'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    prix.dispose();
    quantite.dispose();
    if (choix == null || !mounted) return;
    setState(() {
      _erreur = null;
      _panier[id] = _LignePanier(produit, dejaDansPanier + choix.$1, choix.$2);
      _recherche.clear();
    });
  }

  /// Confirmation, copie de `sale_confirmation_screen.dart` (Android) : le
  /// panier ligne par ligne avec une corbeille rouge, le total, et
  /// « Confirmer la vente ».
  Future<void> _confirmation() async {
    final confirmer = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (feuille) => StatefulBuilder(
        builder: (feuille, changer) {
          final total = _total;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Confirmation',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _panier.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (_, index) {
                      final entree = _panier.entries.elementAt(index);
                      final ligne = entree.value;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          ligne.produit['name'] as String? ?? 'Produit',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${ligne.quantite} × ${_fcfa(ligne.prix)}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Retirer du panier',
                          icon: const Icon(
                            Icons.delete_outline,
                            color: WebPalette.danger,
                          ),
                          onPressed: () {
                            setState(() => _panier.remove(entree.key));
                            if (_panier.isEmpty) {
                              Navigator.of(feuille).pop(false);
                            } else {
                              changer(() {});
                            }
                          },
                        ),
                      );
                    },
                  ),
                ),
                const Divider(),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Total à encaisser',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      _fcfa(total),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: () => Navigator.of(feuille).pop(true),
                    child: const Text('Confirmer la vente'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (confirmer == true && mounted) await _valider();
  }

  int get _total => _panier.values.fold<int>(
    0,
    (somme, ligne) => somme + ligne.quantite * ligne.prix,
  );

  Future<void> _valider() async {
    if (_enCours || _panier.isEmpty) return;
    setState(() {
      _enCours = true;
      _panierVerrouille = true;
      _erreur = null;
    });
    final client = Supabase.instance.client;
    try {
      await client.rpc(
        'web_create_simple_sale',
        params: {
          'p_shop_id': widget.shopId,
          'p_sale_id': _saleId,
          'p_items': [
            for (final ligne in _panier.values)
              {
                'product_id': ligne.produit['id'],
                'quantity': ligne.quantite,
                'sell_price': ligne.prix,
              },
          ],
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (erreur) {
      try {
        final dejaCree = await client
            .from('vendeur_sales')
            .select('id')
            .eq('id', _saleId)
            .eq('shop_id', widget.shopId)
            .maybeSingle();
        if (dejaCree != null) {
          if (mounted) Navigator.of(context).pop(true);
          return;
        }
        if (mounted) setState(() => _panierVerrouille = false);
      } catch (_) {
        // Tant que la confirmation est impossible, garder le même panier et ID.
      }
      if (mounted) {
        setState(
          () => _erreur = erreur is PostgrestException && erreur.code == '23514'
              ? 'Stock insuffisant. Actualise les produits avant de réessayer.'
              : erreur is PostgrestException && erreur.code == '55000'
              ? 'Journée clôturée. Le propriétaire doit la rouvrir dans la '
                    'Caisse avant une nouvelle vente.'
              : 'Vente non confirmée. Vérifie Internet puis réessaie sans changer le panier.',
        );
      }
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texte = _recherche.text.trim().toLowerCase();
    // Comme Android : un produit en rupture n'apparaît pas dans la vente.
    final visibles = widget.produits.where((p) {
      final nom = (p['name'] as String? ?? '').toLowerCase();
      final code = (p['barcode'] as String? ?? '').toLowerCase();
      return _disponible(p) > 0 &&
          (nom.contains(texte) || code.contains(texte));
    }).toList();
    final articles = _panier.values.fold<int>(0, (n, l) => n + l.quantite);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _recherche,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Rechercher un article…',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: IconButton(
                tooltip: 'Scanner un code',
                onPressed: _panierVerrouille ? null : _scanner,
                icon: const Icon(Icons.qr_code_scanner, color: WebPalette.pine),
              ),
            ),
          ),
        ),
        Expanded(
          child: visibles.isEmpty
              ? const Center(
                  child: Text(
                    'Aucun produit en stock ne correspond.',
                    style: TextStyle(color: WebPalette.muted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: visibles.length,
                  separatorBuilder: (_, _) => const Divider(indent: 82),
                  itemBuilder: (_, index) => _ligneProduit(visibles[index]),
                ),
        ),
        if (_panier.isNotEmpty || _erreur != null) _barreTotal(articles),
      ],
    );
  }

  Widget _ligneProduit(Map<String, dynamic> produit) {
    final dansPanier = _panier[produit['id']]?.quantite ?? 0;
    return ListTile(
      enabled: !_panierVerrouille,
      leading: SizedBox.square(
        dimension: 50,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: WebProductPhoto(url: produit['photo_url'] as String?),
        ),
      ),
      title: Text(
        produit['name'] as String? ?? 'Produit',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
      subtitle: Text(
        dansPanier > 0
            ? 'Stock : ${_disponible(produit)} · $dansPanier au panier'
            : 'Stock : ${_disponible(produit)}',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _fcfa((produit['sell_price'] as num).round()),
            style: const TextStyle(
              color: WebPalette.pine,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Ajouter ${produit['name']}',
            onPressed: _panierVerrouille ? null : () => _panneauAjout(produit),
            icon: const Icon(
              Icons.add_circle,
              color: WebPalette.pine,
              size: 28,
            ),
          ),
        ],
      ),
      onTap: () => _panneauAjout(produit),
    );
  }

  /// Barre du bas, comme Android : nombre d'articles, total, Encaisser.
  Widget _barreTotal(int articles) => Container(
    padding: EdgeInsets.fromLTRB(
      20,
      14,
      20,
      14 + MediaQuery.paddingOf(context).bottom,
    ),
    decoration: const BoxDecoration(
      color: WebPalette.paper,
      boxShadow: [
        BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, -4)),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_erreur != null) ...[
          Text(_erreur!, style: const TextStyle(color: WebPalette.danger)),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$articles article${articles > 1 ? 's' : ''}',
                    style: const TextStyle(color: WebPalette.muted),
                  ),
                  Text(
                    _fcfa(_total),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: _panier.isEmpty || _enCours ? null : _confirmation,
              child: Text(_enCours ? 'Enregistrement…' : 'Encaisser'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Le produit dont le code-barres est exactement [code], s'il est unique.
///
/// Un scan doit ouvrir le bon article ou rien : deux produits au même code
/// laissent choisir à la main.
Map<String, dynamic>? produitPourCode(
  List<Map<String, dynamic>> produits,
  String code,
) {
  final cherche = code.trim().toLowerCase();
  if (cherche.isEmpty) return null;
  final trouves = produits
      .where(
        (p) => (p['barcode'] as String? ?? '').trim().toLowerCase() == cherche,
      )
      .toList();
  return trouves.length == 1 ? trouves.single : null;
}

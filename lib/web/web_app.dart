import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../core/sync/table_selon_role.dart';
import '../features/products/domain/catalogue_csv.dart';
import '../features/products/domain/entities/product_entity.dart';
import '../features/products/presentation/screens/barcode_scanner_screen.dart';

import 'web_product_form.dart';
import 'web_activity_log.dart';
import 'web_bilan_data.dart';
import 'web_bilan_detail.dart';
import 'web_ecran_accueil.dart';
import 'web_environnement.dart';
import 'web_bilan_sections.dart';
import 'web_cash_data.dart';
import 'web_cash_form.dart';
import 'web_cash_closing_form.dart';
import 'web_employees_page.dart';
import 'web_password_form.dart';
import 'web_archived_products.dart';
import 'web_cameroun_time.dart';
import 'web_product_edit_form.dart';
import 'web_product_delete.dart';
import 'web_product_detail.dart';
import 'web_reopen_day.dart';
import 'web_shop_create_form.dart';
import 'web_taking_form.dart';
import 'web_journal_data.dart';
import 'web_mode_data.dart';
import 'web_navigation.dart';
import 'web_order_form.dart';
import 'web_order_price_form.dart';
import 'web_order_detail.dart';
import 'web_simple_sale_form.dart';
import 'web_shop_settings.dart';
import 'web_simple_report_pdf.dart';
import 'web_stock_correction_form.dart';
import 'web_stock_recharge_form.dart';
import 'web_theme.dart';

const _vertProfond = WebPalette.ink;
const _vertClair = WebPalette.mint;
const _fondWeb = WebPalette.canvas;

class _BoutiqueWeb {
  const _BoutiqueWeb(this.id, this.nom, this.role);
  final String id;
  final String nom;
  final String role;
}

class ShopTrackWebApp extends StatelessWidget {
  const ShopTrackWebApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: nomAppWeb,
    debugShowCheckedModeBanner: false,
    theme: webTheme(),
    home: const _WebAccueil(),
  );
}

class _WebAccueil extends StatefulWidget {
  const _WebAccueil();

  @override
  State<_WebAccueil> createState() => _WebAccueilState();
}

class _WebAccueilState extends State<_WebAccueil> {
  final _numero = TextEditingController();
  final _motDePasse = TextEditingController();
  final _confirmation = TextEditingController();
  final _nomBoutique = TextEditingController();
  final _recherche = TextEditingController();
  late final StreamSubscription<AuthState> _auth;
  List<_BoutiqueWeb> _boutiques = [];
  List<Map<String, dynamic>> _produits = [];
  WebJournalDay? _journal;
  WebInventaireData? _inventaire;
  WebCyclesData? _cycles;
  WebCommandeData? _commandes;
  WebBilanData? _bilan;
  WebCashData? _caisse;
  DateTime _jourJournal = dateCamerounMaintenant();
  DateTime _moisBilan = DateTime(
      dateCamerounMaintenant().year, dateCamerounMaintenant().month);
  WebPage _page = WebPage.accueil;
  _BoutiqueWeb? _boutique;
  bool _stockInitialAutorise = true;
  bool _proposerEcranAccueil = proposerAjoutEcranAccueil();
  bool _modeInventaire = false;
  bool _modeCycles = false;

  /// Filtre du stock, comme les puces Android : tous, stock bas, rupture.
  String _filtreStock = 'tous';
  bool _commandesActives = false;
  String? _erreur;
  bool _charge = false;
  bool _connexion = false;
  bool _inscription = false;
  bool _journalCharge = false;
  bool _modeCharge = false;
  bool _bilanCharge = false;
  bool _caisseCharge = false;
  bool _transfertCatalogue = false;
  String? _journalErreur;
  String? _modeErreur;
  String? _bilanErreur;
  String? _caisseErreur;
  int _requete = 0;
  int _requeteJournal = 0;
  int _requeteMode = 0;
  int _requeteBilan = 0;
  int _requeteCaisse = 0;

  SupabaseClient get _client => Supabase.instance.client;

  int get _valeurStockAchat => _produits.fold<int>(0, (total, produit) {
    final quantite = (produit['quantity'] as num?)?.toInt() ?? 0;
    final prixAchat = (produit['buy_price'] as num?)?.round() ?? 0;
    return total + prixAchat * quantite;
  });

  @override
  void initState() {
    super.initState();
    _auth = _client.auth.onAuthStateChange.listen((_) {
      if (_doitChangerMotDePasse) {
        // Ne RIEN charger avant le changement. La garde seule suffirait à
        // cacher l'écran, mais les requêtes partiraient quand même pour un
        // compte qui n'entre pas encore. Le routeur Android porte la même
        // remarque : l'accueil avait le temps de lancer ses chargements.
        setState(() {});
        return;
      }
      _chargerBoutiques();
    });
    if (_client.auth.currentSession != null && !_doitChangerMotDePasse) {
      _chargerBoutiques();
    }
  }

  /// Un mot de passe provisoire n'ouvre rien d'autre que l'écran qui sert à le
  /// remplacer — même règle que `routeImposee()` sur Android.
  ///
  /// Le web effaçait ce marqueur en changeant le mot de passe, mais ne le
  /// vérifiait jamais : un vendeur pouvait travailler indéfiniment avec le mot
  /// de passe que son patron lui a attribué, donc que son patron connaît. Ce
  /// patron pouvait alors ouvrir une session à son nom, et l'historique
  /// d'audit attribuerait ces gestes « à la vendeuse ».
  bool get _doitChangerMotDePasse =>
      _client.auth.currentSession != null &&
      motDePasseProvisoireAChanger(_client.auth.currentUser?.userMetadata);

  @override
  void dispose() {
    _auth.cancel();
    _numero.dispose();
    _motDePasse.dispose();
    _confirmation.dispose();
    _nomBoutique.dispose();
    _recherche.dispose();
    super.dispose();
  }

  Future<void> _connecter() async {
    final numero = _numero.text.replaceAll(' ', '').trim();
    if (numero.isEmpty || _motDePasse.text.isEmpty) {
      setState(() => _erreur = 'Saisis ton numéro et ton mot de passe.');
      return;
    }
    setState(() {
      _connexion = true;
      _erreur = null;
    });
    try {
      await _client.auth.signInWithPassword(
        email: '$numero@shoptrack.cm',
        password: _motDePasse.text.trim(),
      );
      _motDePasse.clear();
    } on AuthRetryableFetchException {
      if (mounted) {
        setState(
          () => _erreur =
              'Connexion réseau interrompue. Vérifie le Wi-Fi ou la 4G, puis réessaie.',
        );
      }
    } on AuthApiException catch (erreur) {
      if (mounted) {
        setState(
          () => _erreur = erreur.code == 'invalid_credentials'
              ? 'Numéro ou mot de passe incorrect.'
              : 'Connexion refusée par le serveur. Réessaie dans un instant.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _erreur = 'Connexion indisponible. Réessaie dans un instant.',
        );
      }
    } finally {
      if (mounted) setState(() => _connexion = false);
    }
  }

  Future<void> _creerCompte() async {
    final numero = _numero.text.replaceAll(' ', '').trim();
    final boutique = _nomBoutique.text.trim();
    final motDePasse = _motDePasse.text.trim();
    if (!RegExp(r'^[26]\d{8}$').hasMatch(numero)) {
      setState(() => _erreur = 'Entre un numéro camerounais de 9 chiffres.');
      return;
    }
    if (boutique.isEmpty) {
      setState(() => _erreur = 'Entre le nom de ta boutique.');
      return;
    }
    if (motDePasse.length < 6 || motDePasse != _confirmation.text.trim()) {
      setState(
        () => _erreur =
            'Utilise au moins 6 caractères et confirme le même mot de passe.',
      );
      return;
    }
    setState(() {
      _connexion = true;
      _erreur = null;
    });
    var compteCree = false;
    try {
      final reponse = await _client.auth.signUp(
        email: '$numero@shoptrack.cm',
        password: motDePasse,
      );
      final utilisateur = reponse.user;
      if (utilisateur == null || reponse.session == null) {
        throw StateError(
          'Le compte attend une confirmation email. '
          'La configuration du projet$deTest doit être corrigée.',
        );
      }
      compteCree = true;
      final nouvelleBoutique = await _client
          .from('shops')
          .insert({'owner_id': utilisateur.id, 'name': boutique})
          .select('id')
          .single();
      await _client.from('shop_members').insert({
        'shop_id': nouvelleBoutique['id'],
        'user_id': utilisateur.id,
        'role': 'owner',
      });
      _motDePasse.clear();
      _confirmation.clear();
      if (mounted) {
        setState(() => _inscription = false);
        await _chargerBoutiques();
      }
    } catch (erreur) {
      if (mounted) {
        setState(
          () => _erreur = compteCree
              ? 'Compte créé, mais la boutique n’a pas été ouverte. '
                    'Ne recrée pas le compte ; contacte le support$deTest.'
              : erreur is StateError
              ? erreur.message
              : erreur is AuthRetryableFetchException
              ? 'Connexion réseau interrompue. Vérifie le Wi-Fi ou la 4G, puis réessaie.'
              : erreur is AuthApiException
              ? 'Ce numéro est peut-être déjà utilisé ou le compte a été refusé.'
              : 'Création indisponible. Réessaie dans un instant.',
        );
      }
    } finally {
      if (mounted) setState(() => _connexion = false);
    }
  }

  Future<void> _ouvrirPageLegale(String page) async {
    final adresse = Uri.base.resolve('legal/$page.html');
    await launchUrl(adresse, webOnlyWindowName: '_blank');
  }

  Future<void> _chargerBoutiques() async {
    final generation = ++_requete;
    final user = _client.auth.currentUser;
    if (user == null) {
      if (mounted) {
        setState(() {
          _boutiques = [];
          _boutique = null;
          _produits = [];
          _journal = null;
          _inventaire = null;
          _cycles = null;
          _commandes = null;
          _bilan = null;
          _caisse = null;
          _journalErreur = null;
          _erreur = null;
          _charge = false;
        });
      }
      return;
    }
    setState(() {
      _charge = true;
      _erreur = null;
    });
    try {
      final lignes = await _client
          .from('shop_members')
          .select('shop_id, role, shops(name)')
          .eq('user_id', user.id);
      if (!mounted || generation != _requete) return;
      final boutiques = (lignes as List).map((item) {
        final row = item as Map<String, dynamic>;
        final shop = row['shops'] as Map<String, dynamic>?;
        return _BoutiqueWeb(
          row['shop_id'] as String,
          (shop?['name'] as String?) ?? 'Boutique',
          (row['role'] as String?) ?? 'seller',
        );
      }).toList()..sort((a, b) => a.nom.compareTo(b.nom));
      final courante = boutiques
          .where((b) => b.id == _boutique?.id)
          .firstOrNull;
      final choisie = courante ?? (boutiques.isEmpty ? null : boutiques.first);
      setState(() {
        _boutiques = boutiques;
        _boutique = choisie;
        _charge = false;
      });
      if (choisie != null) await _chargerProduits(choisie);
    } catch (_) {
      if (mounted && generation == _requete) {
        setState(() {
          _charge = false;
          _erreur = 'Impossible de charger tes boutiques. Vérifie Internet.';
        });
      }
    }
  }

  Future<void> _chargerProduits(_BoutiqueWeb boutique) async {
    final generation = ++_requete;
    final changementBoutique = _boutique?.id != boutique.id;
    setState(() {
      _boutique = boutique;
      _charge = true;
      _erreur = null;
      _produits = [];
      if (changementBoutique) {
        _page = WebPage.accueil;
        _modeInventaire = false;
        _modeCycles = false;
        _commandesActives = false;
        _inventaire = null;
        _cycles = null;
        _commandes = null;
        _bilan = null;
        _caisse = null;
      }
    });
    _chargerJournal(boutique);
    try {
      final reglages = await _client
          .from('shop_settings')
          .select('sale_capture_mode, unit_mode, commandes_enabled')
          .eq('shop_id', boutique.id)
          .maybeSingle();
      final stockInitialAutorise =
          reglages?['sale_capture_mode'] != 'periodic' &&
          reglages?['unit_mode'] != 'hierarchical';
      final champs = boutique.role == 'owner' && stockInitialAutorise
          ? 'id, name, sell_price, buy_price, quantity, unit, barcode, min_quantity, photo_url, updated_at'
          : 'id, name, sell_price, quantity, unit, barcode, min_quantity, photo_url, updated_at';
      final lignes = <Map<String, dynamic>>[];
      // PostgREST limite une réponse à 1 000 lignes par défaut. Charger tout
      // le catalogue évite une valeur de stock ou une recherche tronquée.
      for (var debut = 0; ; debut += 500) {
        final page = await _client
            .from(tableSelonRole('products', boutique.role == 'owner'))
            .select(champs)
            .eq('shop_id', boutique.id)
            .isFilter('archived_at', null)
            .order('name')
            .order('id')
            .range(debut, debut + 499);
        lignes.addAll(page);
        if (page.length < 500) break;
      }
      if (mounted && generation == _requete) {
        setState(() {
          _produits = lignes;
          _modeInventaire = reglages?['sale_capture_mode'] == 'periodic';
          _modeCycles = reglages?['unit_mode'] == 'hierarchical';
          _commandesActives = reglages?['commandes_enabled'] == true;
          _stockInitialAutorise = stockInitialAutorise;
          if ((_modeInventaire && _page == WebPage.journal) ||
              (!_modeInventaire && _page == WebPage.inventaire) ||
              ((!_modeCycles || boutique.role != 'owner') &&
                  _page == WebPage.cycles) ||
              (!_commandesActives && _page == WebPage.commandes) ||
              (_page == WebPage.caisse &&
                  (!stockInitialAutorise ||
                      _modeInventaire ||
                      _modeCycles))) {
            _page = WebPage.accueil;
          }
          _charge = false;
        });
        _chargerDonneesMode(boutique);
        if (stockInitialAutorise) _chargerCaisse(boutique);
      }
    } catch (_) {
      if (mounted && generation == _requete) {
        setState(() {
          _charge = false;
          _erreur = 'Stock indisponible. Réessaie quand Internet revient.';
        });
      }
    }
  }

  Future<void> _chargerDonneesMode(_BoutiqueWeb boutique) async {
    final generation = ++_requeteMode;
    setState(() {
      _modeCharge = true;
      _modeErreur = null;
      _inventaire = null;
      _cycles = null;
      _commandes = null;
    });
    try {
      final inventaire = _modeInventaire
          ? await chargerInventaireWeb(_client, boutique.id)
          : null;
      final cycles = _modeCycles && boutique.role == 'owner'
          ? await chargerCyclesWeb(_client, boutique.id)
          : null;
      final commandes = _commandesActives
          ? await chargerCommandesWeb(_client, boutique.id)
          : null;
      if (!mounted ||
          generation != _requeteMode ||
          boutique.id != _boutique?.id) {
        return;
      }
      setState(() {
        _inventaire = inventaire;
        _cycles = cycles;
        _commandes = commandes;
        _modeCharge = false;
      });
    } catch (_) {
      if (!mounted ||
          generation != _requeteMode ||
          boutique.id != _boutique?.id) {
        return;
      }
      setState(() {
        _modeCharge = false;
        _modeErreur =
            'Données du module indisponibles. Vérifie Internet puis actualise.';
      });
    }
  }

  Future<void> _chargerJournal(_BoutiqueWeb boutique) async {
    final generation = ++_requeteJournal;
    final jour = _jourJournal;
    setState(() {
      _journalCharge = true;
      _journalErreur = null;
      _journal = null;
    });
    try {
      final resultat = await chargerJournalWeb(_client, boutique.id, jour);
      if (!mounted ||
          generation != _requeteJournal ||
          boutique.id != _boutique?.id) {
        return;
      }
      setState(() {
        _journal = resultat;
        _journalCharge = false;
      });
    } catch (_) {
      if (!mounted ||
          generation != _requeteJournal ||
          boutique.id != _boutique?.id) {
        return;
      }
      setState(() {
        _journalCharge = false;
        _journalErreur =
            'Journal indisponible. Vérifie Internet puis actualise.';
      });
    }
  }

  Future<void> _chargerBilan(_BoutiqueWeb boutique) async {
    if (boutique.role != 'owner') return;
    final generation = ++_requeteBilan;
    final mois = _moisBilan;
    setState(() {
      _bilanCharge = true;
      _bilanErreur = null;
      _bilan = null;
    });
    try {
      final bilan = await chargerBilanWeb(
        _client,
        shopId: boutique.id,
        mois: mois,
        inventairePeriodique: _modeInventaire,
        commandesActives: _commandesActives,
      );
      if (!mounted ||
          generation != _requeteBilan ||
          boutique.id != _boutique?.id) {
        return;
      }
      setState(() {
        _bilan = bilan;
        _bilanCharge = false;
      });
    } catch (_) {
      if (!mounted ||
          generation != _requeteBilan ||
          boutique.id != _boutique?.id) {
        return;
      }
      setState(() {
        _bilanCharge = false;
        _bilanErreur = 'Bilan indisponible. Vérifie Internet puis actualise.';
      });
    }
  }

  Future<void> _chargerCaisse(_BoutiqueWeb boutique) async {
    if (!_stockInitialAutorise) return;
    final generation = ++_requeteCaisse;
    setState(() {
      _caisseCharge = true;
      _caisseErreur = null;
    });
    try {
      final resultat = await chargerCaisseWeb(
        _client,
        shopId: boutique.id,
        estPatron: boutique.role == 'owner',
      );
      if (!mounted || generation != _requeteCaisse ||
          boutique.id != _boutique?.id) return;
      setState(() {
        _caisse = resultat;
        _caisseCharge = false;
      });
    } catch (_) {
      if (!mounted || generation != _requeteCaisse ||
          boutique.id != _boutique?.id) return;
      setState(() {
        _caisseCharge = false;
        _caisseErreur = 'Caisse indisponible. Vérifie Internet puis actualise.';
      });
    }
  }

  Future<void> _ouvrirMouvementCaisse({required bool soldeInitial}) async {
    final boutique = _boutique;
    if (boutique == null || !_stockInitialAutorise) return;
    if (soldeInitial && (_caisse?.aDesOperations ?? true)) return;
    final formulaire = WebCashForm(
      shopId: boutique.id,
      estPatron: boutique.role == 'owner',
      soldeInitial: soldeInitial,
    );
    final bool? enregistre;
    if (MediaQuery.sizeOf(context).width < 650) {
      enregistre = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      enregistre = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 650),
            child: formulaire,
          ),
        ),
      );
    }
    if (enregistre == true && mounted) {
      await _chargerCaisse(boutique);
      await _chargerJournal(boutique);
    }
  }

  Future<void> _ouvrirClotureCaisse() async {
    final boutique = _boutique;
    final caisse = _caisse;
    if (boutique == null || caisse == null || !_stockInitialAutorise ||
        caisse.clotureAujourdhui) return;
    final formulaire = WebCashClosingForm(
      shopId: boutique.id,
      soldeCalcule: caisse.totaux.calculatedCash.round(),
    );
    final bool? enregistre;
    if (MediaQuery.sizeOf(context).width < 650) {
      enregistre = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      enregistre = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
            child: formulaire,
          ),
        ),
      );
    }
    if (enregistre == true && mounted && _boutique?.id == boutique.id) {
      await _chargerCaisse(boutique);
      await _chargerJournal(boutique);
      await _chargerBilan(boutique);
    }
  }

  void _annoncer(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _rouvrirJournee() async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner') return;
    final confirme = await showDialog<bool>(
      context: context,
      builder: (dialogue) => AlertDialog(
        title: const Text('Rouvrir la journée ?'),
        content: const Text(
          'Tu pourras de nouveau vendre aujourd’hui.\n\n'
          'Le comptage déjà fait et son écart seront conservés dans la note '
          'de la journée. Il faudra recompter la caisse en refermant.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogue, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogue, true),
            child: const Text('Rouvrir'),
          ),
        ],
      ),
    );
    if (confirme != true) return;
    try {
      await rouvrirJourneeWeb(_client, boutique.id);
      _annoncer('Journée rouverte. Tu peux vendre à nouveau.');
    } catch (_) {
      _annoncer('Réouverture non confirmée. Vérifie Internet puis réessaie.');
    }
    // Même après un échec : l'écran doit montrer l'état réel du serveur.
    if (mounted && _boutique?.id == boutique.id) {
      await _chargerCaisse(boutique);
      await _chargerBilan(boutique);
    }
  }

  Future<void> _ouvrirCreationBoutique() async {
    final active = _boutique;
    if (active == null || active.role != 'owner') return;
    final id = await _ouvrirPanneau<String>(
      WebShopCreateForm(boutiqueActive: active.id),
    );
    if (id == null || !mounted) return;
    await _chargerBoutiques();
    // Basculer tout de suite : sinon les prochains réglages s'appliqueraient
    // à l'ancienne boutique (vécu sur Android le 20/08/2026).
    final nouvelle = _boutiques.where((b) => b.id == id).firstOrNull;
    if (nouvelle == null || !mounted) return;
    await _chargerProduits(nouvelle);
    _annoncer('${nouvelle.nom} est créée et ouverte.');
  }

  Future<void> _ouvrirMotDePasse() async {
    final formulaire = const WebPasswordForm();
    final bool? change;
    if (MediaQuery.sizeOf(context).width < 650) {
      change = await showModalBottomSheet<bool>(context: context,
        isScrollControlled: true, useSafeArea: true, showDragHandle: true,
        builder: (_) => formulaire);
    } else {
      change = await showDialog<bool>(context: context,
        builder: (_) => Dialog(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: formulaire,
        )));
    }
    if (change == true && mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Mot de passe changé.')),
    );
  }

  /// Enveloppe commune : feuille en bas sur téléphone, boîte au centre sur
  /// ordinateur. Même choix que le formulaire de mot de passe.
  Future<T?> _ouvrirPanneau<T>(Widget contenu, {double largeur = 520}) {
    if (MediaQuery.sizeOf(context).width < 650) {
      return showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => contenu,
      );
    }
    return showDialog<T>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: largeur, maxHeight: 640),
          child: contenu,
        ),
      ),
    );
  }

  Future<void> _ouvrirReglagesBoutique() async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner') return;
    final modifie = await _ouvrirPanneau<bool>(
      WebShopSettingsForm(shopId: boutique.id, nomBoutique: boutique.nom),
    );
    if (modifie != true || !mounted) return;
    // Changer de mode change les onglets : il faut relire la boutique, pas
    // seulement fermer la feuille.
    await _chargerProduits(boutique);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Réglages enregistrés. Le téléphone les recevra à sa prochaine '
            'synchronisation.',
          ),
        ),
      );
    }
  }

  Future<void> _ouvrirJournalAudit() async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner') return;
    await _ouvrirPanneau<void>(
      WebActivityLogPage(shopId: boutique.id),
      largeur: 640,
    );
  }

  void _changerMoisBilan(int decalage) {
    final nouveau = DateTime(_moisBilan.year, _moisBilan.month + decalage);
    final courant = dateCamerounMaintenant();
    if (nouveau.isAfter(DateTime(courant.year, courant.month))) return;
    setState(() => _moisBilan = nouveau);
    final boutique = _boutique;
    if (boutique != null) _chargerBilan(boutique);
  }

  Future<void> _scannerCatalogue() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (!mounted || code == null || code.trim().isEmpty) return;
    setState(() {
      _recherche.text = code.trim();
      _page = WebPage.stock;
    });
  }

  void _changerJourJournal(int decalage) {
    final nouveau = DateTime(
      _jourJournal.year,
      _jourJournal.month,
      _jourJournal.day + decalage,
    );
    if (nouveau.isAfter(dateCamerounMaintenant())) return;
    setState(() => _jourJournal = nouveau);
    final boutique = _boutique;
    if (boutique != null) _chargerJournal(boutique);
  }

  Future<void> _choisirJourJournal() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _jourJournal,
      firstDate: DateTime(2023),
      lastDate: dateCamerounMaintenant(),
    );
    if (date == null || !mounted) return;
    setState(() => _jourJournal = date);
    final boutique = _boutique;
    if (boutique != null) _chargerJournal(boutique);
  }

  Future<void> _ouvrirCreationProduit() async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner') return;
    final formulaire = WebProductForm(
      shopId: boutique.id,
      estPatron: boutique.role == 'owner',
      stockInitialAutorise: _stockInitialAutorise,
    );
    final bool? ajoute;
    if (MediaQuery.sizeOf(context).width < 650) {
      ajoute = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      ajoute = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 750),
            child: formulaire,
          ),
        ),
      );
    }
    if (ajoute == true && mounted) await _chargerProduits(boutique);
  }

  List<ProductEntity> _produitsPourCsv(_BoutiqueWeb boutique) => [
    for (final produit in _produits)
      ProductEntity(
        id: produit['id'] as String,
        shopId: boutique.id,
        name: produit['name'] as String? ?? '',
        buyPrice: ((produit['buy_price'] as num?) ?? 0).toDouble(),
        sellPrice: ((produit['sell_price'] as num?) ?? 0).toDouble(),
        quantity: ((produit['quantity'] as num?) ?? 0).toInt(),
        minQuantity: ((produit['min_quantity'] as num?) ?? 2).toInt(),
        barcode: produit['barcode'] as String?,
        unit: produit['unit'] as String?,
      ),
  ];

  Future<void> _exporterCatalogue({required bool modele}) async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner' || !_stockInitialAutorise) return;
    try {
      final contenu = ecrireCatalogueCsv(
        modele ? <ProductEntity>[] : _produitsPourCsv(boutique),
        stockInitialAutorise: true,
      );
      await FilePicker.saveFile(
        fileName: modele ? 'modele_catalogue_shoptrack.csv'
            : 'catalogue_shoptrack.csv',
        bytes: Uint8List.fromList(utf8.encode(contenu)),
        mimeType: 'text/csv',
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Export CSV impossible sur ce navigateur.'),
      ));
    }
  }

  Future<void> _importerCatalogue() async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner' ||
        !_stockInitialAutorise || _transfertCatalogue) return;
    try {
      final fichier = await FilePicker.pickFile(
        type: FileType.custom, allowedExtensions: ['csv']);
      if (fichier == null) return;
      final taille = await fichier.length();
      if (taille != null && taille > 1024 * 1024) {
        throw const FormatException('Fichier trop grand : limite de 1 Mo.');
      }
      final octets = await fichier.readAsBytes();
      if (octets.length > 1024 * 1024) {
        throw const FormatException('Fichier trop grand : limite de 1 Mo.');
      }
      final contenu = utf8.decode(octets);
      final resultat = lireCatalogueCsv(contenu,
        stockInitialAutorise: true,
        produitsExistants: _produitsPourCsv(boutique));
      if (!mounted || _boutique?.id != boutique.id) return;
      if (!resultat.estValide) {
        await showDialog<void>(context: context, builder: (dialogue) => AlertDialog(
          title: const Text('Fichier à corriger'),
          content: SingleChildScrollView(child: Text(resultat.erreurs.take(15).join('\n'))),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogue),
              child: const Text('Fermer'))],
        ));
        return;
      }
      final confirme = await showDialog<bool>(context: context,
        builder: (dialogue) => AlertDialog(
          title: const Text('Importer le catalogue ?'),
          content: Text('${resultat.lignes.length} produits seront ajoutés. '
              'Les produits existants ne seront pas modifiés.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogue, false),
                child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(dialogue, true),
                child: const Text('Importer')),
          ],
        ));
      if (confirme != true || !mounted || _boutique?.id != boutique.id) return;
      setState(() => _transfertCatalogue = true);
      final uuid = const Uuid();
      final lignes = [
        for (final ligne in resultat.lignes)
          {
            'id': uuid.v5(Namespace.url.value,
                'shoptrack-csv:${boutique.id}:${ligne.nom.trim().toLowerCase()}'),
            'shop_id': boutique.id,
            'name': ligne.nom,
            'buy_price': ligne.prixAchat,
            'sell_price': ligne.prixVente,
            'quantity': ligne.quantite,
            'min_quantity': ligne.alerteStockBas,
            'barcode': ligne.codeBarres ??
                'QR-${uuid.v5(Namespace.url.value, 'shoptrack-csv:${boutique.id}:${ligne.nom.trim().toLowerCase()}')}',
            'unit': ligne.unite,
            'is_ingredient': false,
          },
      ];
      // Un seul INSERT pour tout le fichier : PostgreSQL valide ou annule
      // l'ensemble. Les UUID stables empêchent un nouvel import après une
      // réponse réseau perdue de créer des doublons silencieux.
      await _client.from('products').insert(lignes);
      if (mounted && _boutique?.id == boutique.id) {
        await _chargerProduits(boutique);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${lignes.length} produits ajoutés.'),
        ));
      }
    } on FormatException catch (erreur) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(erreur.message),
      ));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Import non confirmé. Actualise le stock avant de réessayer.'),
      ));
    } finally {
      if (mounted) setState(() => _transfertCatalogue = false);
    }
  }

  Future<void> _ouvrirVente() async {
    final boutique = _boutique;
    if (boutique == null || !_stockInitialAutorise) return;
    // Confort seulement : la fonction serveur refuse aussi la vente.
    if (_caisse?.clotureAujourdhui ?? false) {
      _annoncer(
        boutique.role == 'owner'
            ? 'Journée clôturée. Rouvre-la dans la Caisse pour vendre.'
            : 'Journée clôturée. Demande au propriétaire de la rouvrir.',
      );
      return;
    }
    final formulaire = WebSimpleSaleForm(
      shopId: boutique.id,
      produits: _produits,
    );
    // Plein écran sur téléphone : le panier et le bouton Encaisser restent
    // visibles au-dessus du clavier, ce qu'une feuille du bas ne garantit pas
    // sur iPhone.
    final page = Scaffold(
      appBar: AppBar(title: const Text('Nouvelle vente')),
      body: SafeArea(top: false, child: formulaire),
    );
    final bool? enregistree;
    if (MediaQuery.sizeOf(context).width < 650) {
      enregistree = await Navigator.of(context).push<bool>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => page),
      );
    } else {
      enregistree = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(width: 560, height: 720, child: page),
        ),
      );
    }
    if (enregistree == true && mounted) await _chargerProduits(boutique);
  }

  Future<void> _ouvrirModificationProduit(Map<String, dynamic> produit) async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner') return;
    final formulaire = WebProductEditForm(
      shopId: boutique.id,
      produit: produit,
      autoriserPrix: _stockInitialAutorise,
    );
    final bool? modifie;
    if (MediaQuery.sizeOf(context).width < 650) {
      modifie = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      modifie = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 750),
            child: formulaire,
          ),
        ),
      );
    }
    if (modifie == true && mounted) await _chargerProduits(boutique);
  }

  Future<void> _ouvrirFicheProduit(Map<String, dynamic> produit) async {
    final estPatron = _boutique?.role == 'owner';
    final fiche = WebProductDetail(
      produit: produit,
      estPatron: estPatron,
      stockInitialAutorise: _stockInitialAutorise,
      shopId: _boutique!.id,
    );
    final WebProductDetailAction? action;
    if (MediaQuery.sizeOf(context).width < 650) {
      action = await showModalBottomSheet<WebProductDetailAction>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => fiche,
      );
    } else {
      action = await showDialog<WebProductDetailAction>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
            child: fiche,
          ),
        ),
      );
    }
    if (!mounted || _boutique == null) return;
    if (action == WebProductDetailAction.modifier) {
      await _ouvrirModificationProduit(produit);
    } else if (action == WebProductDetailAction.photo) {
      await _chargerProduits(_boutique!);
    } else if (action == WebProductDetailAction.recharge) {
      await _ouvrirRechargeProduit(produit);
    } else if (action == WebProductDetailAction.archiver) {
      await _archiverProduit(produit);
    } else if (action == WebProductDetailAction.corriger) {
      await _ouvrirCorrectionStock(produit);
    } else if (action == WebProductDetailAction.supprimer) {
      await _supprimerProduit(produit);
    }
  }

  Future<void> _ouvrirCorrectionStock(Map<String, dynamic> produit) async {
    final boutique = _boutique;
    if (boutique == null ||
        boutique.role != 'owner' ||
        !_stockInitialAutorise) {
      return;
    }
    await _ouvrirPanneau<bool>(
      WebStockCorrectionForm(shopId: boutique.id, produit: produit),
      largeur: 490,
    );
    // Relire même si le formulaire est fermé sans confirmation : la correction
    // a pu passer, ou le stock changer sur un autre appareil.
    if (mounted && _boutique?.id == boutique.id) {
      await _chargerProduits(boutique);
    }
  }

  Future<void> _supprimerProduit(Map<String, dynamic> produit) async {
    final boutique = _boutique;
    if (boutique == null ||
        boutique.role != 'owner' ||
        !_stockInitialAutorise) {
      return;
    }
    final confirme = await showDialog<bool>(
      context: context,
      builder: (dialogue) => AlertDialog(
        title: Text('Supprimer ${produit['name']} ?'),
        content: const Text(
          'Le produit disparaît de ton stock. Cette action est définitive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogue, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: WebPalette.danger),
            onPressed: () => Navigator.pop(dialogue, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirme != true) return;
    try {
      final supprime = await supprimerProduitSansHistoireWeb(
        _client,
        shopId: boutique.id,
        productId: produit['id'] as String,
      );
      if (!mounted) return;
      if (!supprime) {
        _annoncer(
          '${produit['name']} a déjà servi : l’effacer changerait tes anciens '
          'bilans. Archive-le plutôt.',
        );
        return;
      }
      _annoncer('${produit['name']} supprimé.');
      if (_boutique?.id == boutique.id) await _chargerProduits(boutique);
    } catch (_) {
      _annoncer(
        'Suppression non confirmée. Vérifie Internet puis actualise le stock.',
      );
    }
  }

  Future<void> _ouvrirRechargeProduit(Map<String, dynamic> produit) async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner' || !_stockInitialAutorise) return;
    final formulaire = WebStockRechargeForm(shopId: boutique.id, produit: produit);
    final bool? ajoute;
    if (MediaQuery.sizeOf(context).width < 650) {
      ajoute = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      ajoute = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 490),
            child: formulaire,
          ),
        ),
      );
    }
    if (ajoute == true && mounted && _boutique?.id == boutique.id) {
      await _chargerProduits(boutique);
    }
  }

  Future<void> _archiverProduit(Map<String, dynamic> produit) async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner' || !_stockInitialAutorise) return;
    final confirme = await showDialog<bool>(
      context: context,
      builder: (dialogue) => AlertDialog(
        title: const Text('Archiver ce produit ?'),
        content: Text('${produit['name']} ne sera plus proposé à la vente. '
            'Son historique restera disponible dans les anciennes ventes.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogue, false),
              child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(dialogue, true),
              child: const Text('Archiver')),
        ],
      ),
    );
    if (confirme != true) return;
    try {
      final resultat = await _client.from('products')
          .update({'archived_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', produit['id'] as String)
          .eq('shop_id', boutique.id)
          .isFilter('archived_at', null)
          .select('id')
          .maybeSingle();
      if (resultat == null) throw StateError('Archivage non confirmé.');
      if (mounted && _boutique?.id == boutique.id) await _chargerProduits(boutique);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Archivage non confirmé. Vérifie Internet puis actualise le stock.'),
      ));
    }
  }

  Future<void> _ouvrirArchives() async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner' || !_stockInitialAutorise) return;
    final bool? modifie;
    if (MediaQuery.sizeOf(context).width < 650) {
      modifie = await showModalBottomSheet<bool>(context: context,
        isScrollControlled: true, useSafeArea: true, showDragHandle: true,
        builder: (_) => SizedBox(
          height: MediaQuery.sizeOf(context).height * .82,
          child: WebArchivedProducts(shopId: boutique.id),
        ));
    } else {
      modifie = await showDialog<bool>(context: context,
        builder: (_) => Dialog(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 650),
          child: WebArchivedProducts(shopId: boutique.id),
        )));
    }
    if (modifie == true && mounted && _boutique?.id == boutique.id) {
      await _chargerProduits(boutique);
    }
  }

  Future<void> _ouvrirRecette([Map<String, dynamic>? existante]) async {
    final boutique = _boutique;
    if (boutique == null || !_modeInventaire) return;
    final formulaire = WebTakingForm(
      shopId: boutique.id,
      dateInitiale: existante == null
          ? null
          : DateTime.parse(existante['date'] as String),
      montantInitial: (existante?['amount'] as num?)?.round(),
    );
    final bool? enregistree;
    if (MediaQuery.sizeOf(context).width < 650) {
      enregistree = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      enregistree = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 600),
            child: formulaire,
          ),
        ),
      );
    }
    if (enregistree == true && mounted) await _chargerDonneesMode(boutique);
  }

  Future<void> _ouvrirCommande() async {
    final boutique = _boutique;
    if (boutique == null || !_commandesActives) return;
    final formulaire = WebOrderForm(
      shopId: boutique.id,
      estPatron: boutique.role == 'owner',
    );
    final bool? enregistree;
    if (MediaQuery.sizeOf(context).width < 650) {
      enregistree = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      enregistree = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 570, maxHeight: 780),
            child: formulaire,
          ),
        ),
      );
    }
    if (enregistree == true && mounted) await _chargerDonneesMode(boutique);
  }

  Future<void> _ouvrirPrixCommande(Map<String, dynamic> dossier) async {
    final boutique = _boutique;
    if (boutique == null || boutique.role != 'owner') return;
    if (dossier['statut'] == 'annulee' || dossier['statut'] == 'terminee') {
      return;
    }
    final formulaire = WebOrderPriceForm(shopId: boutique.id, dossier: dossier);
    final bool? enregistree;
    if (MediaQuery.sizeOf(context).width < 650) {
      enregistree = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => formulaire,
      );
    } else {
      enregistree = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 600),
            child: formulaire,
          ),
        ),
      );
    }
    if (enregistree == true && mounted) await _chargerDonneesMode(boutique);
  }

  Future<void> _ouvrirDetailCommande(Map<String, dynamic> dossier) async {
    final boutique = _boutique;
    if (boutique == null) return;
    final fiche = WebOrderDetail(
      shopId: boutique.id,
      dossier: dossier,
      nomClient:
          _commandes?.clients[dossier['client_id'] as String] ?? 'Client',
      estPatron: boutique.role == 'owner',
    );
    final bool? modifier;
    if (MediaQuery.sizeOf(context).width < 650) {
      modifier = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => fiche,
      );
    } else {
      modifier = await showDialog<bool>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 780),
            child: fiche,
          ),
        ),
      );
    }
    if (modifier == true && mounted) await _ouvrirPrixCommande(dossier);
  }

  @override
  Widget build(BuildContext context) {
    final connecte = _client.auth.currentSession != null;
    return Scaffold(
      backgroundColor: _fondWeb,
      body: SafeArea(
        child: !connecte
            ? _formulaireConnexion()
            : _doitChangerMotDePasse
            ? _motDePasseImpose()
            : _contenuConnecte(),
      ),
    );
  }

  /// Seul écran atteignable tant que le mot de passe provisoire n'est pas
  /// remplacé. La déconnexion est la seule autre sortie : sans elle, un vendeur
  /// qui a oublié son mot de passe provisoire serait enfermé ici.
  Widget _motDePasseImpose() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 16, 24, 0),
                  child: Text(
                    'Choisis ton mot de passe avant d’entrer. Celui qu’on t’a '
                    'donné est connu de la personne qui a créé ton compte.',
                    style: TextStyle(height: 1.45),
                  ),
                ),
                const WebPasswordForm(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                  child: TextButton.icon(
                    onPressed: () => _client.auth.signOut(),
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Se déconnecter'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _formulaireConnexion() => LayoutBuilder(
    builder: (context, contraintes) {
      final large = contraintes.maxWidth >= 800;
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(large ? 28 : 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: large
                ? SizedBox(
                    height: _inscription ? 690 : 590,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 11, child: _panneauAccueil(large: true)),
                        const SizedBox(width: 0),
                        Expanded(flex: 9, child: _carteConnexion()),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      _panneauAccueil(large: false),
                      const SizedBox(height: 0),
                      _carteConnexion(),
                    ],
                  ),
          ),
        ),
      );
    },
  );

  Widget _panneauAccueil({required bool large}) => Container(
    constraints: BoxConstraints(minHeight: large ? 590 : 200),
    padding: EdgeInsets.all(large ? 44 : 24),
    decoration: BoxDecoration(
      color: WebPalette.ink,
      borderRadius: BorderRadius.only(
        topLeft: const Radius.circular(24),
        bottomLeft: Radius.circular(large ? 24 : 0),
        topRight: Radius.circular(large ? 0 : 24),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _marque(sombre: true),
        Padding(
          padding: EdgeInsets.symmetric(vertical: large ? 30 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Une boutique.\nUn seul catalogue.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: large ? 43 : 28,
                  height: 1.08,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Tes produits te suivent du téléphone à l’ordinateur.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontSize: large ? 16 : 14,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        if (large) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
            decoration: BoxDecoration(
              color: WebPalette.paper,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'APERÇU DU CATALOGUE',
                  style: TextStyle(
                    color: WebPalette.muted,
                    letterSpacing: 1.3,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _ligneApercu(
                  'Produits',
                  Icons.inventory_2_outlined,
                  WebPalette.mint,
                ),
                const Divider(color: WebPalette.line, height: 22),
                _ligneApercu(
                  'Quantités',
                  Icons.widgets_outlined,
                  const Color(0xFFF9E5C6),
                ),
                const Divider(color: WebPalette.line, height: 22),
                _ligneApercu(
                  'Prix en FCFA',
                  Icons.sell_outlined,
                  const Color(0xFFDCE7F8),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: WebPalette.mint.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.sync, color: _vertClair, size: 18),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Le même compte que sur $nomAppWeb Android.',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );

  Widget _ligneApercu(String titre, IconData icone, Color fond) => Row(
    children: [
      Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: fond,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icone, color: WebPalette.ink, size: 17),
      ),
      const SizedBox(width: 12),
      Text(
        titre,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          color: WebPalette.ink,
        ),
      ),
      const Spacer(),
      const Icon(Icons.check_circle, size: 17, color: WebPalette.pine),
    ],
  );

  Widget _carteConnexion() => Container(
    constraints: BoxConstraints(minHeight: _inscription ? 610 : 440),
    padding: const EdgeInsets.all(32),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.only(
        topRight: MediaQuery.sizeOf(context).width >= 800
            ? const Radius.circular(24)
            : Radius.zero,
        bottomRight: const Radius.circular(24),
        bottomLeft: MediaQuery.sizeOf(context).width >= 800
            ? Radius.zero
            : const Radius.circular(24),
      ),
      border: Border.all(color: WebPalette.line),
    ),
    child: AutofillGroup(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'ACCÈS À LA BOUTIQUE',
            style: TextStyle(
              color: WebPalette.pine,
              fontSize: 11,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _inscription ? 'Créer ma boutique' : 'Connexion',
            style: TextStyle(
              color: _vertProfond,
              fontSize: 31,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _inscription
                ? 'Crée ton compte pour retrouver ta boutique sur Android et sur le web.'
                : 'Utilise ton compte $nomAppWeb. Internet est requis.',
          ),
          const SizedBox(height: 24),
          if (_inscription) ...[
            TextField(
              controller: _nomBoutique,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nom de la boutique',
              ),
            ),
            const SizedBox(height: 14),
          ],
          TextField(
            controller: _numero,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: InputDecoration(
              labelText: 'Numéro de téléphone',
              prefixText: _inscription ? '+237 ' : null,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _motDePasse,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _connexion
                ? null
                : _inscription
                ? _creerCompte()
                : _connecter(),
            decoration: const InputDecoration(labelText: 'Mot de passe'),
          ),
          if (_inscription) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _confirmation,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirmer le mot de passe',
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Au moins 6 caractères.',
              style: TextStyle(color: Color(0xFF5D716C), fontSize: 12),
            ),
            Wrap(
              spacing: 2,
              children: [
                TextButton(
                  onPressed: () => _ouvrirPageLegale('editeur'),
                  child: const Text('Informations légales'),
                ),
                TextButton(
                  onPressed: () => _ouvrirPageLegale('confidentialite'),
                  child: const Text('Confidentialité'),
                ),
              ],
            ),
          ],
          if (_erreur != null) ...[
            const SizedBox(height: 14),
            Text(_erreur!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 22),
          FilledButton(
            onPressed: _connexion
                ? null
                : _inscription
                ? _creerCompte
                : _connecter,
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Text(
                _connexion
                    ? 'Patiente…'
                    : _inscription
                    ? 'Créer mon compte$deTest'
                    : 'Ouvrir ma boutique',
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: _connexion
                ? null
                : () => setState(() {
                    _inscription = !_inscription;
                    _erreur = null;
                  }),
            child: Text(
              _inscription
                  ? 'J’ai déjà un compte : me connecter'
                  : 'Nouveau ici ? Créer mon compte$deTest',
            ),
          ),
          if (!webEnProduction) const SizedBox(height: 12),
          if (!webEnProduction)
          const Text(
            'Version de test · Utilise uniquement des données fictives.',
            style: TextStyle(color: Color(0xFF5D716C), fontSize: 12),
          ),
        ],
      ),
    ),
  );

  Widget _contenuConnecte() {
    final largeur = MediaQuery.sizeOf(context).width;
    final large = largeur >= 860;
    final recherche = _recherche.text.trim().toLowerCase();
    final visibles = _produits.where((produit) {
      final nom = (produit['name'] as String? ?? '').toLowerCase();
      final code = (produit['barcode'] as String? ?? '').toLowerCase();
      final q = (produit['quantity'] as num?)?.toInt() ?? 0;
      final min = (produit['min_quantity'] as num?)?.toInt() ?? 2;
      final garde = !_stockInitialAutorise ||
          switch (_filtreStock) {
            'bas' => q > 0 && q <= min,
            'rupture' => q <= 0,
            _ => true,
          };
      return garde && (nom.contains(recherche) || code.contains(recherche));
    }).toList();
    final ruptures = _stockInitialAutorise
        ? _produits.where((p) => (p['quantity'] as num? ?? 0) <= 0).length
        : 0;
    final articles = _stockInitialAutorise
        ? _produits.fold<int>(
            0,
            (total, p) => total + ((p['quantity'] as num?)?.toInt() ?? 0),
          )
        : 0;

    final contenu = Column(
      children: [
        _barreSuperieure(large),
        Expanded(
          child: switch (_page) {
            WebPage.accueil => _pageAccueil(large, articles, ruptures),
            WebPage.journal => _pageJournal(large),
            WebPage.caisse => _pageCaisse(large),
            WebPage.bilan => _pageBilan(large),
            WebPage.employes => WebEmployeesPage(
              shopId: _boutique!.id,
            ),
            WebPage.cycles => _pageCycles(large),
            WebPage.inventaire => _pageInventaire(large),
            WebPage.commandes => _pageCommandes(large),
            WebPage.stock => ListView.builder(
              padding: _margesPage(large),
              itemCount: visibles.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _enteteStock(
                    large,
                    articles,
                    ruptures,
                    visibles.length,
                  );
                }
                return _ligneProduit(visibles[index - 1], large);
              },
            ),
          },
        ),
        if (!large) _navigationMobile(),
      ],
    );
    return large
        ? Row(
            children: [
              _navigationLaterale(),
              Expanded(child: contenu),
            ],
          )
        : contenu;
  }

  Widget _marque({bool sombre = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: sombre ? WebPalette.mint : WebPalette.pine,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(
          Icons.storefront_rounded,
          color: sombre ? WebPalette.ink : Colors.white,
          size: 21,
        ),
      ),
      const SizedBox(width: 10),
      Text(
        'shoptrack',
        style: TextStyle(
          fontSize: 19,
          letterSpacing: -0.6,
          fontWeight: FontWeight.w700,
          color: sombre ? Colors.white : WebPalette.ink,
        ),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: sombre
              ? WebPalette.mint.withValues(alpha: .17)
              : WebPalette.mint,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          webEnProduction ? 'WEB' : 'TEST',
          style: TextStyle(
            color: sombre ? WebPalette.mint : WebPalette.pine,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
      ),
    ],
  );

  Widget _navigationLaterale() => Container(
    width: 236,
    decoration: const BoxDecoration(
      color: WebPalette.ink,
      border: Border(right: BorderSide(color: Color(0xFF285057))),
    ),
    padding: const EdgeInsets.fromLTRB(20, 26, 20, 25),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _marque(sombre: true),
        const SizedBox(height: 48),
        const Padding(
          padding: EdgeInsets.only(left: 12, bottom: 12),
          child: Text(
            'ESPACE BOUTIQUE',
            style: TextStyle(
              color: Color(0xFF9AB8B3),
              fontSize: 10,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final destination in _destinations) ...[
          _itemNavigation(
            destination.page,
            destination.label == 'Stock' ? 'Mon stock' : destination.label,
            destination.icon,
          ),
          const SizedBox(height: 6),
        ],
        const Spacer(),
        const Divider(color: Color(0xFF315057)),
        const SizedBox(height: 14),
        const Text(
          'La même boutique sur Android et sur le web$deTest.',
          style: TextStyle(color: Color(0xFFA9C3BE), fontSize: 12, height: 1.5),
        ),
        const SizedBox(height: 14),
        if (_boutique?.role == 'owner') ...[
          TextButton.icon(
            onPressed: _ouvrirJournalAudit,
            icon: const Icon(Icons.history_outlined, size: 18),
            label: const Text('Historique d’audit'),
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
          ),
          TextButton.icon(
            onPressed: _ouvrirCreationBoutique,
            icon: const Icon(Icons.add_business_outlined, size: 18),
            label: const Text('Ajouter une boutique'),
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
          ),
        ],
        TextButton.icon(
          onPressed: _ouvrirMotDePasse,
          icon: const Icon(Icons.lock_reset_outlined, size: 18),
          label: const Text('Changer mon mot de passe'),
          style: TextButton.styleFrom(foregroundColor: Colors.white70),
        ),
        TextButton.icon(
          onPressed: () => _client.auth.signOut(),
          icon: const Icon(Icons.logout, size: 18),
          label: const Text('Se déconnecter'),
          style: TextButton.styleFrom(foregroundColor: Colors.white70),
        ),
      ],
    ),
  );

  List<WebDestination> get _destinations => destinationsWeb(
    inventairePeriodique: _modeInventaire,
    cyclesActifs: _modeCycles,
    commandesActives: _commandesActives,
    estPatron: _boutique?.role == 'owner',
  );

  /// La caisse n'a pas d'onglet (comme Android) : on y entre par la carte
  /// verte de l'accueil, seulement dans les modes qui ont une caisse.
  bool get _caisseAccessible =>
      _stockInitialAutorise && !_modeInventaire && !_modeCycles;

  void _naviguer(WebPage destination) {
    if (!_destinations.any((item) => item.page == destination) &&
        !(destination == WebPage.caisse && _caisseAccessible)) {
      return;
    }
    setState(() => _page = destination);
    if (destination == WebPage.bilan && _boutique != null) {
      _chargerBilan(_boutique!);
    }
    if (destination == WebPage.accueil) {
      final maintenant = dateCamerounMaintenant();
      if (_jourJournal.year != maintenant.year ||
          _jourJournal.month != maintenant.month ||
          _jourJournal.day != maintenant.day) {
        _jourJournal = maintenant;
        final boutique = _boutique;
        if (boutique != null) _chargerJournal(boutique);
      }
    }
  }

  Widget _itemNavigation(WebPage page, String titre, IconData icone) {
    final actif = _page == page;
    return InkWell(
      onTap: () => _naviguer(page),
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        decoration: BoxDecoration(
          color: actif
              ? WebPalette.mint.withValues(alpha: .15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            Icon(
              icone,
              color: actif ? WebPalette.mint : const Color(0xFFA9C3BE),
              size: 20,
            ),
            const SizedBox(width: 11),
            Text(
              titre,
              style: TextStyle(
                color: actif ? Colors.white : const Color(0xFFA9C3BE),
                fontWeight: actif ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navigationMobile() {
    final items = _destinations;
    final visibles = items.length <= 5 ? items : items.take(4).toList();
    final autres = items.length <= 5
        ? <WebDestination>[]
        : items.skip(4).toList();
    final selection = visibles.indexWhere((item) => item.page == _page);
    return NavigationBar(
      backgroundColor: WebPalette.paper,
      elevation: 4,
      height: 68,
      selectedIndex: selection < 0 ? (autres.isEmpty ? 0 : 4) : selection,
      onDestinationSelected: (index) {
        if (index < visibles.length) {
          _naviguer(visibles[index].page);
          return;
        }
        showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (sheetContext) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in autres)
                  ListTile(
                    leading: Icon(item.icon),
                    title: Text(item.label),
                    selected: item.page == _page,
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _naviguer(item.page);
                    },
                  ),
              ],
            ),
          ),
        );
      },
      destinations: [
        for (final item in visibles)
          NavigationDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.selectedIcon),
            label: item.label,
          ),
        if (autres.isNotEmpty)
          const NavigationDestination(
            icon: Icon(Icons.more_horiz),
            label: 'Plus',
          ),
      ],
    );
  }

  /// Marges communes : un téléphone n'a pas de place pour du vide.
  EdgeInsets _margesPage(bool large) =>
      EdgeInsets.fromLTRB(large ? 40 : 16, large ? 28 : 14, large ? 40 : 16, 32);

  /// Titre de page : un seul niveau, sans surtitre ni phrase d'explication.
  Widget _titrePage(String titre, {String? sousTitre, Widget? action}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titre, style: Theme.of(context).textTheme.headlineMedium),
                  if (sousTitre != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      sousTitre,
                      style: const TextStyle(
                        color: WebPalette.muted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ?action,
          ],
        ),
      );

  /// Trois chiffres côte à côte dans un seul bloc, au lieu d'une case chacun.
  Widget _resume(List<(String, String)> chiffres) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
    decoration: BoxDecoration(
      color: WebPalette.soft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        for (final (valeur, libelle) in chiffres)
          Expanded(
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    valeur,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: WebPalette.ink,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  libelle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: WebPalette.muted, fontSize: 12),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  String _fcfaCourt(num montant) =>
      '${NumberFormat.decimalPattern('fr_FR').format(montant.round())} F';

  Widget _pageAccueil(bool large, int articles, int ruptures) {
    final caisse = _caisse;
    final patron = _boutique?.role == 'owner';
    final avecCaisse = _caisseAccessible && caisse != null;
    final alertes = _stockInitialAutorise
        ? (_produits.where((p) {
            final q = (p['quantity'] as num?)?.toInt() ?? 0;
            final min = (p['min_quantity'] as num?)?.toInt() ?? 2;
            return q <= min;
          }).toList()..sort(
            (a, b) => ((a['quantity'] as num?) ?? 0).compareTo(
              (b['quantity'] as num?) ?? 0,
            ),
          ))
        : const <Map<String, dynamic>>[];
    // Disposition de l'accueil Android (dashboard_screen.dart) : caisse en
    // grand, bénéfice et sorties côte à côte, puis les deux gestes du jour.
    return ListView(
      padding: _margesPage(large),
      children: [
        if (_proposerEcranAccueil) _bandeauEcranAccueil(),
        Row(
          children: [
            Text('Aujourd’hui', style: Theme.of(context).textTheme.headlineMedium),
            const Spacer(),
            if (avecCaisse)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: WebPalette.soft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Solde reporté : ${_fcfaCourt(caisse.totaux.morningBalance)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: WebPalette.muted,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (avecCaisse) ...[
          Material(
            color: WebPalette.pine,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _naviguer(WebPage.caisse),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Caisse actuelle (calculée)',
                            style: TextStyle(color: Colors.white, fontSize: 15),
                          ),
                        ),
                        Icon(Icons.account_balance_wallet,
                            color: Colors.white70, size: 22),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _fcfaCourt(caisse.totaux.calculatedCash),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Le bénéfice reste au patron, comme sur Android.
              Expanded(
                child: patron
                    ? _petiteCarte(
                        'Bénéfice net',
                        _fcfaCourt(caisse.totaux.netProfit),
                        Icons.trending_up,
                        WebPalette.pineDark,
                      )
                    : _petiteCarte(
                        'Ventes',
                        _fcfaCourt(caisse.totaux.totalSales),
                        Icons.shopping_bag_outlined,
                        WebPalette.pineDark,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _petiteCarte(
                  'Sorties',
                  '− ${_fcfaCourt(caisse.totaux.totalWithdrawals)}',
                  Icons.money_off,
                  WebPalette.dangerSoft,
                  onTap: caisse.clotureAujourdhui
                      ? null
                      : () => _ouvrirMouvementCaisse(soldeInitial: false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
        ],
        if (_stockInitialAutorise) ...[
          SizedBox(
            height: 58,
            child: FilledButton.icon(
              onPressed: _charge ? null : _ouvrirVente,
              icon: const Icon(Icons.point_of_sale, size: 24),
              label: const Text(
                'NOUVELLE VENTE',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        SizedBox(
          height: 50,
          child: OutlinedButton.icon(
            onPressed: () => _naviguer(WebPage.stock),
            icon: const Icon(Icons.inventory_2, size: 20),
            label: const Text(
              'Gérer mon stock',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (avecCaisse) ...[
          const SizedBox(height: 12),
          if (!caisse.clotureAujourdhui)
            SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                onPressed: _ouvrirClotureCaisse,
                icon: const Icon(Icons.lock_outline, size: 20),
                label: const Text('Clôturer la journée'),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: WebPalette.mint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock, size: 20, color: WebPalette.pineDark),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Journée clôturée')),
                  if (patron)
                    TextButton(
                      onPressed: _rouvrirJournee,
                      child: const Text('Rouvrir la journée'),
                    ),
                ],
              ),
            ),
        ],
        if (alertes.isNotEmpty) ...[
          const SizedBox(height: 26),
          Text(
            alertes.length == 1
                ? '1 ALERTE STOCK BAS'
                : '${alertes.length} ALERTES STOCK BAS',
            style: const TextStyle(
              color: WebPalette.muted,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          for (final produit in alertes.take(5))
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0,
              color: WebPalette.paper,
              child: ListTile(
                onTap: () => _ouvrirFicheProduit(produit),
                leading: _vignetteProduit(produit, 40),
                title: Text(
                  produit['name'] as String? ?? 'Produit',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: _pastilleStock(
                  (produit['quantity'] as num?)?.toInt() ?? 0,
                  (produit['min_quantity'] as num?)?.toInt() ?? 2,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _carteBilan(
    String titre,
    String valeur,
    String detail, {
    required Color fond,
    required Color encre,
  }) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: fond,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titre,
          style: TextStyle(color: encre, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            valeur,
            style: TextStyle(
              color: encre,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          style: TextStyle(color: encre.withValues(alpha: .75), fontSize: 12),
        ),
      ],
    ),
  );

  Widget _petiteCarte(
    String titre,
    String valeur,
    IconData icone,
    Color fond, {
    VoidCallback? onTap,
  }) => Material(
    color: fond,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    titre,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
                Icon(icone, color: Colors.white70, size: 20),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                valeur,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// Pastille verte (« En stock : 13 »), orange (stock bas) ou rouge
  /// (« Rupture : 0 »), comme dans le stock Android.
  Widget _pastilleStock(int quantite, int minimum) {
    final (texte, fond, encre) = quantite <= 0
        ? ('Rupture : 0', const Color(0xFFFDECEA), WebPalette.danger)
        : quantite <= minimum
        ? ('Stock bas : $quantite', const Color(0xFFFAEEDA), const Color(0xFF633806))
        : ('En stock : $quantite', WebPalette.mint, WebPalette.pineDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        texte,
        style: TextStyle(
          color: encre,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _pageJournal(bool large) {
    final entrees = _journal?.entrees ?? const <WebJournalEntry>[];
    final maintenant = dateCamerounMaintenant();
    final estAujourdhui =
        _jourJournal.year == maintenant.year &&
        _jourJournal.month == maintenant.month &&
        _jourJournal.day == maintenant.day;
    return ListView.builder(
      padding: _margesPage(large),
      itemCount: entrees.length + 1,
      itemBuilder: (context, index) {
        if (index > 0) return _carteJournal(entrees[index - 1]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _titrePage(
              'Journal de caisse',
              action: IconButton(
                tooltip: 'Actualiser',
                onPressed: _boutique == null
                    ? null
                    : () => _chargerJournal(_boutique!),
                icon: const Icon(Icons.refresh),
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: 'Jour précédent',
                  onPressed: () => _changerJourJournal(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _choisirJourJournal,
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(
                      estAujourdhui
                          ? 'Aujourd’hui'
                          : DateFormat('dd/MM/yyyy').format(_jourJournal),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Jour suivant',
                  onPressed: estAujourdhui
                      ? null
                      : () => _changerJourJournal(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_journalCharge) const LinearProgressIndicator(),
            if (_journalErreur != null)
              Text(
                _journalErreur!,
                style: const TextStyle(color: WebPalette.danger),
              ),
            if (!_journalCharge && _journalErreur == null && entrees.isEmpty)
              _messageVide(
                'Aucune opération ce jour-là.',
                'Choisis un autre jour ou synchronise Android.',
              ),
            if (entrees.isNotEmpty) ...[
              _resume([
                ('${_journal?.nombreVentes ?? 0}', 'ventes'),
                (_fcfaCourt(_journal?.totalVentes ?? 0), 'vendu'),
              ]),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    );
  }

  Widget _pageCaisse(bool large) {
    final caisse = _caisse;
    String fcfa(num montant) =>
        '${NumberFormat.decimalPattern('fr_FR').format(montant.round())} FCFA';
    final derniere = caisse?.derniereCloture;
    return ListView(
      padding: _margesPage(large),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Retour à l’accueil',
              onPressed: () => _naviguer(WebPage.accueil),
              icon: const Icon(Icons.arrow_back),
            ),
            const SizedBox(width: 4),
            Expanded(child: _titrePage(
          'Caisse',
          action: IconButton(
            tooltip: 'Actualiser la caisse',
            onPressed: _boutique == null
                ? null
                : () => _chargerCaisse(_boutique!),
            icon: const Icon(Icons.refresh),
          ),
        )),
          ],
        ),
        if (_caisseCharge) const LinearProgressIndicator(),
        if (_caisseErreur != null)
          Text(_caisseErreur!, style: const TextStyle(color: WebPalette.danger)),
        if (caisse != null) ...[
          const Text(
            'Dans le tiroir (calculé)',
            style: TextStyle(color: WebPalette.muted, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            fcfa(caisse.totaux.calculatedCash),
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: WebPalette.ink,
            ),
          ),
          const SizedBox(height: 14),
          _resume([
            (_fcfaCourt(caisse.totaux.totalSales), 'ventes'),
            (_fcfaCourt(caisse.totaux.totalIncoming), 'entrées'),
            ('− ${_fcfaCourt(caisse.totaux.totalWithdrawals)}', 'sorties'),
          ]),
          const SizedBox(height: 16),
          if (!caisse.clotureAujourdhui)
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: _ouvrirClotureCaisse,
                icon: const Icon(Icons.task_alt, size: 20),
                label: const Text('Clôturer la journée'),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: WebPalette.mint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline, size: 20, color: WebPalette.pine),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Journée clôturée')),
                  if (_boutique?.role == 'owner')
                    TextButton(
                      onPressed: _rouvrirJournee,
                      child: const Text('Rouvrir la journée'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => _ouvrirMouvementCaisse(soldeInitial: false),
                style: FilledButton.styleFrom(
                  backgroundColor: WebPalette.danger,
                ),
                icon: const Icon(Icons.money_off, size: 18),
                label: const Text('Enregistrer une sortie'),
              ),
              if (!caisse.aDesOperations)
                OutlinedButton.icon(
                  onPressed: () => _ouvrirMouvementCaisse(soldeInitial: true),
                  icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                  label: const Text('Définir le solde de départ'),
                ),
            ],
          ),
          if (derniere != null) ...[
            const SizedBox(height: 20),
            Text('Dernière clôture', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              '${derniere['closing_date']} · compté '
              '${fcfa((derniere['physical_cash'] as num?) ?? 0)} · écart '
              '${fcfa((derniere['cash_gap'] as num?) ?? 0)}',
              style: const TextStyle(color: WebPalette.muted),
            ),
            if ((derniere['note'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 4),
              Text(
                'Note : ${derniere['note']}',
                style: const TextStyle(color: WebPalette.muted, fontSize: 13),
              ),
            ],
          ],
          const SizedBox(height: 20),
          Text('Derniers mouvements', style: Theme.of(context).textTheme.headlineSmall),
          if (caisse.mouvementsRecents.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Aucun mouvement de caisse.',
                style: TextStyle(color: WebPalette.muted),
              ),
            ),
          for (final mouvement in caisse.mouvementsRecents)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                mouvement['type'] == 'withdrawal'
                    ? Icons.north_east : Icons.south_west,
                size: 20,
                color: mouvement['type'] == 'withdrawal'
                    ? WebPalette.danger : WebPalette.pine,
              ),
              title: Text(mouvement['category'] as String? ??
                  (mouvement['type'] == 'morning_balance'
                      ? 'Solde de départ' : 'Mouvement')),
              subtitle: Text(DateFormat('dd/MM HH:mm').format(
                heureCameroun(DateTime.parse(mouvement['created_at'] as String)))),
              trailing: Text(
                '${mouvement['type'] == 'withdrawal' ? '− ' : ''}'
                '${fcfa(mouvement['amount'] as num)}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: mouvement['type'] == 'withdrawal'
                      ? WebPalette.danger
                      : WebPalette.ink,
                ),
              ),
            ),
          const SizedBox(height: 20),
          Text('Journées clôturées',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          if (caisse.cloturesRecentes.isEmpty)
            const Text(
              'Aucune journée clôturée pour l’instant.',
              style: TextStyle(color: WebPalette.muted),
            ),
          for (final cloture in caisse.cloturesRecentes)
            CarteCloture(cloture: cloture, fcfa: fcfa),
        ],
      ],
    );
  }

  /// Sur iPhone, le seul moyen d'avoir ShopTrack comme une app : le geste
  /// Safari, qu'aucun site ne peut faire à la place de l'utilisateur.
  Widget _bandeauEcranAccueil() => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
    decoration: BoxDecoration(
      color: WebPalette.mint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.add_to_home_screen, color: WebPalette.pineDark),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mets ShopTrack sur ton écran d’accueil',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: WebPalette.pineDark,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Touche Partager (le carré avec une flèche vers le haut), '
                'puis « Sur l’écran d’accueil » (Add to Home Screen). '
                'Tu ne le vois pas ? Touche d’abord « Plus » (View More).',
                style: TextStyle(fontSize: 13, color: WebPalette.ink),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Ne plus afficher',
          visualDensity: VisualDensity.compact,
          onPressed: () {
            masquerAjoutEcranAccueil();
            setState(() => _proposerEcranAccueil = false);
          },
          icon: const Icon(Icons.close, size: 20, color: WebPalette.muted),
        ),
      ],
    ),
  );

  /// La réponse que le patron cherche en ouvrant le bilan, avant le détail.
  Widget _carteGagne(WebBilanData bilan) {
    final gain = gainDuMois(
      totalVentes: bilan.totalVentes,
      beneficeBrut: bilan.beneficeBrutVentes,
      depenses: bilan.depenses,
      ecarts: ecartsDeCaisse(bilan.clotures),
    );
    if (gain == null) return const SizedBox.shrink();
    final perte = gain.gagne < 0;
    final encre = perte ? WebPalette.danger : const Color(0xFF27500A);
    String signe(int v) => v < 0 ? '− ${_fcfaCourt(-v)}' : '+ ${_fcfaCourt(v)}';
    Widget detail(String libelle, String valeur) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(libelle,
                style: const TextStyle(color: WebPalette.muted, fontSize: 13)),
          ),
          Text(valeur,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: perte ? const Color(0xFFFDECEA) : const Color(0xFFEAF3DE),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            perte ? 'Ce mois, tu as perdu' : 'Ce mois, tu as gagné',
            style: TextStyle(color: encre, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            _fcfaCourt(gain.gagne.abs()),
            style: TextStyle(
                color: encre, fontSize: 30, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          detail('Ventes', _fcfaCourt(gain.ventes)),
          detail('Coût des produits vendus', '− ${_fcfaCourt(gain.coutProduits)}'),
          detail('Dépenses', '− ${_fcfaCourt(gain.depenses)}'),
          detail('Écarts de caisse', gain.ecarts == 0 ? '0 F' : signe(gain.ecarts)),
          if (bilan.journeesNonCloturees > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${bilan.journeesNonCloturees} journée(s) non clôturée(s) : '
                'leur caisse n’a pas été comptée.',
                style: const TextStyle(color: WebPalette.muted, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pageBilan(bool large) {
    final bilan = _bilan;
    final maintenant = dateCamerounMaintenant();
    final moisCourant =
        _moisBilan.year == maintenant.year &&
        _moisBilan.month == maintenant.month;
    String fcfa(num montant) =>
        '${NumberFormat.decimalPattern('fr_FR').format(montant)} FCFA';
    final avecCaisse = _stockInitialAutorise && !_modeInventaire;
    // Disposition du bilan Android : le mois dans une bande verte, encaissé
    // et bénéfice côte à côte, les sorties en rouge, puis semaines, écarts et
    // jour par jour.
    return ListView(
      padding: _margesPage(large),
      children: [
        _titrePage(
          'Bilan',
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bilan != null && avecCaisse)
                IconButton(
                  tooltip: 'Exporter le bilan PDF',
                  onPressed: () async {
                    try {
                      await imprimerBilanSimpleWeb(
                        nomBoutique: _boutique?.nom ?? 'Boutique',
                        mois: _moisBilan,
                        bilan: bilan,
                      );
                    } catch (_) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Export PDF indisponible sur ce navigateur.',
                            ),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                ),
              IconButton(
                tooltip: 'Actualiser le bilan',
                onPressed: _boutique == null
                    ? null
                    : () => _chargerBilan(_boutique!),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: WebPalette.pine,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Mois précédent',
                onPressed: () => _changerMoisBilan(-1),
                icon: const Icon(Icons.chevron_left, color: Colors.white),
              ),
              Expanded(
                child: Text(
                  toBeginningOfSentenceCase(
                    DateFormat('MMMM yyyy', 'fr').format(_moisBilan),
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Mois suivant',
                onPressed: moisCourant ? null : () => _changerMoisBilan(1),
                icon: Icon(
                  Icons.chevron_right,
                  color: moisCourant ? Colors.white38 : Colors.white,
                ),
              ),
            ],
          ),
        ),
        if (_bilanCharge) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
        ],
        if (_bilanErreur != null) ...[
          const SizedBox(height: 16),
          Text(_bilanErreur!, style: const TextStyle(color: WebPalette.danger)),
        ],
        if (bilan != null) ...[
          if (avecCaisse && !_modeInventaire) _carteGagne(bilan),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _carteBilan(
                  _modeInventaire ? 'Recettes déclarées' : 'Encaissé',
                  _fcfaCourt(
                    _modeInventaire ? bilan.totalRecettes : bilan.totalVentes,
                  ),
                  _modeInventaire
                      ? '${bilan.nombreRecettes} journée(s) saisie(s)'
                      : '${bilan.nombreVentes} vente(s)',
                  fond: WebPalette.mint,
                  encre: WebPalette.pineDark,
                ),
              ),
              if (avecCaisse) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _carteBilan(
                    'Bénéfice net',
                    bilan.beneficeNetVentes == null
                        ? '—'
                        : _fcfaCourt(bilan.beneficeNetVentes!),
                    bilan.beneficeBrutVentes == null
                        ? 'coût inconnu'
                        : 'marge brute ${_fcfaCourt(bilan.beneficeBrutVentes!)}',
                    fond: const Color(0xFFEAF3DE),
                    encre: const Color(0xFF27500A),
                  ),
                ),
              ],
            ],
          ),
          if (avecCaisse) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
              decoration: BoxDecoration(
                color: WebPalette.paper,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF5B7B1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sorties de caisse ce mois',
                    style: TextStyle(color: WebPalette.muted, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '− ${_fcfaCourt(bilan.depenses + bilan.deplacements)}',
                    style: const TextStyle(
                      color: WebPalette.danger,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Dépensé ${_fcfaCourt(bilan.depenses)} · déplacé hors du '
                    'tiroir ${_fcfaCourt(bilan.deplacements)}',
                    style: const TextStyle(
                      color: WebPalette.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (bilan.beneficeBrutVentes == null) ...[
              const SizedBox(height: 10),
              const Text(
                'Certaines ventes n’ont pas de coût connu : le bénéfice est masqué.',
                style: TextStyle(color: WebPalette.danger),
              ),
            ],
          ],
          if (_commandesActives) ...[
            const SizedBox(height: 32),
            Text(
              'Commandes livrées',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Une commande compte le mois de sa livraison, même si un acompte a été versé avant.',
              style: TextStyle(color: WebPalette.muted),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _indicateur(
                  fcfa(bilan.totalCommandesLivrees),
                  'chiffre d’affaires commandes',
                  Icons.shopping_bag_outlined,
                ),
                _indicateur(
                  '${bilan.commandesLivrees}',
                  'livrées',
                  Icons.task_alt_outlined,
                ),
                _indicateur(
                  fcfa(bilan.encoreDuCommandes),
                  'encore dû, toutes périodes',
                  Icons.account_balance_wallet_outlined,
                ),
                if (bilan.beneficeCommandes != null)
                  _indicateur(
                    fcfa(bilan.beneficeCommandes!),
                    'bénéfice commandes',
                    Icons.trending_up_outlined,
                  ),
              ],
            ),
            if (bilan.commandesSansCout > 0) ...[
              const SizedBox(height: 12),
              Text(
                '${bilan.commandesSansCout} commande(s) livrée(s) sans coût saisi : bénéfice non calculable.',
                style: const TextStyle(
                  color: WebPalette.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
          // Les trois lectures de l'écran Android : le rythme du mois, les
          // écarts constatés, puis le jour par jour. Elles reposent toutes sur
          // les clôtures de caisse, donc sur le seul mode qui en tient : même
          // garde que le bouton PDF juste au-dessus. En inventaire périodique
          // il n'y a pas de caisse clôturée, et en cycles l'onglet Caisse
          // n'existe même pas — un bloc « écarts de caisse » y annoncerait
          // des zéros pour une caisse que la boutique ne tient pas.
          if (_stockInitialAutorise && !_modeInventaire) ...[
            if (bilan.journeesNonCloturees > 0) ...[
              const SizedBox(height: 26),
              AvertissementJourneesOubliees(
                nombre: bilan.journeesNonCloturees,
              ),
            ],
            const SizedBox(height: 30),
            const TitreSection('VENTES PAR SEMAINE'),
            const SizedBox(height: 14),
            BarresSemaines(tranches: bilan.ventesParTranche, fcfa: fcfa),
            const SizedBox(height: 30),
            const TitreSection('ÉCARTS DE CAISSE'),
            const SizedBox(height: 14),
            BlocEcartsDeCaisse(clotures: bilan.clotures, fcfa: fcfa),
            const SizedBox(height: 30),
            const TitreSection('DÉTAIL PAR JOUR'),
            const SizedBox(height: 12),
            if (bilan.clotures.isEmpty)
              const Text('Aucune journée clôturée ce mois-ci.')
            else
              TableauParJour(clotures: bilan.clotures, fcfa: fcfa),
          ],
        ],
      ],
    );
  }

  Widget _messageVide(String titre, String suite) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Column(
      children: [
        Text(
          titre,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(
          suite,
          textAlign: TextAlign.center,
          style: const TextStyle(color: WebPalette.muted, fontSize: 13),
        ),
      ],
    ),
  );

  /// Une ligne de liste, comme une conversation WhatsApp : pas de cadre, un
  /// trait fin entre deux lignes. Un toucher déplie le détail.
  Widget _carteJournal(WebJournalEntry entree) => Column(
    children: [
      ExpansionTile(
        key: ValueKey(entree.id),
        tilePadding: const EdgeInsets.symmetric(horizontal: 2),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: entree.sortie
              ? const Color(0xFFFDECEA)
              : entree.estVente
              ? WebPalette.mint
              : WebPalette.soft,
          child: Icon(
            entree.sortie
                ? Icons.north_east
                : entree.estVente
                ? Icons.shopping_bag_outlined
                : Icons.account_balance_wallet_outlined,
            size: 18,
            color: entree.sortie ? WebPalette.danger : WebPalette.pine,
          ),
        ),
        title: Text(
          entree.titre,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
        subtitle: Text(
          DateFormat('HH:mm').format(entree.date),
          style: const TextStyle(color: WebPalette.muted, fontSize: 12),
        ),
        trailing: Text(
          entree.sortie
              ? '− ${_fcfaCourt(entree.montant)}'
              : _fcfaCourt(entree.montant),
          style: TextStyle(
            color: entree.sortie ? WebPalette.danger : WebPalette.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 0, 8, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                entree.details.isEmpty
                    ? 'Aucun détail supplémentaire.'
                    : entree.details.join('\n'),
                style: const TextStyle(color: WebPalette.muted, height: 1.5),
              ),
            ),
          ),
        ],
      ),
      const Divider(indent: 56),
    ],
  );

  String _nomProduit(String id) =>
      _produits
          .where((produit) => produit['id'] == id)
          .map((produit) => produit['name'] as String? ?? 'Produit')
          .firstOrNull ??
      'Produit';

  Widget _enteteModule(
    bool large,
    String etiquette,
    String titre,
    String description,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        etiquette,
        style: const TextStyle(
          color: WebPalette.pine,
          fontSize: 11,
          letterSpacing: 1.6,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 9),
      Text(
        titre,
        style: Theme.of(
          context,
        ).textTheme.headlineLarge?.copyWith(fontSize: large ? 38 : 31),
      ),
      const SizedBox(height: 7),
      Text(
        description,
        style: const TextStyle(color: WebPalette.muted, fontSize: 14),
      ),
      const SizedBox(height: 18),
      TextButton.icon(
        onPressed: _boutique == null || _modeCharge
            ? null
            : () => _chargerDonneesMode(_boutique!),
        icon: const Icon(Icons.refresh, size: 18),
        label: const Text('Actualiser'),
      ),
      if (_modeCharge) const LinearProgressIndicator(),
      if (_modeErreur != null)
        Text(_modeErreur!, style: const TextStyle(color: WebPalette.danger)),
      const SizedBox(height: 16),
    ],
  );

  Widget _ligneModule({
    required IconData icone,
    required String titre,
    required String sousTitre,
    String? fin,
  }) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: WebPalette.paper,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: WebPalette.line),
    ),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: WebPalette.canvas,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icone, color: WebPalette.pine, size: 19),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titre,
                style: const TextStyle(
                  color: WebPalette.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                sousTitre,
                style: const TextStyle(color: WebPalette.muted, fontSize: 12),
              ),
              if (fin != null && MediaQuery.sizeOf(context).width < 650) ...[
                const SizedBox(height: 7),
                Text(
                  fin,
                  style: const TextStyle(
                    color: WebPalette.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (fin != null && MediaQuery.sizeOf(context).width >= 650)
          Text(
            fin,
            style: const TextStyle(
              color: WebPalette.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    ),
  );

  Widget _pageInventaire(bool large) {
    final recettes = _inventaire?.recettes ?? const <Map<String, dynamic>>[];
    final comptages = _inventaire?.comptages ?? const <Map<String, dynamic>>[];
    return ListView(
      padding: EdgeInsets.fromLTRB(
        large ? 44 : 20,
        large ? 36 : 25,
        large ? 44 : 20,
        40,
      ),
      children: [
        _enteteModule(
          large,
          'MODE PÉRIODIQUE',
          'Inventaire',
          'Recettes et comptages confirmés par le serveur.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _modeCharge ? null : () => _ouvrirRecette(),
            icon: const Icon(Icons.add),
            label: const Text('Noter une recette'),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _indicateur(
              '${recettes.length}',
              'recettes récentes',
              Icons.payments_outlined,
            ),
            _indicateur(
              '${comptages.length}',
              'comptages récents',
              Icons.fact_check_outlined,
            ),
          ],
        ),
        const SizedBox(height: 27),
        const Text(
          'Recettes récentes',
          style: TextStyle(
            color: WebPalette.ink,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 11),
        if (!_modeCharge && _modeErreur == null && recettes.isEmpty)
          _messageVide(
            'Aucune recette synchronisée.',
            'Les recettes saisies sur Android apparaissent après synchronisation.',
          ),
        for (final recette in recettes.take(10))
          InkWell(
            onTap: () => _ouvrirRecette(recette),
            borderRadius: BorderRadius.circular(12),
            child: _ligneModule(
              icone: Icons.payments_outlined,
              titre: recette['date'] as String? ?? 'Jour',
              sousTitre: 'Recette de la boutique · toucher pour corriger',
              fin: '${((recette['amount'] as num?) ?? 0).round()} FCFA',
            ),
          ),
        const SizedBox(height: 25),
        const Text(
          'Derniers comptages',
          style: TextStyle(
            color: WebPalette.ink,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 11),
        if (!_modeCharge && _modeErreur == null && comptages.isEmpty)
          _messageVide(
            'Aucun comptage synchronisé.',
            'Le premier comptage pose le point de départ de l’inventaire.',
          ),
        for (final comptage in comptages.take(15))
          _ligneModule(
            icone: Icons.fact_check_outlined,
            titre: _nomProduit(comptage['product_id'] as String),
            sousTitre: DateFormat('dd/MM/yyyy').format(
              DateTime.parse(comptage['counted_at'] as String).toLocal(),
            ),
            fin: '${comptage['counted_quantity']} compté(s)',
          ),
      ],
    );
  }

  Widget _pageCycles(bool large) {
    final cycles = _cycles?.cycles ?? const <Map<String, dynamic>>[];
    final ouverts = cycles.where((cycle) => cycle['status'] == 'open').length;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        large ? 44 : 20,
        large ? 36 : 25,
        large ? 44 : 20,
        40,
      ),
      children: [
        _enteteModule(
          large,
          'UNITÉS & ARRIVAGES',
          'Cycles',
          'Arrivages de la boutique, visibles pour le propriétaire.',
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _indicateur('$ouverts', 'cycles ouverts', Icons.autorenew_outlined),
            _indicateur(
              '${cycles.length}',
              'cycles récents',
              Icons.inventory_2_outlined,
            ),
          ],
        ),
        const SizedBox(height: 27),
        const Text(
          'Arrivages récents',
          style: TextStyle(
            color: WebPalette.ink,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 11),
        if (!_modeCharge && _modeErreur == null && cycles.isEmpty)
          _messageVide(
            'Aucun cycle synchronisé.',
            'Un arrivage créé sur Android apparaîtra ici après synchronisation.',
          ),
        for (final cycle in cycles)
          _ligneModule(
            icone: Icons.autorenew_outlined,
            titre: _nomProduit(cycle['product_id'] as String),
            sousTitre:
                '${DateFormat('dd/MM/yyyy').format(DateTime.parse(cycle['opened_at'] as String).toLocal())} · ${cycle['status'] == 'open' ? 'Ouvert' : 'Fermé'}',
            fin: '${cycle['quantity_received']} unités',
          ),
      ],
    );
  }

  Widget _pageCommandes(bool large) {
    final dossiers = _commandes?.dossiers ?? const <Map<String, dynamic>>[];
    final enCours = dossiers
        .where((d) => d['statut'] != 'terminee' && d['statut'] != 'annulee')
        .length;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        large ? 44 : 20,
        large ? 36 : 25,
        large ? 44 : 20,
        40,
      ),
      children: [
        _enteteModule(
          large,
          'DEMANDES & ACOMPTES',
          'Commandes',
          'Dossiers et soldes recalculés depuis les paiements.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _modeCharge ? null : _ouvrirCommande,
            icon: const Icon(Icons.add),
            label: const Text('Nouvelle demande'),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _indicateur('$enCours', 'à suivre', Icons.assignment_outlined),
            _indicateur(
              '${dossiers.length}',
              'dossiers récents',
              Icons.folder_outlined,
            ),
          ],
        ),
        const SizedBox(height: 27),
        const Text(
          'Dossiers récents',
          style: TextStyle(
            color: WebPalette.ink,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 11),
        if (!_modeCharge && _modeErreur == null && dossiers.isEmpty)
          _messageVide(
            'Aucune commande synchronisée.',
            'Les demandes créées sur Android apparaissent après synchronisation.',
          ),
        for (final dossier in dossiers)
          InkWell(
            onTap: () => _ouvrirDetailCommande(dossier),
            borderRadius: BorderRadius.circular(12),
            child: _ligneModule(
              icone: Icons.assignment_outlined,
              titre:
                  _commandes?.clients[dossier['client_id'] as String] ??
                  'Client',
              sousTitre:
                  '${dossier['description']} · ${dossier['statut']} · ouvrir le dossier',
              fin: _libelleSoldeCommande(dossier),
            ),
          ),
        const SizedBox(height: 12),
        const Text(
          'Le solde est le prix accepté moins les paiements nets. Il ne représente pas la caisse.',
          style: TextStyle(color: WebPalette.muted, fontSize: 12),
        ),
      ],
    );
  }

  String _libelleSoldeCommande(Map<String, dynamic> dossier) {
    final solde = _commandes?.solde(dossier);
    if (solde == null) return 'Prix à fixer';
    if (solde == 0) return 'Soldée';
    if (solde < 0) return '${-solde} FCFA de trop-perçu';
    return '$solde FCFA dus';
  }

  Widget _selecteurBoutique() => DropdownButtonHideUnderline(
    child: DropdownButton<String>(
      value: _boutique?.id,
      isDense: true,
      isExpanded: true,
      // En-tête vert, comme Android : texte et flèche en blanc, la liste
      // déroulée garde un fond blanc.
      iconEnabledColor: Colors.white,
      dropdownColor: WebPalette.paper,
      icon: const Icon(Icons.arrow_drop_down),
      selectedItemBuilder: (_) => [
        for (final b in _boutiques)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              b.nom,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
      items: [
        for (final b in _boutiques)
          DropdownMenuItem(
            value: b.id,
            child: Text(b.nom, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (id) {
        final b = _boutiques.where((x) => x.id == id).firstOrNull;
        if (b != null) _chargerProduits(b);
      },
    ),
  );

  Widget _barreSuperieure(bool large) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: large ? 44 : 8,
      vertical: large ? 18 : 6,
    ),
    decoration: const BoxDecoration(color: WebPalette.pine),
    child: large
        ? Row(
            children: [
              const Text(
                'Espace boutique',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const Spacer(),
              if (_boutiques.isNotEmpty)
                SizedBox(width: 230, child: _selecteurBoutique()),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.storefront,
                    size: 20,
                    color: WebPalette.pine,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _boutiques.isEmpty
                        ? _marque(sombre: true)
                        : _selecteurBoutique(),
                  ),
                  if (!webEnProduction)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      'TEST',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Compte',
                    icon: const Icon(Icons.settings, color: Colors.white),
                    onSelected: (value) {
                      if (value == 'logout') _client.auth.signOut();
                      if (value == 'password') _ouvrirMotDePasse();
                      if (value == 'reglages') _ouvrirReglagesBoutique();
                      if (value == 'audit') _ouvrirJournalAudit();
                      if (value == 'boutique') _ouvrirCreationBoutique();
                    },
                    itemBuilder: (_) => [
                      if (_boutique?.role == 'owner') ...[
                        // Pas de « Réglages de la boutique » : le web reste
                        // en mode simple (décision d'Ulrich, 24/12/2026).
                        // Changer de mode se fait sur Android.
                        const PopupMenuItem(
                          value: 'audit',
                          child: Text('Historique d’audit'),
                        ),
                        const PopupMenuItem(
                          value: 'boutique',
                          child: Text('Ajouter une boutique'),
                        ),
                      ],
                      const PopupMenuItem(
                        value: 'password',
                        child: Text('Changer mon mot de passe'),
                      ),
                      const PopupMenuItem(
                        value: 'logout',
                        child: Text('Se déconnecter'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
  );

  Widget _enteteStock(
    bool large,
    int articles,
    int ruptures,
    int nombreVisibles,
  ) {
    final patron = _boutique?.role == 'owner';
    final resume = [
      '${_produits.length} produit${_produits.length > 1 ? 's' : ''}',
      if (_stockInitialAutorise) '$articles articles',
      if (_stockInitialAutorise && ruptures > 0) '$ruptures en rupture',
      if (!_stockInitialAutorise)
        'stock géré dans ${_modeInventaire ? 'Inventaire' : 'Cycles'}',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _titrePage(
          'Mon stock',
          sousTitre: resume,
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (patron)
                FilledButton.icon(
                  onPressed: _charge ? null : _ouvrirCreationProduit,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(large ? 'Ajouter un produit' : 'Ajouter'),
                ),
              PopupMenuButton<String>(
                tooltip: 'Plus d’actions',
                icon: const Icon(Icons.more_vert),
                onSelected: (choix) {
                  switch (choix) {
                    case 'actualiser':
                      if (_boutique != null) _chargerProduits(_boutique!);
                    case 'archives':
                      _ouvrirArchives();
                    case 'importer':
                      if (!_transfertCatalogue) _importerCatalogue();
                    case 'exporter':
                      _exporterCatalogue(modele: false);
                    case 'modele':
                      _exporterCatalogue(modele: true);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'actualiser',
                    child: Text('Actualiser'),
                  ),
                  if (patron && _stockInitialAutorise) ...[
                    const PopupMenuItem(
                      value: 'archives',
                      child: Text('Archives'),
                    ),
                    PopupMenuItem(
                      value: 'importer',
                      enabled: !_transfertCatalogue,
                      child: Text(_transfertCatalogue
                          ? 'Import en cours…' : 'Importer CSV'),
                    ),
                    const PopupMenuItem(
                      value: 'exporter',
                      child: Text('Exporter CSV'),
                    ),
                    const PopupMenuItem(
                      value: 'modele',
                      child: Text('Modèle CSV'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (patron && _stockInitialAutorise)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: WebPalette.pineDark,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Valeur totale du stock',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
                Text(
                  _fcfaCourt(_valeurStockAchat),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        TextField(
          controller: _recherche,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Chercher un nom ou un code-barres',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: IconButton(
              tooltip: 'Scanner un QR ou un code-barres',
              onPressed: _scannerCatalogue,
              icon: const Icon(Icons.qr_code_scanner, color: WebPalette.pine),
            ),
          ),
        ),
        if (_stockInitialAutorise) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final (cle, libelle) in const [
                ('tous', 'Tous'),
                ('bas', 'Stock bas'),
                ('rupture', 'Rupture'),
              ])
                ChoiceChip(
                  label: Text(libelle),
                  selected: _filtreStock == cle,
                  showCheckmark: false,
                  selectedColor: WebPalette.pine,
                  backgroundColor: WebPalette.paper,
                  labelStyle: TextStyle(
                    color: _filtreStock == cle ? Colors.white : WebPalette.ink,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: const StadiumBorder(),
                  onSelected: (_) => setState(() => _filtreStock = cle),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (_charge) const LinearProgressIndicator(),
        if (_erreur != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_erreur!, style: const TextStyle(color: WebPalette.danger)),
          ),
        if (!_charge && _boutiques.isEmpty)
          _messageVide('Aucune boutique accessible.', 'Ce compte n’est rattaché à aucune boutique.'),
        if (!_charge && _boutique != null && _produits.isEmpty && _erreur == null)
          _messageVide(
            'Le catalogue est vide',
            patron
                ? 'Ajoute un premier produit pour commencer.'
                : 'Le propriétaire n’a pas encore ajouté de produit.',
          ),
        if (!_charge && _produits.isNotEmpty && nombreVisibles == 0)
          _messageVide(
            'Aucun produit trouvé.',
            _filtreStock == 'tous'
                ? 'Essaie le nom ou le code.'
                : 'Aucun produit dans ce filtre.',
          ),
      ],
    );
  }

  Widget _indicateur(
    String valeur,
    String libelle,
    IconData icone, {
    bool alerte = false,
  }) => Container(
    constraints: const BoxConstraints(minWidth: 140),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: alerte ? const Color(0xFFFEECEB) : WebPalette.soft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          valeur,
          style: TextStyle(
            color: alerte ? WebPalette.danger : WebPalette.ink,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          libelle,
          style: const TextStyle(color: WebPalette.muted, fontSize: 12),
        ),
      ],
    ),
  );

  Widget _ligneProduit(Map<String, dynamic> produit, bool large) {
    final nom = produit['name'] as String? ?? 'Produit';
    final quantite = (produit['quantity'] as num?)?.toInt() ?? 0;
    final minimum = (produit['min_quantity'] as num?)?.toInt() ?? 2;
    final prix = (produit['sell_price'] as num?)?.round() ?? 0;
    final rupture = quantite <= 0 && _stockInitialAutorise;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: WebPalette.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: rupture
            ? const BorderSide(color: Color(0xFFF5B7B1))
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _ouvrirFicheProduit(produit),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Row(
            children: [
              _vignetteProduit(produit, 54),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nom,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: rupture ? WebPalette.muted : WebPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_stockInitialAutorise)
                      _pastilleStock(quantite, minimum)
                    else
                      Text(
                        'Stock géré dans '
                        '${_modeInventaire ? 'Inventaire' : 'Cycles'}',
                        style: const TextStyle(
                          color: WebPalette.muted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                _fcfaCourt(prix),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: rupture ? WebPalette.muted : WebPalette.pine,
                ),
              ),
              // Ajouter du stock revient plus souvent que modifier la fiche
              // (choix d'Ulrich) : la modification reste dans la fiche.
              if (_boutique?.role == 'owner' && _caisseAccessible)
                Padding(
                  padding: const EdgeInsets.only(left: 8, right: 4),
                  child: FilledButton.tonalIcon(
                    onPressed: () => _ouvrirRechargeProduit(produit),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      backgroundColor: WebPalette.mint,
                      foregroundColor: WebPalette.pineDark,
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(
                      'Stock',
                      semanticsLabel: 'Ajouter du stock à $nom',
                    ),
                  ),
                )
              else if (_boutique?.role == 'owner')
                IconButton(
                  tooltip: 'Modifier $nom',
                  onPressed: () => _ouvrirModificationProduit(produit),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vignetteProduit(Map<String, dynamic> produit, double taille) =>
      Container(
        width: taille,
        height: taille,
        decoration: BoxDecoration(
          color: WebPalette.soft,
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: WebProductPhoto(url: produit['photo_url'] as String?),
      );
}

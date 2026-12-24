/// Proposer d'ajouter le site à l'écran d'accueil de l'iPhone.
///
/// Safari ne laisse aucun site afficher un vrai bouton « Installer » : on ne
/// peut qu'expliquer le geste (Partager → Sur l'écran d'accueil). La
/// détection vit dans `web/index.html` ; hors navigateur (tests), rien.
library;

export 'web_ecran_accueil_stub.dart'
    if (dart.library.js_interop) 'web_ecran_accueil_js.dart';

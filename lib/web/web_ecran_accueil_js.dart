import 'dart:js_interop';

@JS('shoptrackProposerEcranAccueil')
external JSFunction? get _proposer;

@JS('shoptrackMasquerEcranAccueil')
external JSFunction? get _masquer;

/// Vrai sur iPhone ou iPad, quand le site n'est pas déjà ouvert depuis
/// l'écran d'accueil et que le bandeau n'a pas été fermé.
bool proposerAjoutEcranAccueil() {
  final reponse = _proposer?.callAsFunction();
  return reponse.isA<JSBoolean>() && (reponse as JSBoolean).toDart;
}

void masquerAjoutEcranAccueil() => _masquer?.callAsFunction();

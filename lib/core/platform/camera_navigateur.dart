/// Éteindre la caméra du navigateur quand le scanner se ferme.
///
/// `mobile_scanner` 7.4.0 (web) n'arrête jamais les pistes vidéo : après le
/// scanner, la caméra restait allumée (point vert, « Stop camera recording? »
/// sur iPhone). `web/index.html` garde chaque flux caméra ouvert et les
/// éteint ici. Sur Android et iOS natifs, rien à faire.
library;

export 'camera_navigateur_stub.dart'
    if (dart.library.js_interop) 'camera_navigateur_js.dart';

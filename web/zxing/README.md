# zxing-wasm 3.1.1 (lecteur de codes-barres du scanner web)

Copie de `dist/iife/reader/index.js` et `dist/reader/zxing_reader.wasm` du
paquet npm `zxing-wasm@3.1.1` (licence MIT, voir `LICENSE`), la version
attendue par `mobile_scanner` 7.4.0 (`zxingWasmVersion`).

Pourquoi ici : par défaut le moteur `.wasm` est téléchargé depuis
fastly.jsdelivr.net. Dans l'app ajoutée à l'écran d'accueil de l'iPhone, ce
téléchargement échoue (« both async and sync fetching of the wasm failed ») et
aucun code n'est lu. Servis par notre site, les deux fichiers se chargent
partout. Chargement et chemin du moteur : `web/index.html`.

En changeant de version de `mobile_scanner`, reprendre la version de zxing-wasm
qu'il attend (`lib/src/web/web_library_versions.dart`).

/// Une seule base de code pour deux sites : le test (staging) et celui des
/// clients (production). Le choix se fait à la construction, jamais à
/// l'exécution, pour qu'un site ne puisse pas changer de base en route.
///
/// `scripts/construire_staging_web.sh` → staging (par défaut) ;
/// `scripts/construire_production_web.sh` → production.
const webBackend = String.fromEnvironment(
  'SHOPTRACK_WEB_BACKEND',
  defaultValue: 'staging',
);

const webEnProduction = webBackend == 'production';

/// « ShopTrack TEST » sur le site de test, pour ne jamais confondre les deux.
const nomAppWeb = webEnProduction ? 'ShopTrack' : 'ShopTrack TEST';

/// « de test » dans les phrases du site de test, rien sur celui des clients.
const deTest = webEnProduction ? '' : ' de test';

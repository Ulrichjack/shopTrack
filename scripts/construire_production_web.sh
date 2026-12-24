#!/usr/bin/env bash
# Site web des CLIENTS, branché sur la base de production.
# Le site de test reste construit par construire_staging_web.sh (build/web).
set -euo pipefail
cd "$(dirname "$0")/.."

sdk_flutter="$(sed -n 's/^flutter.sdk=//p' android/local.properties | head -n 1)/bin/flutter"
if [ ! -x "$sdk_flutter" ]; then
  echo 'SDK Flutter introuvable' >&2
  exit 1
fi

sortie="$PWD/build/web-production"

# L'URL et la clé publique viennent de lib/supabase_config.dart (production) :
# la sécurité repose sur RLS, pas sur le secret de cette clé.
"$sdk_flutter" build web --release --pwa-strategy=none -t lib/web/main_web.dart \
  --output "$sortie" \
  --dart-define=SHOPTRACK_WEB_BACKEND=production

# Le titre de l'onglet, de l'écran d'accueil et du manifeste : sans « TEST ».
sed -i -e 's/ShopTrack TEST/ShopTrack/g' -e 's/ sur le web de test\././' \
  "$sortie/index.html" "$sortie/manifest.json"
if grep -q 'ShopTrack TEST' "$sortie/index.html" "$sortie/manifest.json"; then
  echo 'Mention TEST restée dans le site de production' >&2
  exit 1
fi

mkdir -p "$sortie/legal"
cp website/legal/*.html "$sortie/legal/"

echo "Web de PRODUCTION construit dans $sortie (base des clients)."

#!/bin/bash
# Builds the public browser version into build/site (~/src/utils/site_app).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

flutter pub get
flutter build web --release --no-wasm-dry-run --csp --no-web-resources-cdn --no-source-maps \
    --base-href "${SITE_BASE:-/apps/plainfix/}" --dart-define=SITE_APP=true \
    -o build/site
find build/site -name '*.map' -delete

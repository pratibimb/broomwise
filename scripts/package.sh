#!/bin/bash
# Builds the downloadable zip: universal, ad-hoc signed, no certificate.
set -euo pipefail
cd "$(dirname "$0")/.."
SIGN_IDENTITY=- UNIVERSAL=1 INSTALL=0 ./build.sh
rm -rf dist && mkdir dist
ditto -c -k --keepParent Broomwise.app dist/Broomwise.zip
(cd dist && shasum -a 256 Broomwise.zip > Broomwise.zip.sha256)

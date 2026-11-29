#!/bin/zsh
# Wraps build/CleanWithDivz.app in a compressed disk image: build/CleanWithDivz.dmg
set -euo pipefail
cd "${0:A:h}/.."
[[ -d build/CleanWithDivz.app ]] || scripts/build.sh
STAGING=$(mktemp -d)
cp -R build/CleanWithDivz.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
rm -f build/CleanWithDivz.dmg
hdiutil create -volname CleanWithDivz -srcfolder "$STAGING" -ov -format UDZO build/CleanWithDivz.dmg >/dev/null
rm -rf "$STAGING"
echo "Created build/CleanWithDivz.dmg"

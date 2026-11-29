#!/bin/zsh
# Builds a universal (Apple Silicon + Intel) Release app into build/CleanWithDivz.app
# Optional: CODE_SIGN_IDENTITY="Developer ID Application: …" DEVELOPMENT_TEAM=ABCDE12345 scripts/build.sh
set -euo pipefail
cd "${0:A:h}/.."
command -v xcodegen >/dev/null && xcodegen generate --quiet
xcodebuild -project CleanWithDivz.xcodeproj -scheme CleanWithDivz -configuration Release \
  -derivedDataPath build/DerivedData \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  ${CODE_SIGN_IDENTITY:+CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY"} \
  ${DEVELOPMENT_TEAM:+DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM"} \
  build -quiet
APP=build/DerivedData/Build/Products/Release/CleanWithDivz.app
[[ -d $APP ]] || { echo "Build failed"; exit 1; }
rm -rf build/CleanWithDivz.app && cp -R "$APP" build/CleanWithDivz.app
echo "Built build/CleanWithDivz.app"
lipo -archs build/CleanWithDivz.app/Contents/MacOS/CleanWithDivz

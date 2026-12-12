#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")/.."

staging=dist/staging
app="$staging/DevCleaner.app"
image=DevCleaner-macos-x86_64.dmg
checksum="$image.sha256"

if [[ -L dist || -L "$staging" || -L "$app" || ! -d "$app" ]]; then
    printf '%s\n' 'Expected the app from scripts/build.sh inside dist/staging.' >&2
    exit 1
fi
if [[ -e "dist/$image" || -L "dist/$image" || -e "dist/$checksum" || -L "dist/$checksum" ]]; then
    printf '%s\n' 'Expected fresh DMG and checksum output paths.' >&2
    exit 1
fi

shopt -s dotglob nullglob
for item in "$staging"/*; do
    if [[ "$item" != "$app" ]]; then
        printf '%s\n' 'Expected only DevCleaner.app in dist/staging.' >&2
        exit 1
    fi
done

codesign --verify --strict --verbose=2 "$app"
ln -s /Applications "$staging/Applications"
hdiutil create -fs HFS+ -format UDZO -volname DevCleaner -srcfolder "$staging" "dist/$image"
hdiutil verify "dist/$image"

cd dist
shasum -a 256 "$image" > "$checksum"
shasum -a 256 -c "$checksum"

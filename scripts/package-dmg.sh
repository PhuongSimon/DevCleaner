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

mount_point="$(mktemp -d "$(pwd -P)/dist/verify.XXXXXX")"
hdiutil attach -readonly -nobrowse -mountpoint "$mount_point" "dist/$image"
trap 'hdiutil detach "$mount_point" && rmdir "$mount_point"' EXIT

mounted_app="$mount_point/DevCleaner.app"
[[ -d "$mounted_app" && ! -L "$mounted_app" ]]
[[ -L "$mount_point/Applications" && "$(readlink "$mount_point/Applications")" == /Applications ]]
codesign --verify --strict --verbose=2 "$mounted_app"
cmp "$app/Contents/Info.plist" "$mounted_app/Contents/Info.plist"
cmp "$app/Contents/MacOS/DevCleaner" "$mounted_app/Contents/MacOS/DevCleaner"

hdiutil detach "$mount_point"
trap - EXIT
rmdir "$mount_point"

cd dist
shasum -a 256 "$image" > "$checksum"
shasum -a 256 -c "$checksum"

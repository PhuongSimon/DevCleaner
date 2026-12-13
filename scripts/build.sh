#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")/.."

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != x86_64 ]]; then
    printf '%s\n' 'Run this script on the macos-15-intel runner.' >&2
    exit 1
fi

if [[ -L dist || -e dist/staging || -L dist/staging ]]; then
    printf '%s\n' 'Expected a fresh dist/staging inside the checkout.' >&2
    exit 1
fi

export MACOSX_DEPLOYMENT_TARGET=13.0
git rev-parse HEAD
sw_vers
swift --version
swift test
swift build --configuration release --product DevCleaner --arch x86_64
bin_dir="$(swift build --configuration release --arch x86_64 --show-bin-path)"
binary="$bin_dir/DevCleaner"
[[ -f "$binary" && -x "$binary" ]]
file "$binary"
[[ "$(xcrun lipo -archs "$binary")" == x86_64 ]]
xcrun vtool -show-build "$binary" | awk '
    $1 == "platform" && $2 == "MACOS" { macos = 1 }
    $1 == "minos" {
        print "Mach-O minos " $2
        count++
        if ($2 !~ /^13\.0(\.0)?$/) bad = 1
    }
    END { exit (!macos || count != 1 || bad) }
'

app=dist/staging/DevCleaner.app
mkdir -p dist
mkdir dist/staging
mkdir -p "$app/Contents/MacOS"
install -m 0755 "$binary" "$app/Contents/MacOS/DevCleaner"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>DevCleaner</string>
    <key>CFBundleExecutable</key>
    <string>DevCleaner</string>
    <key>CFBundleIdentifier</key>
    <string>com.phuongsimon.devcleaner</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
</dict>
</plist>
PLIST

plutil -lint "$app/Contents/Info.plist"
codesign --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"

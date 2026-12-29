#!/bin/zsh
# Builds "build/Carnyx Light.app" with an ad-hoc signature.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_VERSION=${APP_VERSION:-0.0.1}
APP_BUILD_NUMBER=${APP_BUILD_NUMBER:-1}
if ! [[ $APP_VERSION =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && $APP_BUILD_NUMBER =~ '^[0-9]+$' ]]; then
    echo "Expected a version in X.Y.Z format and a numeric build number." >&2
    exit 1
fi

swift build -c release "$@"
APP="build/Carnyx Light.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release "$@" --show-bin-path)/CarnyxLight" "$APP/Contents/MacOS/CarnyxLight"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Carnyx Light</string>
    <key>CFBundleDisplayName</key><string>Carnyx Light</string>
    <key>CFBundleIdentifier</key><string>local.carnyx-light</string>
    <key>CFBundleExecutable</key><string>CarnyxLight</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$APP_VERSION</string>
    <key>CFBundleVersion</key><string>$APP_BUILD_NUMBER</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSMicrophoneUsageDescription</key><string>In Voice mode, the lighting follows how loud your voice is. Sound is never recorded or sent anywhere.</string>
</dict>
</plist>
P
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

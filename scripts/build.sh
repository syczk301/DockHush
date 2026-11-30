#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/sparkle/bootstrap.py
VERSION="${VERSION:-$(cat VERSION)}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="build/DockHush.app"
mkdir -p build/module-cache build/PolishedHelper.iconset
xcrun swift -module-cache-path build/module-cache scripts/make-icon.swift
python3 scripts/pack-icon.py
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
    -module-cache-path build/module-cache Sources/AppUpdater.swift Sources/main.swift Sources/DockCompatibility.swift Sources/TempoRuntime.swift Sources/CloseButton.swift Sources/KugouRuntime.swift Sources/Localization.swift \
    -o "build/DockHush-$arch" -framework SwiftUI -F tools/sparkle/vendor -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -framework AppKit -framework ApplicationServices
done
for arch in arm64 x86_64; do
  xcrun clang++ -dynamiclib -arch "$arch" -mmacosx-version-min=13.0 -fobjc-arc -std=c++17 -framework AppKit \
    Resources/tempo-dock-plugin.mm -o "build/TempoDockPlugin-$arch.dylib"
done
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create build/DockHush-arm64 build/DockHush-x86_64 -output "$APP/Contents/MacOS/DockHush"
cp -R Resources/. "$APP/Contents/Resources/"
lipo -create build/TempoDockPlugin-arm64.dylib build/TempoDockPlugin-x86_64.dylib -output "$APP/Contents/Resources/TempoDockPlugin.dylib"
# This plugin runs inside TempoHub, which does not bundle our updater.
if [[ "$(otool -arch all -L "$APP/Contents/Resources/TempoDockPlugin.dylib")" == *Sparkle.framework* ]]; then
  echo "TempoHub adapter unexpectedly depends on Sparkle" >&2
  exit 1
fi
codesign --force --sign "$SIGN_IDENTITY" "$APP/Contents/Resources/TempoDockPlugin.dylib"
cp build/DockHush.icns "$APP/Contents/Resources/PolishedHelper.icns"
cp build/StatusMoon.png "$APP/Contents/Resources/StatusMoon.png"
python3 - "$VERSION" "$APP" <<'PY'
import plistlib,sys,pathlib
info=dict(CFBundleIdentifier='io.github.syczk301.DockHush',CFBundleName='DockHush',CFBundleDisplayName='隐坞 DockHush',CFBundleExecutable='DockHush',CFBundleIconFile='PolishedHelper',CFBundlePackageType='APPL',CFBundleShortVersionString=sys.argv[1],CFBundleVersion=sys.argv[1],LSMinimumSystemVersion='13.0',LSUIElement=True,NSHighResolutionCapable=True,CFBundleLocalizations=['en','zh-Hans'],CFBundleDevelopmentRegion='en',NSHumanReadableCopyright='Copyright © 2026 syczk301. MIT License.')
(pathlib.Path(sys.argv[2])/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
PY
python3 tools/sparkle/bootstrap.py "$APP"
if [ "$SIGN_IDENTITY" = '-' ]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
lipo -info "$APP/Contents/MacOS/DockHush"
printf 'Built: %s/%s\n' "$PWD" "$APP"

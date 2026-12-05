#!/bin/zsh
# Build SpeakerHelper.app (release, arm64, ad-hoc signed) into ./dist.
#   ./build-app.sh            build
#   ./build-app.sh --install  build, then replace /Applications/SpeakerHelper.app
set -e
cd "${0:A:h}"
APP="dist/SpeakerHelper.app"
VERSION="2.0.0"

swift build -c release --arch arm64 --product SpeakerHelper
BIN="$(swift build -c release --arch arm64 --show-bin-path)/SpeakerHelper"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SpeakerHelper"
cp Resources/config.toml "$APP/Contents/Resources/config.toml"
# Liquid Glass icon (Icon Composer .icon) -> Assets.car + AppIcon.icns fallback for older macOS
xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 14.0 \
  --output-partial-info-plist "$(mktemp -t iconplist)" >/dev/null
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>SpeakerHelper</string>
  <key>CFBundleDisplayName</key><string>SpeakerHelper</string>
  <key>CFBundleIdentifier</key><string>local.speakerhelper</string>
  <key>CFBundleExecutable</key><string>SpeakerHelper</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
</dict>
</plist>
PLIST
# Ad-hoc signature. Do not sign with the "Apple Development" certificate on this
# Mac: macOS reported that build as malware and moved it to the Trash (2026-12-03).
# Note: each rebuild is a new app to macOS, so Screen Recording may be asked again.
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"
echo "Built $APP ($(du -sh "$APP" | cut -f1))"

if [[ "$1" == "--install" ]]; then
  osascript -e 'tell application "SpeakerHelper" to quit' 2>/dev/null || true
  sleep 1
  rm -rf /Applications/SpeakerHelper.app
  ditto "$APP" /Applications/SpeakerHelper.app
  echo "Installed /Applications/SpeakerHelper.app"
fi

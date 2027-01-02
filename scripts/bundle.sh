#!/bin/zsh
# Builds Terminaly.app into ./build
#   VERSION file      → CFBundleShortVersionString
#   git commit count  → CFBundleVersion (monotonic; Sparkle compares this)
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
VERSION="$(cat VERSION)"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
FEED_URL="https://git.mrdrarek.es/api/v4/projects/drarek%2Fterminaly/releases/permalink/latest/downloads/appcast.xml"
SU_PUBLIC_KEY="W4VvjKE5SOTxfNFUIxGA+FJrAD24d4rZ0eWhgOm8X1Q="

# Dictation without leaving the Mac: a Rust helper without dependencies (asr/), always optimized.
CARGO="$(command -v cargo || echo "$HOME/.cargo/bin/cargo")"
if [[ -x "$CARGO" ]]; then
  CARGO_TARGET_DIR="$PWD/.build/asr" MACOSX_DEPLOYMENT_TARGET=14.0 "$CARGO" build --release --locked --manifest-path asr/Cargo.toml
elif [[ "$CONFIG" == release ]]; then
  echo "cargo not found: a release needs Rust for tly-asr (brew install rust)"; exit 1
else
  echo "cargo not found: building without tly-asr (no dictation with TinyASR)"
fi

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP="build/Terminaly.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Terminaly" "$APP/Contents/MacOS/Terminaly"
cp "$BIN_DIR/tly" "$APP/Contents/MacOS/tly"
mkdir -p "$APP/Contents/Resources/licenses"
if [[ -x "$CARGO" ]]; then
  cp .build/asr/release/tly-asr "$APP/Contents/MacOS/tly-asr"
  cp asr/vendor/tinyasr/LICENSE "$APP/Contents/Resources/licenses/TinyASR.txt"
fi
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
ditto Resources/web "$APP/Contents/Resources/web"   # browser UI served by `tly web`

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Terminaly</string>
  <key>CFBundleDisplayName</key><string>Terminaly</string>
  <key>CFBundleIdentifier</key><string>com.drarek.terminaly</string>
  <key>CFBundleExecutable</key><string>Terminaly</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>es</string></array>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>SUFeedURL</key><string>${FEED_URL}</string>
  <key>SUPublicEDKey</key><string>${SU_PUBLIC_KEY}</string>
  <key>SUEnableAutomaticChecks</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature (no Developer ID). Sparkle accepts identity changes when the EdDSA key matches.
codesign --force --deep --sign - "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$APP/Contents/MacOS/tly"
[[ ! -e "$APP/Contents/MacOS/tly-asr" ]] || codesign --force --sign - "$APP/Contents/MacOS/tly-asr"
codesign --force --sign - "$APP"
echo "Built $APP $VERSION ($BUILD)"

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
INSTALL_APP="${BRIGHTER_INSTALL_PATH:-/Applications/Brighter.app}"

# Preserve existing CFBundleIdentifier on in-place upgrades so macOS Accessibility TCC permissions stay intact;
# default to a clean bundle identifier on fresh installs.
EXISTING_BID="$(defaults read "$INSTALL_APP/Contents/Info.plist" CFBundleIdentifier 2>/dev/null || true)"
BUNDLE_ID="${BRIGHTER_BUNDLE_ID:-${EXISTING_BID:-app.brighter.mac}}"

cd "$PROJECT_DIR"

echo "==> Building Brighter (release, arm64)..."
swift build -c release --arch arm64

BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)/Brighter"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "ERROR: Built binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Stopping running Brighter cleanly (if any)..."
if pgrep -x Brighter >/dev/null 2>&1; then
  pkill -TERM -x Brighter 2>/dev/null || true
  sleep 0.4
fi

echo "==> Updating $INSTALL_APP in-place (preserving bundle inode & Accessibility TCC permissions)..."
mkdir -p "$INSTALL_APP/Contents/MacOS" "$INSTALL_APP/Contents/Resources"

# Atomic binary swap inside existing bundle directory
cp -f "$BIN_PATH" "$INSTALL_APP/Contents/MacOS/Brighter.new"
chmod +x "$INSTALL_APP/Contents/MacOS/Brighter.new"
mv -f "$INSTALL_APP/Contents/MacOS/Brighter.new" "$INSTALL_APP/Contents/MacOS/Brighter"

cp -f "$PROJECT_DIR/Assets/AppIcon.icns" "$INSTALL_APP/Contents/Resources/AppIcon.icns"
if [[ -f "$PROJECT_DIR/Assets/CompiledAssets/Assets.car" ]]; then
  cp -f "$PROJECT_DIR/Assets/CompiledAssets/Assets.car" "$INSTALL_APP/Contents/Resources/Assets.car"
fi
printf "APPL????" > "$INSTALL_APP/Contents/PkgInfo"

cat > "$INSTALL_APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>Brighter</string>
    <key>CFBundleExecutable</key>
    <string>Brighter</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Brighter</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.1</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

plutil -lint "$INSTALL_APP/Contents/Info.plist"

echo "==> Code signing Brighter.app..."
SIGN_ID="${BRIGHTER_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ {print $2; exit}' || true)"
fi

if [[ -n "$SIGN_ID" ]]; then
  echo "Using Apple Development identity (preserves TCC across rebuilds)."
  codesign --force --deep --options runtime --sign "$SIGN_ID" "$INSTALL_APP"
else
  echo "No Apple Development identity found; using ad-hoc signature."
  codesign --force --deep --sign - "$INSTALL_APP"
fi

echo "==> Verifying signature..."
codesign --verify --deep --strict "$INSTALL_APP"

# Refresh Finder / Spotlight / LaunchServices icon cache in-place
touch "$INSTALL_APP"
touch "$INSTALL_APP/Contents/Info.plist"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_APP" >/dev/null 2>&1 || true

# Link global `brighter` CLI into a writable PATH bin directory
if [[ -d "/opt/homebrew/bin" && -w "/opt/homebrew/bin" ]]; then
  ln -sf "$INSTALL_APP/Contents/MacOS/Brighter" "/opt/homebrew/bin/brighter"
  echo "==> CLI linked at /opt/homebrew/bin/brighter"
elif [[ -d "/usr/local/bin" && -w "/usr/local/bin" ]]; then
  ln -sf "$INSTALL_APP/Contents/MacOS/Brighter" "/usr/local/bin/brighter"
  echo "==> CLI linked at /usr/local/bin/brighter"
elif [[ -d "$HOME/.local/bin" && -w "$HOME/.local/bin" ]]; then
  ln -sf "$INSTALL_APP/Contents/MacOS/Brighter" "$HOME/.local/bin/brighter"
  echo "==> CLI linked at $HOME/.local/bin/brighter"
fi

echo "==> Launching Brighter..."
open "$INSTALL_APP"
echo "==> Done! Installed at $INSTALL_APP"

#!/bin/bash
# SpeedDL Chrome Extension Installer
# This script:
# 1. Builds the native messaging host
# 2. Installs it to /usr/local/bin
# 3. Registers the native messaging manifest with Chrome

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
NATIVE_HOST_NAME="com.speeddl.native"
NATIVE_HOST_BIN="$HOME/.local/bin/speeddl-native-host"

echo "=== SpeedDL Chrome Extension Installer ==="
echo ""

# Step 1: Build the native messaging host
echo "[1/3] Building native messaging host..."
cd "$SCRIPT_DIR"
swift build -c release --product SpeedDLNativeHost 2>&1
BUILT_BIN="$SCRIPT_DIR/.build/release/SpeedDLNativeHost"

if [ ! -f "$BUILT_BIN" ]; then
    echo "ERROR: Build failed. Binary not found at $BUILT_BIN"
    exit 1
fi

# Step 2: Install binary
echo "[2/3] Installing native host to $NATIVE_HOST_BIN..."
mkdir -p "$(dirname "$NATIVE_HOST_BIN")"
cp "$BUILT_BIN" "$NATIVE_HOST_BIN"
chmod 755 "$NATIVE_HOST_BIN"

# Step 3: Register native messaging manifest
echo "[3/3] Registering native messaging manifest..."

# Chrome native messaging host manifest directory
CHROME_MANIFEST_DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
CHROMIUM_MANIFEST_DIR="$HOME/Library/Application Support/Chromium/NativeMessagingHosts"
BRAVE_MANIFEST_DIR="$HOME/Library/Application Support/BraveSoftware/Brave-Browser/NativeMessagingHosts"
EDGE_MANIFEST_DIR="$HOME/Library/Application Support/Microsoft Edge/NativeMessagingHosts"

MANIFEST_CONTENT=$(cat <<EOF
{
    "name": "${NATIVE_HOST_NAME}",
    "description": "SpeedDL Native Messaging Host - bridges Chrome extension to SpeedDL download manager",
    "path": "${NATIVE_HOST_BIN}",
    "type": "stdio",
    "allowed_origins": [
        "chrome-extension://EXTENSION_ID_HERE/"
    ]
}
EOF
)

install_manifest() {
    local dir="$1"
    local browser="$2"
    if [ -d "$(dirname "$dir")" ]; then
        mkdir -p "$dir"
        echo "$MANIFEST_CONTENT" > "$dir/${NATIVE_HOST_NAME}.json"
        echo "  ✓ Installed for $browser"
    fi
}

install_manifest "$CHROME_MANIFEST_DIR" "Google Chrome"
install_manifest "$CHROMIUM_MANIFEST_DIR" "Chromium"
install_manifest "$BRAVE_MANIFEST_DIR" "Brave"
install_manifest "$EDGE_MANIFEST_DIR" "Microsoft Edge"

echo ""
echo "=== Installation Complete ==="
echo ""
echo "Next steps:"
echo "  1. Open Chrome and go to chrome://extensions"
echo "  2. Enable 'Developer mode' (toggle in top right)"
echo "  3. Click 'Load unpacked'"
echo "  4. Select: $SCRIPT_DIR/Sources/SpeedDL/Extensions/ChromeExtension"
echo "  5. Copy the Extension ID shown on the card"
echo "  6. Replace EXTENSION_ID_HERE in the manifest files:"
for dir in "$CHROME_MANIFEST_DIR" "$CHROMIUM_MANIFEST_DIR" "$BRAVE_MANIFEST_DIR" "$EDGE_MANIFEST_DIR"; do
    manifest="$dir/${NATIVE_HOST_NAME}.json"
    if [ -f "$manifest" ]; then
        echo "     $manifest"
    fi
done
echo ""
echo "  Run this to update (replace YOUR_ID with the actual extension ID):"
echo "  sed -i '' 's/EXTENSION_ID_HERE/YOUR_ID/g' ~/Library/Application\\ Support/Google/Chrome/NativeMessagingHosts/${NATIVE_HOST_NAME}.json"
echo ""

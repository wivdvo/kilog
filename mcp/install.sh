#!/bin/bash
# Builds the kilog MCP server and puts it in ~/Applications.
# Xcode has to be signed in to the developer account; it creates the signing profile.
set -euo pipefail
cd "$(dirname "$0")"

build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
xcodebuild -project kilogMCP.xcodeproj -scheme kilogMCP -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$build" -allowProvisioningUpdates -quiet build

app="$HOME/Applications/kilogMCP.app"
mkdir -p "$HOME/Applications"
rm -rf "$app"
ditto "$build/Build/Products/Release/kilogMCP.app" "$app"
echo "Installed: $app/Contents/MacOS/kilogMCP"

#!/bin/bash
# Builds mac/build/GHubKeyboard.app with the Swift compiler from Xcode or the Command Line Tools.
# Run with "release" to build a universal (Apple Silicon + Intel) app and create
# dist/GHubKeyboard-mac-v<version>.zip for GitHub Releases.
set -euo pipefail
cd "$(dirname "$0")"

VERSION=1.2.0
APP=build/GHubKeyboard.app

if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Swift compiler not found. Install it with: xcode-select --install"
    exit 1
fi

if [ "${1:-}" = "release" ]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BINARIES=()
for ARCH in "${ARCHS[@]}"; do
    OUT="build/GHubKeyboard-$ARCH"
    xcrun swiftc -O -target "$ARCH-apple-macos13.0" -lsqlite3 -o "$OUT" Sources/*.swift
    BINARIES+=("$OUT")
done
lipo -create -output "$APP/Contents/MacOS/GHubKeyboard" "${BINARIES[@]}"
rm -f "${BINARIES[@]}"

cp Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"

# Signing. Without an Apple Developer ID the app is ad-hoc signed, and macOS treats every rebuild as a new app,
# so the Accessibility permission has to be granted again after each build. To avoid that while developing,
# put a self-signed code signing certificate named "GHubKeyboard Local Signing" in your keychain
# (or set SIGN_IDENTITY to any code signing identity); the app is then signed with it and the permission survives rebuilds.
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ] && security find-certificate -c "GHubKeyboard Local Signing" >/dev/null 2>&1; then
    IDENTITY="GHubKeyboard Local Signing"
fi
if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" "$APP"
    echo "Signed with: $IDENTITY"
else
    codesign --force --sign - "$APP"
fi
echo "Built $APP"

[ "${1:-}" = "release" ] || exit 0

mkdir -p dist
STAGE="build/GHubKeyboard-mac-v$VERSION"
ZIP="dist/GHubKeyboard-mac-v$VERSION.zip"
rm -rf "$STAGE" "$ZIP"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
cp ../README.md ../LICENSE "$STAGE/"
xattr -cr "$STAGE"
ditto -c -k --norsrc --noextattr --keepParent "$STAGE" "$ZIP"
rm -rf "$STAGE"
echo "Created mac/$ZIP"

#!/bin/bash
# Builds Sanad.app, puts it in ~/Applications and opens it. It needs only Apple's Command Line Tools.
# "build.sh zip" makes Sanad.zip for Apple and Intel Macs instead.
set -e
cd "$(dirname "$0")"
if ! xcode-select -p >/dev/null 2>&1; then
    xcode-select --install 2>/dev/null || true
    echo "Install Apple's Command Line Tools in the window that opened, then run this again."
    exit 1
fi
# The macOS 27 kit needs Xcode for SwiftUI. Without Xcode, the older kit beside it builds the same app.
kits="$(xcode-select -p)/SDKs"
if [ -z "$SDKROOT" ] && [ -d "$kits" ] && [ "$(xcrun --show-sdk-version 2>/dev/null | cut -d. -f1)" -ge 27 ] 2>/dev/null; then
    old="$(ls -d "$kits"/MacOSX15*.sdk "$kits"/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1)"
    [ -z "$old" ] || export SDKROOT="$old"
fi

chips="$(uname -m)"
[ "$1" != zip ] || chips="arm64 x86_64"
work="$(mktemp -d)"
app="$work/Sanad.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/chips"
for chip in $chips; do
    xcrun swiftc -O -wmo -swift-version 5 -parse-as-library -target "$chip-apple-macos14.0" Sources/*/*.swift -o "$work/chips/$chip"
done
lipo -create "$work"/chips/* -output "$app/Contents/MacOS/Sanad"
strip -x "$app/Contents/MacOS/Sanad"
cp -X Info.plist "$app/Contents/"
cp -X AppIcon.icns "$app/Contents/Resources/"
cp -RX Fonts "$app/Contents/Resources/"
codesign --force --sign - "$app"

if [ "$1" = zip ]; then
    ditto -c -k --keepParent "$app" Sanad.zip
    echo "Done: Sanad.zip"
    exit
fi
home="$HOME/Applications/Sanad.app"
mkdir -p "$HOME/Applications"
pkill -f "$home/Contents/MacOS/Sanad" || true
rm -rf "$home"
mv "$app" "$home"
open "$home"
echo "Done: $home"

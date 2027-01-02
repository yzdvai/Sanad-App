#!/bin/bash
# Mac: builds Sanad.app, puts it in ~/Applications and opens it. It needs only Apple's Command Line Tools.
# "build.sh zip" makes Sanad.zip instead. Linux: makes sanad-linux.tar.gz, and needs Swift and CMake.
# The first time it also builds the AI engine, which takes some minutes.
set -e
cd "$(dirname "$0")"
if [ "$(uname -s)" = Linux ]; then
    [ -x engine/sanad-engine ] || bash engine/build.sh
    # The command "sanad" and its engine, which also run where Swift is not installed.
    swift build -c release --static-swift-stdlib -Xlinker -lcurl
    work="$(mktemp -d)"
    cp "$(swift build -c release --show-bin-path)/sanad" engine/sanad-engine engine/LICENSE-llama.cpp.txt "$work/"
    strip "$work/sanad"
    tar -czf sanad-linux.tar.gz -C "$work" sanad sanad-engine LICENSE-llama.cpp.txt
    echo "Done: sanad-linux.tar.gz"
    exit
fi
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

[ -x engine/sanad-engine ] || bash engine/build.sh
work="$(mktemp -d)"
app="$work/Sanad.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -O -wmo -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 Sources/*/*.swift -o "$app/Contents/MacOS/Sanad"
strip -x "$app/Contents/MacOS/Sanad"
cp -X engine/sanad-engine "$app/Contents/MacOS/"
cp -X engine/LICENSE-llama.cpp.txt "$app/Contents/Resources/"
cp -X Info.plist "$app/Contents/"
cp -X AppIcon.icns "$app/Contents/Resources/"
cp -RX Fonts "$app/Contents/Resources/"
codesign --force --sign - "$app/Contents/MacOS/sanad-engine"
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

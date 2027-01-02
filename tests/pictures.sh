#!/bin/bash
# Only for the test on GitHub: a copy of the app that takes a picture of every screen. Use: pictures.sh <folder>
set -e
cd "$(dirname "$0")/.."
out="$1" work="$(mktemp -d)"
cp -R Sources "$work/"
# The copy can set what only the store may change in the real app.
sed -i '' -e 's/private(set) //' -e 's/^    @ObservationIgnored private /    @ObservationIgnored /' -e 's/^    private var /    var /' "$work/Sources/App/Store.swift"
sed -i '' 's/        .onAppear { store.look() }/        .task { await Pictures.start(store) }/' "$work/Sources/App/App.swift"
# GitHub's Mac has 7 GB. The pictures show what a Mac with 8 GB shows.
sed -i '' 's/static let memory = .*/static let memory = 8/' "$work/Sources/Agents/Model.swift"
app="$work/Pictures.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$out"
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 "$work"/Sources/*/*.swift tests/Pictures.swift -o "$app/MacOS/Sanad"
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string app.sanad.pictures "$app/Info.plist"
cp -R Fonts "$app/Resources/"
cp engine/sanad-engine "$app/MacOS/"
codesign --force --deep --sign - "$work/Pictures.app"
# Two recordings for the mic, spoken by the Mac itself.
say -v '?' | grep -E "ar_|en_US" | head -5 || true
say --data-format=LEI16@16000 -o "$work/en.wav" "When did the Riyadh Metro open to the public?" || true
say -v Majed --data-format=LEI16@16000 -o "$work/ar.wav" "متى افتتح مترو الرياض للجمهور؟" || true
SANAD_HEAR="$(ls "$work"/*.wav 2>/dev/null | tr '\n' ' ')" SANAD_PICTURES="$out" "$app/MacOS/Sanad" >"$out/log.txt" 2>&1 &
p=$!
for i in $(seq 400); do kill -0 $p 2>/dev/null || break; sleep 1; done
kill $p 2>/dev/null || true
cat "$out/log.txt"
grep -q "PICTURES DONE" "$out/log.txt"

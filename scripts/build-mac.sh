#!/bin/bash
# Builds "dist/Lyric Captions.app" for Apple silicon and Intel, signed for this Mac only.
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Lyric Captions.app"; bin="$app/Contents/MacOS/LyricCaptions"
slices=(); jobs=()
for arch in ${ARCHS:-arm64 x86_64}; do
    swift build -c release --product LyricCaptions --triple "$arch-apple-macosx14.0" --scratch-path ".build/release-$arch" & jobs+=($!)
done
for j in "${jobs[@]}"; do wait "$j"; done
for arch in ${ARCHS:-arm64 x86_64}; do
    slices+=("$(swift build -c release --product LyricCaptions --triple "$arch-apple-macosx14.0" --scratch-path ".build/release-$arch" --show-bin-path)/LyricCaptions")
done
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${slices[@]}" -output "$bin"
strip -x "$bin"
cp Resources/LyricCaptions-Info.plist "$app/Contents/Info.plist"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
swift scripts/make-icon.swift "$app/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(tr -d '[:space:]' < VERSION)" -c "Set :CFBundleVersion 1" "$app/Contents/Info.plist"
codesign --force --options runtime --timestamp=none --entitlements Resources/LyricCaptions.entitlements --sign - "$app"
codesign --verify --strict --deep "$app"
if strings -a "$bin" | grep -E 'CAPTIONS_TEST|api\.spotify\.com|sp_dc|MediaRemote'; then echo "FAIL: test code or a forbidden address is inside" >&2; exit 1; fi
echo "Built $app"

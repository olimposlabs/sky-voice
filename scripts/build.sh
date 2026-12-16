#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"

plutil -lint Resources/Info.plist
app="$PWD/$(plutil -extract CFBundleName raw Resources/Info.plist).app"
executable=$(plutil -extract CFBundleExecutable raw Resources/Info.plist)
icon=$(plutil -extract CFBundleIconFile raw Resources/Info.plist)
./scripts/icon.sh
compile -O Sources/*.swift -o ".build/$executable"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp ".build/$executable" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp ".build/$icon" "$app/Contents/Resources/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
printf 'Aplicativo criado em %s\n' "$app"

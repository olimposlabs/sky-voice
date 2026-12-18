#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"

usage() {
    printf 'Uso: %s [--separate | --output-dir DIR]\n' "$0" >&2
    exit 2
}

case "$#" in
    0) output="$PWD" ;;
    1) [[ "$1" == --separate ]] || usage
       output="$PWD/build" ;;
    2) [[ "$1" == --output-dir && -n "$2" ]] || usage
       output="$2" ;;
    *) usage ;;
esac
plutil -lint Resources/Info.plist
app="$output/$(plutil -extract CFBundleName raw Resources/Info.plist).app"
executable=$(plutil -extract CFBundleExecutable raw Resources/Info.plist)
icon=$(plutil -extract CFBundleIconFile raw Resources/Info.plist)
./scripts/icon.sh
compile -O Sources/*.swift -o ".build/$executable"
compile -O "${speech_sources[@]}" "${alert_sources[@]}" Sources/LiveTransport.swift CLI/*.swift -o .build/sky-voice

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp ".build/$executable" "$app/Contents/MacOS/"
cp .build/sky-voice "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp ".build/$icon" "$app/Contents/Resources/"
codesign --force --sign - --timestamp=none "$app/Contents/MacOS/sky-voice"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
printf 'Aplicativo criado em %s\n' "$app"

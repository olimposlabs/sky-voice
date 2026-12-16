#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"

icon=$(plutil -extract CFBundleIconFile raw Resources/Info.plist)
icons="$PWD/.build/${icon%.icns}.iconset"
mkdir -p "$icons"
compile scripts/Icon.swift -o .build/DrawIcon
.build/DrawIcon "$icons"
iconutil -c icns "$icons" -o ".build/$icon"

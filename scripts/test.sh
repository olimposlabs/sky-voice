#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"
compile "${speech_sources[@]}" Sources/ReaderView.swift CLI/SkyVoiceCLI.swift Tests/*.swift -o .build/ReaderTests
.build/ReaderTests "$@"

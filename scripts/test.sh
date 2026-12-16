#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/environment.sh"
compile Sources/{Reader,ReaderView,SpeechHTTP,OpenAISpeech,ElevenLabsSpeech,SpeechChunks,ReadingCheck,PCM,AudioPlayer,LocalSpeech,AudioArchive,MP3Decoder}.swift Tests/*.swift -o .build/ReaderTests
.build/ReaderTests "$@"

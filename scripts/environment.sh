# Arquivo compartilhado pelos scripts. Todo artefato de compilação fica no projeto.
cd "$(dirname "$0")/.."
export TMPDIR="$PWD/.build/tmp"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
export SWIFT_MODULECACHE_PATH="$CLANG_MODULE_CACHE_PATH"
mkdir -p "$TMPDIR" "$CLANG_MODULE_CACHE_PATH"
speech_sources=(Sources/{Reader,SpeechHTTP,OpenAISpeech,ElevenLabsSpeech,SpeechChunks,ReadingCheck,PCM,AudioPlayer,LocalSpeech,AudioArchive,MP3Decoder}.swift)
alert_sources=(Sources/{AgentAlert,AgentAlertChannel}.swift)
compile() {
    swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
        -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library "$@"
}

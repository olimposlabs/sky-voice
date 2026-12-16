import Foundation

@main
enum TestMain {
    @MainActor static func main() async {
        do {
            try runSpeechChunksTests()
            print("Divisão de textos em português OK")
            try runReadingCheckTests()
            try runPCMTests()
            print("Comparação da transcrição e áudio WAV em memória OK")
            try await runOpenAISpeechTests()
            print("Cliente OpenAI Realtime com WebSocket simulado OK")
            try await runElevenLabsSpeechTests()
            print("Cliente ElevenLabs com transporte simulado OK")
            try await runReaderTests()
            print("Controles, interrupções e sequência de trechos OK")
            try await runElevenLabsFormTests()
            if !CommandLine.arguments.contains("--mocks") {
                try await runLocalSpeechTests()
            }
            print("Testes concluídos.")
        } catch {
            print("Teste falhou. \(error.localizedDescription)")
            exit(1)
        }
    }
}

import Foundation

@main
enum TestMain {
    @MainActor static func main() async {
        do {
            try runSpeechChunksTests()
            print("Divisão de textos em português OK")
            try runReadingCheckTests()
            try runPCMTests()
            try runLocalBufferTests()
            print("Comparação da transcrição e áudio WAV em memória OK")
            try runMP3DecoderTests()
            try await runAudioArchiveTests()
            try await runArchiveSecurityTests()
            print("MP3, WAV, privacidade, colisões, erros e cancelamento de gravação OK")
            try await runOpenAISpeechTests()
            print("Cliente OpenAI Realtime com WebSocket simulado OK")
            try await runElevenLabsSpeechTests()
            print("Cliente ElevenLabs com transporte simulado OK")
            try await runSpeechHTTPBodyTests()
            print("Limites de corpo HTTP em transporte simulado OK")
            try await runReaderTests()
            print("Controles, interrupções e sequência de trechos OK")
            try await runElevenLabsFormTests()
            try await runCLITests()
            print("CLI, saídas JSON, avisos, três modos e falhas simuladas OK")
            try await runAgentAlertTests()
            print("Avisos de agentes, canal privado, adesão, fila e salvamento sob demanda OK")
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

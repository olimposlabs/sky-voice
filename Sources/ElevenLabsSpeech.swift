import Foundation

final class ElevenLabsSpeech: Sendable {
    enum Model: String, CaseIterable, Sendable {
        case multilingual = "eleven_multilingual_v2"
        case flash = "eleven_flash_v2_5"

        var title: String {
            switch self {
            case .multilingual: return "Multilingual v2 · Qualidade"
            case .flash: return "Flash v2.5 · Rapidez"
            }
        }
    }

    struct Voice: Sendable {
        let id: String
        let title: String
    }

    // Catálogo incluído no app. Abrir o menu não consulta a conta.
    static let voices = [
        Voice(id: "EXAVITQu4vr4xnSDxMaL", title: "Sarah · Suave"),
        Voice(id: "JBFqnCBsd6RMkjVDRZzb", title: "George · Narração"),
        Voice(id: "XB0fDUnXU5powFXDhCwa", title: "Charlotte · Conversa"),
        Voice(id: "onwK4e9ZLuTAKqWW03F9", title: "Daniel · Firme")
    ]
    static let speedRange = 0.7...1.2

    static func validVoiceID(_ id: String, key: String = "") -> Bool {
        voiceIDProblem(id, key: key) == nil
    }

    // Validação compartilhada com o formulário. O ID entra no caminho da URL.
    static func voiceIDProblem(_ rawID: String, key: String) -> Failure? {
        let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = id.prefix(3).lowercased()
        if prefix == "sk_" || prefix == "sk-" || (!token.isEmpty && id == token) {
            return .unsafeVoiceID
        }
        guard (1...64).contains(id.utf8.count), id.utf8.allSatisfy({ byte in
            switch byte {
            case 48...57, 65...90, 97...122, 45, 95: return true
            default: return false
            }
        }) else { return .voice }
        return nil
    }

    private let transport: SpeechHTTP.Transport

    init(transport: @escaping SpeechHTTP.Transport) {
        self.transport = transport
    }

    private struct SpeechRequest: Encodable {
        struct Settings: Encodable {
            let speed: Double
            let stability = 0.5
            let similarity_boost = 0.75
        }
        let text: String
        let model_id: String
        let language_code: String?
        let voice_settings: Settings
    }

    func synthesize(text: String, voiceID: String, model: Model, speed: Double, key: String) async throws -> Data {
        try Task.checkCancellation()
        guard let token = SpeechCredentials.token(key) else { throw Failure.invalidKey }
        if let issue = Self.voiceIDProblem(voiceID, key: token) { throw issue }
        let voiceID = voiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= SpeechChunks.byteLimit, Self.speedRange.contains(speed)
        else { throw Failure.invalidInput }
        if let problem = SpeechText.problem(in: text, key: token) { throw problem }

        let url = URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voiceID)?output_format=mp3_44100_128")!
        var request = SpeechHTTP.post(url)
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        request.setValue(token, forHTTPHeaderField: "xi-api-key")
        // Multilingual v2 detecta o idioma pelo texto. Só o Flash recebe o código.
        request.httpBody = try JSONEncoder().encode(SpeechRequest(
            text: text, model_id: model.rawValue, language_code: model == .flash ? "pt" : nil,
            voice_settings: .init(speed: speed)
        ))
        let data = try await SpeechHTTP.mp3(request, transport: transport, connection: Failure.connection,
                                            invalidAudio: .invalidAudio, httpError: Self.httpError)
        do { try MP3Decoder.validate(data) }
        catch is MP3Decoder.Failure { throw Failure.invalidAudio }
        return data
    }

    // A API também pode indicar falta de créditos com HTTP 401. Lemos só o código.
    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let status: String }
        let detail: Detail
    }

    private static func httpError(_ status: Int, _ body: Data) -> Failure {
        if (400...499).contains(status) {
            let code = try? JSONDecoder().decode(ErrorBody.self, from: body).detail.status
            switch code {
            case "quota_exceeded", "insufficient_credits": return .credits
            case "voice_not_found": return .voice
            case "missing_permissions", "model_not_found": return .access
            case "rate_limit_exceeded", "too_many_concurrent_requests": return .limit
            default: break
            }
        }
        switch status {
        case 400, 413, 422: return .invalidInput
        case 401: return .invalidKey
        case 402: return .credits
        case 403: return .access
        case 404: return .voice
        case 429: return .limit
        default: return .unavailable
        }
    }

    enum Failure: SpeechFailure {
        case invalidKey, invalidInput, access, voice, unsafeVoiceID, credits, limit, unavailable, invalidAudio, connection

        var errorDescription: String? {
            switch self {
            case .invalidKey: return "Verifique a chave da API da ElevenLabs."
            case .invalidInput: return "Confira o texto, o modelo e a velocidade da ElevenLabs."
            case .access: return "Confira as permissões da chave e o acesso ao modelo na ElevenLabs."
            case .voice: return "Voz indisponível na ElevenLabs. Confira o ID ou selecione outra voz."
            case .unsafeVoiceID: return "O ID parece uma chave de API. Cole apenas o ID da voz."
            case .credits: return "Créditos insuficientes. Confira o saldo da ElevenLabs."
            case .limit: return "Limite de pedidos da ElevenLabs atingido. Tente mais tarde."
            case .unavailable: return "ElevenLabs indisponível. Tente mais tarde ou use uma voz local."
            case .invalidAudio: return "A ElevenLabs não retornou áudio MP3 válido."
            case .connection: return "Falha de conexão com a ElevenLabs. Confira a internet ou use uma voz local."
            }
        }
    }
}

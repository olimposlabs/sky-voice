import Foundation

// Os testes usam apenas transportes em memória. O marcador não é uma chave de API.
private enum ElevenMock {
    static let marker = "MARCADOR_INVALIDO"
    static let text = "Olá! Esta é uma demonstração de leitura em português."
    static let bytes = syntheticMP3()
    static let voice = "EXAVITQu4vr4xnSDxMaL"

    static func response(
        _ request: URLRequest, status: Int = 200,
        type: String = "audio/mpeg", body: Data = bytes
    ) -> (Data, URLResponse) {
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": type]
        )!
        return (body, response)
    }

    static func read(
        _ client: ElevenLabsSpeech, input: String = text, key: String = marker,
        voiceID: String = voice, model: ElevenLabsSpeech.Model = .multilingual,
        speed: Double = 1.0
    ) async throws -> Data {
        try await client.synthesize(text: input, voiceID: voiceID, model: model, speed: speed, key: key)
    }

    static func expect(
        _ expected: ElevenLabsSpeech.Failure, privateValues: [String] = [],
        operation: () async throws -> Data
    ) async throws {
        do {
            _ = try await operation()
            preconditionFailure("O cliente aceitou uma operação inválida.")
        } catch let failure as ElevenLabsSpeech.Failure {
            precondition(expected == failure)
            for value in [marker, text] + privateValues {
                precondition(!failure.localizedDescription.localizedCaseInsensitiveContains(value))
            }
        }
    }
}

func runElevenLabsSpeechTests() async throws {
    typealias Mock = ElevenMock
    let cases: [(ElevenLabsSpeech.Model, String, String, Double)] = [
        (.multilingual, "eleven_multilingual_v2", Mock.voice, 0.7),
        (.flash, "eleven_flash_v2_5", "JBFqnCBsd6RMkjVDRZzb", 1.2)
    ]
    for (model, modelID, voiceID, speed) in cases {
        let client = ElevenLabsSpeech { request in
            let endpoint = "https://api.elevenlabs.io/v1/text-to-speech/\(voiceID)?output_format=mp3_44100_128"
            precondition(request.url?.absoluteString == endpoint)
            precondition(request.httpMethod == "POST")
            precondition(request.value(forHTTPHeaderField: "xi-api-key") == Mock.marker)
            precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
            precondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            precondition(request.value(forHTTPHeaderField: "Accept") == "audio/mpeg")
            precondition(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
            precondition(!request.httpShouldHandleCookies)
            precondition(request.cachePolicy == .reloadIgnoringLocalCacheData)
            let body = request.httpBody!
            precondition(!String(decoding: body, as: UTF8.self).contains(Mock.marker))
            let json = try JSONSerialization.jsonObject(with: body) as! [String: Any]
            precondition(json["text"] as? String == Mock.text)
            precondition(json["model_id"] as? String == modelID)
            let settings = json["voice_settings"] as! [String: Any]
            precondition(settings["speed"] as? Double == speed)
            if modelID == "eleven_flash_v2_5" {
                precondition(json["language_code"] as? String == "pt")
            } else {
                precondition(json["language_code"] == nil)
            }
            return Mock.response(request)
        }
        let result = try await Mock.read(client, voiceID: voiceID, model: model, speed: speed)
        precondition(result == Mock.bytes)
    }

    let atLimit = String(repeating: "á", count: 900)
    let validIDs = ["a", String(repeating: "Az_-", count: 16),
                    "sk1234567890AbCdEfGh", "Voz-Um_123", "A_sk-Z9", "B-sk_7"]
    for voiceID in validIDs {
        precondition(ElevenLabsSpeech.validVoiceID(voiceID))
        let valid = ElevenLabsSpeech { request in
            precondition(request.url?.lastPathComponent == voiceID)
            precondition(request.value(forHTTPHeaderField: "xi-api-key") == Mock.marker)
            return Mock.response(request)
        }
        let result = try await Mock.read(valid, input: atLimit, voiceID: voiceID)
        precondition(result == Mock.bytes)
    }
    let blocked = ElevenLabsSpeech { _ in preconditionFailure("A validação deveria impedir o envio.") }

    // O campo de voz compõe o caminho da URL. Um marcador suspeito deve ser
    // recusado mesmo quando não coincide com o conteúdo do campo de chave.
    let syntheticID = "sk_" + String(repeating: "0", count: 48)
    let dashID = syntheticID.replacingOccurrences(of: "_", with: "-")
    let unsafeIDs = [syntheticID, syntheticID.uppercased(), " \t" + syntheticID + " \n",
                     dashID, dashID.uppercased(), "  sK-" + String(dashID.dropFirst(3)) + "  "]
    for id in unsafeIDs {
        precondition(!ElevenLabsSpeech.validVoiceID(id))
        try await Mock.expect(.unsafeVoiceID, privateValues: [syntheticID, dashID]) {
            try await Mock.read(blocked, key: Mock.marker, voiceID: id)
        }
    }
    for id in [Mock.marker, syntheticID, dashID] {
        precondition(!ElevenLabsSpeech.validVoiceID(id, key: "  " + id + "\n"))
        try await Mock.expect(.unsafeVoiceID, privateValues: [id]) {
            try await Mock.read(blocked, key: id, voiceID: id)
        }
    }
    precondition(Set(ElevenLabsSpeech.voices.map(\.id)).count == ElevenLabsSpeech.voices.count)
    precondition(ElevenLabsSpeech.voices.allSatisfy { ElevenLabsSpeech.validVoiceID($0.id) })
    try await Mock.expect(.invalidKey) { try await Mock.read(blocked, key: " \t\n") }
    try await Mock.expect(.invalidKey) { try await Mock.read(blocked, key: "MARCADOR\r\nINVALIDO") }
    for input in ["", "\n \t", atLimit + "a"] {
        try await Mock.expect(.invalidInput) { try await Mock.read(blocked, input: input) }
    }
    for id in ["", "a b", "../x", "a/b", "a%2Fb", "x?q", "x#y", "á", String(repeating: "a", count: 65)] {
        try await Mock.expect(.voice) { try await Mock.read(blocked, voiceID: id) }
    }
    for speed in [0.69, 1.21, Double.nan] {
        try await Mock.expect(.invalidInput) { try await Mock.read(blocked, speed: speed) }
    }

    let failures: [(Int, ElevenLabsSpeech.Failure)] = [
        (307, .unavailable), (400, .invalidInput), (401, .invalidKey), (402, .credits),
        (403, .access), (404, .voice), (422, .invalidInput), (429, .limit),
        (500, .unavailable), (503, .unavailable), (200, .invalidAudio), (401, .credits)
    ]
    for (status, expected) in failures {
        let detail = ["status": status == 401 && expected == .credits ? "quota_exceeded" : "error",
                      "message": Mock.marker + Mock.text]
        let body = try JSONSerialization.data(withJSONObject: ["detail": detail])
        let rejected = ElevenLabsSpeech { request in
            Mock.response(request, status: status, type: "application/json", body: body)
        }
        try await Mock.expect(expected) { try await Mock.read(rejected) }
    }
    let empty = ElevenLabsSpeech { Mock.response($0, body: Data()) }
    try await Mock.expect(.invalidAudio) { try await Mock.read(empty) }
    let truncated = ElevenLabsSpeech { Mock.response($0, body: Mock.bytes.dropLast(1)) }
    try await Mock.expect(.invalidAudio) { try await Mock.read(truncated) }
    let oversized = ElevenLabsSpeech { Mock.response($0, body: Data(count: SpeechHTTP.maxAudioBytes + 1)) }
    try await Mock.expect(.invalidAudio) { try await Mock.read(oversized) }
    let changedEndpoint = ElevenLabsSpeech { _ in
        let response = HTTPURLResponse(url: URL(string: "https://example.invalid/")!, statusCode: 200,
                                       httpVersion: nil, headerFields: ["Content-Type": "audio/mpeg"])!
        return (Mock.bytes, response)
    }
    try await Mock.expect(.connection) { try await Mock.read(changedEndpoint) }
    do {
        _ = try await Mock.read(blocked, input: "Exemplo \(Mock.marker).")
        preconditionFailure("O texto incluiu a chave.")
    } catch SpeechText.Failure.containsKey {}
    let offline = ElevenLabsSpeech { _ in
        throw URLError(.notConnectedToInternet, userInfo: [NSLocalizedDescriptionKey: Mock.marker + Mock.text])
    }
    try await Mock.expect(.connection) { try await Mock.read(offline) }

    let late = ElevenLabsSpeech { request in
        withUnsafeCurrentTask { $0?.cancel() }
        return Mock.response(request)
    }
    let cancelled = ElevenLabsSpeech { _ in throw URLError(.cancelled) }
    for mock in [late, cancelled] {
        let operation = Task { try await Mock.read(mock) }
        do {
            _ = try await operation.value
            preconditionFailure("Cancelamento ignorado.")
        } catch is CancellationError {}
    }
}

private struct TestBody: AsyncSequence, AsyncIteratorProtocol {
    var remaining: Int

    func makeAsyncIterator() -> Self { self }

    mutating func next() async -> UInt8? {
        guard remaining > 0 else { return nil }
        remaining -= 1
        return UInt8(ascii: "a")
    }
}

func runSpeechHTTPBodyTests() async throws {
    func response(_ status: Int, type: String = "audio/mpeg") -> HTTPURLResponse {
        let url = URL(string: "https://example.invalid/")!
        return HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type])!
    }

    let accepted = try await SpeechHTTP.collectBody(TestBody(remaining: 4), response: response(200))
    precondition(accepted == Data("aaaa".utf8))
    let error = try await SpeechHTTP.collectBody(TestBody(remaining: SpeechHTTP.maxErrorBytes + 1),
                                                 response: response(429))
    precondition(error.isEmpty)
    let wrongType = try await SpeechHTTP.collectBody(TestBody(remaining: 10),
                                                     response: response(200, type: "text/plain"))
    precondition(wrongType.isEmpty)

    let cases: [(Int?, Int)] = [(SpeechHTTP.maxAudioBytes + 1, 0), (nil, SpeechHTTP.maxAudioBytes + 1)]
    for (length, count) in cases {
        let large = ElevenLabsSpeech { request in
            var headers = ["Content-Type": "audio/mpeg"]
            if let length { headers["Content-Length"] = String(length) }
            let reply = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!
            let body = try await SpeechHTTP.collectBody(TestBody(remaining: count), response: reply)
            return (body, reply)
        }
        try await ElevenMock.expect(.invalidAudio) { try await ElevenMock.read(large) }
    }
}

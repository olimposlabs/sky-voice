import Foundation

@MainActor
private final class MockLocal: LocalReading {
    var active = false
    var paused = false
    var progress: ((NSRange) -> Void)?
    var completion: ((Result<Data, Error>) -> Void)?

    func speak(text: String, voiceID: String, speed: Double,
               onProgress: @escaping (NSRange) -> Void,
               onFinish: @escaping (Result<Data, Error>) -> Void) {
        precondition(!active && voiceID == "local" && speed == 1.25)
        active = true
        progress = onProgress
        completion = onFinish
    }

    func pause() -> Bool { paused = true; return true }
    func resume() -> Bool { paused = false; return true }
    func stop() { active = false; paused = false }
}

@MainActor
private final class MockPlayer: AudioPlaying {
    var prepared = 0
    var wavSpeeds: [Double] = []
    var playing = false
    var completion: ((Bool) -> Void)?
    func prepare(_ data: Data, speed: Double, onFinish: @escaping (Bool) -> Void) throws {
        if data == syntheticMP3() {
            // A ElevenLabs já aplicou a velocidade no áudio recebido.
            precondition(speed == 1)
        } else {
            precondition(data.prefix(4) == Data("RIFF".utf8))
            precondition(data.dropFirst(8).prefix(4) == Data("WAVE".utf8))
            precondition(data.suffix(4) == MockReaderSocket.pcm)
            wavSpeeds.append(speed)
        }
        prepared += 1
        completion = onFinish
    }
    func play() -> Bool { playing = true; return true }
    func pause() { playing = false }
    func stop() { playing = false; completion = nil }
}

actor MockRequests {
    static let marker = "MARCADOR_INVALIDO"
    private(set) var inputs: [String] = []
    private var nextTranscript: String?

    func replaceNextTranscript(with transcript: String) {
        nextTranscript = transcript
    }

    func record(_ text: String) -> String {
        inputs.append(text)
        defer { nextTranscript = nil }
        return nextTranscript ?? text
    }

    nonisolated func open(_ request: URLRequest) -> any RealtimeSocket {
        precondition(request.url?.absoluteString == "wss://api.openai.com/v1/realtime?model=gpt-realtime-2.1-mini")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + Self.marker)
        precondition(request.value(forHTTPHeaderField: "xi-api-key") == nil)
        precondition(request.httpBody == nil)
        return MockReaderSocket(requests: self)
    }
}

// Um único trecho por conexão. Todos os eventos, inclusive o áudio, nascem em memória.
private actor MockReaderSocket: RealtimeSocket {
    static let pcm = Data([1, 2, 3, 4])
    private let requests: MockRequests
    private var step = 0
    private var transcript: String?

    init(requests: MockRequests) { self.requests = requests }

    func send(_ message: String) async throws {
        precondition(step == 1 && transcript == nil)
        precondition(!message.contains(MockRequests.marker))
        let event = try JSONSerialization.jsonObject(with: Data(message.utf8)) as! [String: Any]
        precondition(event["type"] as? String == "response.create")
        let response = event["response"] as! [String: Any]
        let audio = response["audio"] as? [String: Any]
        let output = audio?["output"] as? [String: Any]
        precondition(response["speed"] == nil && (output?["speed"] as? Double ?? 1) == 1)
        let input = response["input"] as! [[String: Any]]
        let content = input[0]["content"] as! [[String: Any]]
        precondition(input.count == 1 && content.count == 1)
        transcript = await requests.record(content[0]["text"] as! String)
    }

    func receive() async throws -> Data {
        defer { step += 1 }
        if step > 0 { precondition(transcript != nil) }
        var event: [String: Any] = [
            "response_id": "r", "item_id": "i", "content_index": 0, "output_index": 0
        ]
        switch step {
        case 0:
            event = ["type": "session.created", "session": ["id": "s"]]
        case 1:
            event = ["type": "response.created", "response": ["id": "r"]]
        case 2:
            event["type"] = "response.output_audio.delta"
            event["delta"] = Self.pcm.base64EncodedString()
        case 3:
            event["type"] = "response.output_audio.done"
        case 4:
            event["type"] = "response.output_audio_transcript.done"
            event["transcript"] = transcript
        case 5:
            event = ["type": "response.done", "response": ["id": "r", "status": "completed"]]
        default:
            preconditionFailure("Foi solicitado outro evento após o fim da resposta.")
        }
        return try JSONSerialization.data(withJSONObject: event)
    }

    nonisolated func close() {}
}

// Libera cada resposta manualmente, mesmo se a tarefa tiver sido cancelada.
@MainActor
private final class MockElevenRequests {
    let marker = "MARCADOR_INVALIDO_ELEVEN"
    let voiceID = "EXAVITQu4vr4xnSDxMaL"
    private(set) var inputs: [String] = []
    private(set) var models: [String] = []
    private(set) var speeds: [Double] = []
    private(set) var sawCancellation = false
    private var pending: CheckedContinuation<Int, Never>?
    var waiting: Bool { pending != nil }

    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        precondition(!waiting && request.url?.host == "api.elevenlabs.io")
        precondition(request.url?.pathComponents.contains(voiceID) == true)
        precondition(request.value(forHTTPHeaderField: "xi-api-key") == marker)
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = request.httpBody!
        precondition(!String(decoding: body, as: UTF8.self).contains(MockRequests.marker))
        let json = try JSONSerialization.jsonObject(with: body) as! [String: Any]
        precondition(json["input"] == nil && json["instructions"] == nil)
        let text = json["text"] as! String
        let settings = json["voice_settings"] as! [String: Any]
        inputs.append(text)
        models.append(json["model_id"] as! String)
        speeds.append(settings["speed"] as! Double)
        let status = await withCheckedContinuation { pending = $0 }
        if Task.isCancelled { sawCancellation = true }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
            headerFields: ["Content-Type": status == 200 ? "audio/mpeg" : "application/json"])!
        let payload = status == 200 ? syntheticMP3() : Data((marker + text).utf8)
        return (payload, response)
    }

    func reply(_ status: Int = 200) {
        let continuation = pending!
        pending = nil
        continuation.resume(returning: status)
    }
}

@MainActor
private func waitFor(_ predicate: () -> Bool) async throws {
    for _ in 0..<500 {
        if predicate() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw URLError(.timedOut)
}

@MainActor
func runReaderTests() async throws {
    let local = MockLocal()
    let audio = MockPlayer()
    let mock = MockRequests()
    let service = OpenAISpeech { request in mock.open(request) }
    let elevenMock = MockElevenRequests()
    let eleven = ElevenLabsSpeech { request in try await elevenMock.respond(request) }
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/ReaderTests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let reader = Reader(local: local, service: service, player: audio, elevenLabs: eleven,
                        archive: AudioArchive(directory: directory))
    func checkCount(_ expected: Int) throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        precondition(files.count == expected && files.allSatisfy { $0.hasSuffix(".wav") })
    }
    var highlight: NSRange?
    reader.onHighlight = { highlight = $0 }
    let demo = "Olá! Esta é uma demonstração."
    let marker = MockRequests.marker
    precondition(reader.state == .idle && !local.active && !audio.playing)
    reader.readLocal("  ", voiceID: "local", speed: 1.25)
    precondition(!local.active)
    reader.readLocal(String(repeating: "a", count: SpeechText.maxInputBytes + 1), voiceID: "local", speed: 1.25)
    precondition(reader.failed && !local.active)
    let recognizableKey = "sk-" + String(repeating: "0", count: 48)
    reader.readLocal("Exemplo " + recognizableKey, voiceID: "local", speed: 1.25)
    precondition(reader.failed && !local.active && !reader.message.contains(recognizableKey))
    reader.readLocal(demo, voiceID: "local", speed: 1.25)
    precondition(reader.state == .playing && local.active)
    local.progress?(NSRange(location: 0, length: 3))
    precondition(highlight?.length == 3)
    reader.togglePause()
    precondition(reader.state == .paused && local.paused)
    reader.togglePause()
    precondition(reader.state == .playing && !local.paused)
    reader.readOpenAI(demo, voice: "coral", speed: 1, key: marker)
    let stale = local.completion
    reader.stop()
    precondition(reader.state == .idle && !local.active && highlight == nil)
    reader.readLocal(demo, voiceID: "local", speed: 1.25)
    let demoWAV = try PCM.wav(Data([3, 0, 7, 0]), sampleRate: 22050)
    stale?(.success(demoWAV))
    precondition(reader.state == .playing)
    precondition(!FileManager.default.fileExists(atPath: directory.path))
    local.completion?(.success(demoWAV))
    try await waitFor { reader.state == .idle }
    let localURL = reader.savedFile!
    let localResult = try Data(contentsOf: localURL)
    precondition(localResult == demoWAV)
    try checkCount(1)
    precondition(reader.state == .idle && !reader.failed)

    reader.readOpenAI(demo, voice: "marin", speed: 1, key: " ")
    try await waitFor { reader.state == .idle }
    let empty = await mock.inputs.isEmpty
    precondition(empty && reader.failed)

    let first = String(repeating: "á", count: 360)
    reader.readOpenAI(first + "\n" + demo, voice: "marin", speed: 1.75, key: marker)
    precondition(reader.state == .loading && highlight?.length == 360)
    reader.togglePause()
    try await waitFor { audio.prepared == 1 }
    precondition(reader.state == .paused && !audio.playing)
    reader.togglePause()
    precondition(reader.state == .playing && audio.playing)
    reader.togglePause()
    precondition(reader.state == .paused && !audio.playing)
    reader.togglePause()
    let inputs = await mock.inputs
    precondition(inputs == [first])
    reader.togglePause()
    audio.completion?(true)
    precondition(reader.state == .paused && !audio.playing)
    let pausedInputs = await mock.inputs
    precondition(pausedInputs == [first])
    try checkCount(1)
    reader.togglePause()
    try await waitFor { audio.prepared == 2 }
    let both = await mock.inputs
    precondition(both == [first, demo] && highlight?.location == 361)
    precondition(audio.wavSpeeds == [1.75, 1.75])
    audio.completion?(true)
    try await waitFor { reader.state == .idle }
    try checkCount(2)
    let openResult = try Data(contentsOf: reader.savedFile!)
    let openExpected = try PCM.wav(MockReaderSocket.pcm + MockReaderSocket.pcm)
    precondition(openResult == openExpected)
    precondition(reader.state == .idle && !reader.failed && highlight == nil)

    reader.readOpenAI(demo, voice: "coral", speed: 1, key: marker)
    reader.stop()
    reader.readLocal(demo, voiceID: "local", speed: 1.25)
    try await Task.sleep(for: .milliseconds(20))
    precondition(reader.state == .playing && local.active && audio.prepared == 2)
    reader.stop()

    reader.readOpenAI(first + "\n" + demo, voice: "cedar", speed: 1, key: marker)
    try await waitFor { audio.playing }
    let old = audio.completion
    reader.stop()
    old?(true)
    precondition(reader.state == .idle && !audio.playing)
    reader.readOpenAI(demo, voice: "cedar", speed: 1, key: marker)
    try await waitFor { audio.playing }
    audio.completion?(false)
    precondition(reader.failed && reader.state == .idle)
    let final = await mock.inputs
    precondition(final == [first, demo, first, demo])
    precondition(elevenMock.inputs.isEmpty)
    try checkCount(2)

    let opening = String(repeating: "ó", count: 900)
    let closing = "Fim da segunda demonstração."
    let startCount = audio.prepared
    reader.readElevenLabs(opening + "\n" + closing, voiceID: elevenMock.voiceID,
                          model: .flash, speed: 1.1, key: elevenMock.marker)
    precondition(reader.state == .loading && highlight?.length == 900)
    try await waitFor { elevenMock.waiting }
    reader.readOpenAI(demo, voice: "coral", speed: 1, key: marker)
    reader.togglePause()
    elevenMock.reply()
    try await waitFor { audio.prepared == startCount + 1 }
    precondition(reader.state == .paused && !audio.playing)
    reader.togglePause()
    precondition(reader.state == .playing && audio.playing)
    reader.togglePause()
    precondition(reader.state == .paused && !audio.playing)
    audio.completion?(true)
    precondition(elevenMock.inputs == [opening] && reader.state == .paused)
    reader.togglePause()
    try await waitFor { elevenMock.waiting }
    precondition(elevenMock.inputs == [opening, closing] && highlight?.location == 901)
    precondition(elevenMock.models == ["eleven_flash_v2_5", "eleven_flash_v2_5"])
    precondition(elevenMock.speeds == [1.1, 1.1])
    elevenMock.reply()
    try await waitFor { audio.playing }
    precondition(audio.prepared == startCount + 2)
    try checkCount(2)
    audio.completion?(true)
    try await waitFor { reader.state == .idle }
    try checkCount(3)
    let elevenResult = try Data(contentsOf: reader.savedFile!)
    let decoded = try MP3Decoder.decode(syntheticMP3())
    let elevenExpected = try PCM.wav(decoded + decoded, sampleRate: 44_100)
    precondition(elevenResult == elevenExpected)
    precondition(reader.state == .idle && !reader.failed && highlight == nil)

    // Uma resposta da ElevenLabs já interrompida chega durante outra leitura.
    let lateText = "Este áudio não deve tocar."
    reader.readElevenLabs(lateText, voiceID: elevenMock.voiceID, model: .multilingual,
                          speed: 0.7, key: elevenMock.marker)
    try await waitFor { elevenMock.waiting }
    precondition(elevenMock.models.last == "eleven_multilingual_v2" && elevenMock.speeds.last == 0.7)
    reader.stop()
    precondition(reader.state == .idle && highlight == nil && !audio.playing)
    reader.readOpenAI(demo, voice: "coral", speed: 1, key: marker)
    try await waitFor { audio.playing }
    elevenMock.reply()
    try await waitFor { elevenMock.sawCancellation }
    precondition(reader.state == .playing && audio.playing && audio.prepared == startCount + 3)
    audio.completion?(true)
    try await waitFor { reader.state == .idle }
    try checkCount(4)

    // O corpo de erro simula um serviço que repetiu o marcador e o texto.
    let rejected = "Trecho recusado pelo transporte simulado."
    reader.readElevenLabs(rejected, voiceID: elevenMock.voiceID, model: .flash,
                          speed: 1.2, key: elevenMock.marker)
    try await waitFor { elevenMock.waiting }
    elevenMock.reply(401)
    try await waitFor { reader.state == .idle }
    precondition(reader.failed && !audio.playing && highlight == nil)
    precondition(reader.message.contains("ElevenLabs") && !reader.message.contains("OpenAI"))
    precondition(!reader.message.contains(rejected) && !reader.message.contains(marker))
    precondition(audio.prepared == startCount + 3)
    precondition(elevenMock.inputs == [opening, closing, lateText, rejected])
    let openAIInputs = await mock.inputs
    precondition(openAIInputs == final + [demo])
    precondition(audio.wavSpeeds == [1.75, 1.75, 1, 1, 1])

    // Uma transcrição divergente invalida o áudio antes de chegar ao reprodutor.
    await mock.replaceNextTranscript(with: "Esta frase não corresponde ao trecho solicitado.")
    reader.readOpenAI(demo + "\n" + first, voice: "marin", speed: 1, key: marker)
    try await waitFor { reader.state == .idle }
    let afterMismatch = await mock.inputs
    precondition(afterMismatch == openAIInputs + [demo])
    precondition(reader.message.contains("Trecho 1 de 2"))
    precondition(reader.failed && !audio.playing && highlight == nil)
    precondition(audio.prepared == startCount + 3 && elevenMock.inputs.count == 4)
    precondition(!reader.message.contains(demo) && !reader.message.contains(marker))
    try checkCount(4)

    // O primeiro trecho já terminou, mas o segundo diverge ou é interrompido.
    for interrupted in [false, true] {
        reader.readOpenAI(first + "\n" + demo, voice: "marin", speed: 1, key: marker)
        try await waitFor { audio.playing }
        if !interrupted { await mock.replaceNextTranscript(with: "Texto diferente.") }
        audio.playing = false
        audio.completion?(true)
        if interrupted {
            try await waitFor { audio.playing }
            let late = audio.completion
            reader.stop()
            late?(true)
        }
        try await waitFor { reader.state == .idle }
        precondition(reader.savedFile == nil && reader.failed != interrupted)
        try checkCount(4)
    }

    // Uma falha de disco é distinta de uma falha de síntese ou reprodução.
    let denied = Reader(local: local, service: service, player: audio, elevenLabs: eleven,
                        archive: AudioArchive(directory: localURL))
    denied.readLocal(demo, voiceID: "local", speed: 1.25)
    local.completion?(.success(demoWAV))
    try await waitFor { denied.state == .idle }
    precondition(denied.failed && denied.savedFile == nil && denied.message.contains("não salvo"))
    try checkCount(4)
}

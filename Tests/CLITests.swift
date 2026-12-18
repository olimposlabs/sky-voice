import Foundation

private actor CLIElevenLabs {
    static let marker = "MARCADOR_INVALIDO_ELEVEN"
    static let voice = "JBFqnCBsd6RMkjVDRZzb"
    static let invalidAudio = "Trecho sintético com erro de áudio."
    static let unauthorized = "Trecho sintético com erro de acesso."

    private(set) var texts: [String] = []

    func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = request.url!
        precondition(url.host == "api.elevenlabs.io" && url.lastPathComponent == Self.voice)
        precondition(request.value(forHTTPHeaderField: "xi-api-key") == Self.marker)
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let text = body["text"] as! String
        let settings = body["voice_settings"] as! [String: Any]
        precondition(body["language_code"] as? String == "pt")
        precondition(body["model_id"] as? String == "eleven_flash_v2_5" && settings["speed"] as? Double == 1.1)
        texts.append(text)
        let status = text == Self.unauthorized ? 401 : 200
        let reply = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                    headerFields: ["Content-Type": "audio/mpeg"])!
        if status == 401 { return (Data((text + Self.marker).utf8), reply) }
        let audio = syntheticMP3()
        return (text == Self.invalidAudio ? audio.dropLast(1) : audio, reply)
    }
}

private struct CLIInvocation {
    let status: Int32
    let stdout: String
    let stderr: String

    func output() throws -> URL {
        precondition(status == 0 && stdout.split(separator: "\n").count == 1)
        let json = try JSONDecoder().decode([String: String].self, from: Data(stdout.utf8))
        return URL(fileURLWithPath: json["path"]!)
    }

    func failed(_ code: Int32) -> Bool {
        status == code && stdout.isEmpty && !stderr.isEmpty
    }
}

@MainActor
func runCLITests() async throws {
    let files = FileManager.default
    let base = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
        .appendingPathComponent(".build/CLITests-\(UUID().uuidString)", isDirectory: true)
    let generated = base.appendingPathComponent("saída de teste", isDirectory: true)
    let alternative = base.appendingPathComponent("saída alternativa", isDirectory: true)
    try files.createDirectory(at: base, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: base) }

    let openAI = MockRequests()
    let eleven = CLIElevenLabs()
    let demo = "Frase sintética de teste em português."
    let localAudio = try PCM.wav(Data([1, 2, 3, 4]), sampleRate: 22_050)
    var spoken: [String] = []
    let command = SkyVoiceCLI(
        openAI: OpenAISpeech { openAI.open($0) },
        elevenLabs: ElevenLabsSpeech { try await eleven.respond($0) },
        localVoices: { [LocalVoice(id: "voz-local-teste", name: "Teste", language: "pt-BR", title: "Teste · Brasil")] },
        renderLocal: { text, voice, speed in
            precondition(text == demo && voice == "voz-local-teste" && speed == 1.25)
            return localAudio
        },
        playLocal: { text, voice, speed, onStart in
            precondition(voice == "voz-local-teste" && speed == 1.25)
            spoken.append(text)
            onStart()
        },
        destination: generated,
        keyReadTimeout: .milliseconds(50)
    )

    func inputPipe(_ data: Data) throws -> Pipe {
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: data)
        try pipe.fileHandleForWriting.close()
        return pipe
    }
    func invoke(_ flags: [String], text: Data = Data(), key: String? = nil) async throws -> CLIInvocation {
        let input = try inputPipe(text)
        let keyPipe = try key.map { try inputPipe(Data(($0 + "\n").utf8)) }
        let output = Pipe(), errors = Pipe()
        var arguments = flags
        if let keyPipe { arguments += ["--key-fd", String(keyPipe.fileHandleForReading.fileDescriptor)] }
        let status = await command.run(arguments, stdin: input.fileHandleForReading,
                                       stdout: output.fileHandleForWriting, stderr: errors.fileHandleForWriting)
        try output.fileHandleForWriting.close()
        try errors.fileHandleForWriting.close()
        let stdout = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let stderr = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if let keyPipe { try keyPipe.fileHandleForReading.close() }
        return CLIInvocation(status: status, stdout: stdout, stderr: stderr)
    }
    // Escreve os casos maiores em arquivo para que os pipes dos testes não precisem de produtores concorrentes.
    func makeInput(_ data: Data, name: String = "entrada.txt") throws -> String {
        let path = base.appendingPathComponent(name)
        try data.write(to: path)
        return path.path
    }

    let help = try await invoke(["--help"])
    precondition(help.status == 0 && help.stdout.contains("--allow-network") && help.stderr.isEmpty)
    for (provider, id) in [("local", "voz-local-teste"), ("openai", "marin"), ("elevenlabs", CLIElevenLabs.voice)] {
        let listing = try await invoke(["voices", "--provider", provider])
        let voices = try JSONDecoder().decode([[String: String]].self, from: Data(listing.stdout.utf8))
        precondition(listing.status == 0 && listing.stderr.isEmpty && voices.contains { $0["id"] == id })
    }

    let privateMarker = "DADO_PRIVADO_SINTETICO"
    let invalid = [
        ["render", "--" + privateMarker],
        ["render", "--provider", "outro"],
        ["render", "--provider", "local", "--provider", "openai"],
        ["render", "--speed", "nan"],
        ["render", "--provider", "openai", "--allow-network", "--key-fd", "2"],
        ["render", "--provider", "openai", "--allow-network", "--key-fd", "3", "--speed", "1.1"],
        ["render", "--provider", "elevenlabs", "--allow-network", "--key-fd", "3", "--model", privateMarker],
        ["render", "--input", base.appendingPathComponent(privateMarker).path],
        ["render", "--input", base.path],
        ["render", "--voice", privateMarker]
    ]
    for flags in invalid {
        let result = try await invoke(flags)
        precondition(result.failed(2) && !result.stderr.contains(privateMarker) && !result.stderr.contains(base.path))
    }
    for text in [Data([0xff, 0xfe]), Data(" \n".utf8)] {
        let result = try await invoke(["render"], text: text)
        precondition(result.failed(2))
    }
    let oversized = try makeInput(Data(repeating: 0x61, count: 1024 * 1024 + 1), name: "longa.txt")
    let sizeFailure = try await invoke(["render", "--input", oversized])
    precondition(sizeFailure.failed(2) && !sizeFailure.stderr.contains(oversized))
    for provider in ["openai", "elevenlabs"] {
        let refused = try await invoke(["render", "--provider", provider], text: Data(demo.utf8), key: privateMarker)
        precondition(refused.failed(2) && refused.stderr.contains("--allow-network") && !refused.stderr.contains(privateMarker))
        let absent = try await invoke(["render", "--provider", provider, "--allow-network"], text: Data(demo.utf8))
        precondition(absent.failed(2) && absent.stderr.contains("--key-fd"))
        let textWithKey = Data(("Exemplo " + privateMarker + ".").utf8)
        let keyInText = try await invoke(["render", "--provider", provider, "--allow-network"],
                                         text: textWithKey, key: privateMarker)
        precondition(keyInText.failed(2) && keyInText.stderr.contains("parece conter uma chave"))
        precondition(!keyInText.stderr.contains(privateMarker))
    }
    let unclosed = Pipe()
    let expired = try await invoke(["render", "--provider", "openai", "--allow-network",
                                    "--key-fd", String(unclosed.fileHandleForReading.fileDescriptor)],
                                   text: Data(demo.utf8))
    try unclosed.fileHandleForWriting.close()
    precondition(expired.failed(2) && expired.stderr.contains("Prazo"))
    let markerText = "Exemplo " + "sk_" + String(repeating: "0", count: 48)
    let localRefusal = try await invoke(["render"], text: Data(markerText.utf8))
    precondition(localRefusal.failed(2) && !localRefusal.stderr.contains(markerText))
    let speakRefusal = try await invoke(["speak"], text: Data(markerText.utf8))
    precondition(speakRefusal.failed(2) && !speakRefusal.stderr.contains(markerText) && spoken.isEmpty)
    let speakNetwork = try await invoke(["speak", "--allow-network"], text: Data(demo.utf8))
    precondition(speakNetwork.failed(2) && spoken.isEmpty)
    let played = try await invoke(["speak", "--speed", "1.25", "--timing"], text: Data(demo.utf8))
    let timings = try played.stderr.split(separator: "\n").map { line in
        try JSONDecoder().decode(CLITestTiming.self, from: Data(line.utf8))
    }
    precondition(played.status == 0 && played.stdout.isEmpty && spoken == [demo] && !played.stderr.contains(demo))
    precondition(timings.map(\.stage) == ["entrada_lida", "primeira_palavra", "fala_concluida"])
    precondition(timings.map(\.elapsed_ms) == timings.map(\.elapsed_ms).sorted())
    let noOpenAI = await openAI.inputs.isEmpty
    let noEleven = await eleven.texts.isEmpty
    precondition(noOpenAI && noEleven && !files.fileExists(atPath: generated.path))

    let fromStdin = try await invoke(["render", "--speed", "1.25"], text: Data(demo.utf8))
    let firstLocal = try fromStdin.output()
    let contents = try Data(contentsOf: firstLocal)
    precondition(fromStdin.stderr.isEmpty && firstLocal.deletingLastPathComponent().path == generated.path)
    precondition(contents == localAudio)
    let path = try makeInput(Data(demo.utf8))
    let fromFile = try await invoke(["render", "--timing", "--speed", "1.25", "--input", path, "--output-dir", alternative.path])
    let renderTimings = try fromFile.stderr.split(separator: "\n").map { line in
        try JSONDecoder().decode(CLITestTiming.self, from: Data(line.utf8))
    }
    precondition(renderTimings.map(\.stage) == ["entrada_lida", "sintese_pronta", "wav_pronto"])
    let secondLocal = try fromFile.output()
    let otherContents = try Data(contentsOf: secondLocal)
    precondition(secondLocal.deletingLastPathComponent().path == alternative.path && otherContents == localAudio)
    let unwritable = try await invoke(["render", "--speed", "1.25", "--input", path, "--output-dir", path])
    precondition(unwritable.failed(4) && !unwritable.stderr.contains(path))

    let openFlags = ["render", "--provider", "openai", "--allow-network", "--voice", "cedar"]
    let first = String(repeating: "á", count: 360)
    let openText = Data((first + "\n" + demo).utf8)
    let openResult = try await invoke(openFlags, text: openText, key: MockRequests.marker)
    let openFile = try Data(contentsOf: openResult.output())
    let openInputs = await openAI.inputs
    precondition(openInputs == [first, demo] && openResult.stderr.contains("OpenAI") && openResult.stderr.contains("custos"))
    precondition(openResult.stderr.contains("gpt-realtime-2.1-mini") && openResult.stderr.contains("US$ 20,00"))
    let openRate = try PCM.checkedRate(openFile)
    precondition(openRate == 24_000 && openFile.dropFirst(44) == Data([1, 2, 3, 4, 1, 2, 3, 4]))
    await openAI.replaceNextTranscript(with: "Texto divergente.")
    let mismatch = try await invoke(openFlags, text: Data(demo.utf8), key: MockRequests.marker)
    precondition(mismatch.failed(3) && mismatch.stderr.contains("transcrição não confere"))
    precondition(!mismatch.stderr.contains(demo) && !mismatch.stderr.contains(MockRequests.marker))

    let elevenBase = ["render", "--provider", "elevenlabs", "--allow-network", "--model", "eleven_flash_v2_5", "--speed", "1.1"]
    let suspect = "sk_" + String(repeating: "0", count: 48)
    for id in [suspect, CLIElevenLabs.marker] {
        let unsafe = try await invoke(elevenBase + ["--voice", id], text: Data(demo.utf8), key: CLIElevenLabs.marker)
        precondition(unsafe.failed(2) && unsafe.stderr.contains("parece uma chave") && !unsafe.stderr.contains(id))
    }
    let callsBefore = await eleven.texts.isEmpty
    precondition(callsBefore)
    let elevenFlags = elevenBase + ["--voice", CLIElevenLabs.voice]
    let elevenFirst = String(repeating: "ó", count: 900)
    let elevenText = Data((elevenFirst + "\n" + demo).utf8)
    let elevenResult = try await invoke(elevenFlags, text: elevenText, key: CLIElevenLabs.marker)
    let elevenFile = try Data(contentsOf: elevenResult.output())
    let elevenInputs = await eleven.texts
    let decoded = try MP3Decoder.decode(syntheticMP3())
    let elevenRate = try PCM.checkedRate(elevenFile)
    precondition(elevenResult.stderr.contains("ElevenLabs") && elevenResult.stderr.contains("créditos"))
    precondition(elevenInputs == [elevenFirst, demo] && elevenRate == 44_100 && elevenFile.dropFirst(44) == decoded + decoded)
    let broken = Data((elevenFirst + "\n" + CLIElevenLabs.invalidAudio + "\n" + elevenFirst).utf8)
    let brokenResult = try await invoke(elevenFlags, text: broken, key: CLIElevenLabs.marker)
    let afterInvalid = await eleven.texts
    precondition(brokenResult.failed(3) && afterInvalid == elevenInputs + [elevenFirst, CLIElevenLabs.invalidAudio])
    let unauthorized = try await invoke(elevenFlags, text: Data(CLIElevenLabs.unauthorized.utf8), key: CLIElevenLabs.marker)
    precondition(unauthorized.failed(3) && unauthorized.stderr.contains("chave da API"))
    precondition(!unauthorized.stderr.contains(CLIElevenLabs.unauthorized) && !unauthorized.stderr.contains(CLIElevenLabs.marker))

    let saved = try files.contentsOfDirectory(at: generated, includingPropertiesForKeys: nil)
    precondition(saved.count == 3)
    for file in saved {
        precondition(file.lastPathComponent.hasPrefix("Sky Voice - ") && file.pathExtension == "wav")
        let permissions = try files.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        precondition(permissions == 0o600)
    }
}

private struct CLITestTiming: Decodable {
    let stage: String
    let elapsed_ms: Int
}

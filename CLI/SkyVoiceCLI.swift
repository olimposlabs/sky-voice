import Darwin
import Foundation

@MainActor
struct SkyVoiceCLI {
    let openAI: OpenAISpeech
    let elevenLabs: ElevenLabsSpeech
    var localVoices: () -> [LocalVoice] = LocalSpeech.availableVoices
    var renderLocal: (String, String, Double) async throws -> Data = { text, voice, speed in
        let utterance = try LocalSpeech.utterance(text: text, voiceID: voice, speed: speed)
        return try await LocalSpeech.render(utterance).wav
    }
    var destination = AudioArchive.defaultDirectory
    var keyReadTimeout: Duration = .seconds(10)

    private static let help = """
        Uso: sky-voice voices [--provider local|openai|elevenlabs]
             sky-voice render [opções]

        voices lista as vozes em JSON, sem conexão.
        render sintetiza um WAV e devolve o caminho absoluto em JSON.

        --provider NOME   local (padrão), openai ou elevenlabs
        --voice ID        ID listado por voices ou ID próprio na ElevenLabs
        --speed VALOR     0.5 a 2 no modo local, 0.7 a 1.2 na ElevenLabs
        --model ID        eleven_multilingual_v2 (padrão) ou eleven_flash_v2_5
        --input ARQUIVO   Texto UTF-8 de até 1 MiB. Use - para stdin (padrão).
        --output-dir DIR  Pasta de saída. Padrão: ~/Documents/Skydive/Sky Voice
        --allow-network   Autoriza envio do texto e possível cobrança do provedor
        --key-fd N        Lê a chave de um descritor de arquivo herdado maior que 2
        -h, --help        Mostra esta ajuda
        """

    func run(_ arguments: [String], stdin: FileHandle = .standardInput,
             stdout: FileHandle = .standardOutput, stderr: FileHandle = .standardError) async -> Int32 {
        do {
            try Task.checkCancellation()
            switch try Command(arguments) {
            case .help:
                try Self.writeLine(Self.help, to: stdout)
            case .voices(let provider):
                try Self.writeJSON(voices(for: provider), to: stdout)
            case .render(let options):
                let recording = try await makeRecording(options, stdin: stdin, stderr: stderr)
                let directory = options.outputDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) }
                    ?? destination
                let saved = try await AudioArchive(directory: directory).save(recording)
                try Self.writeJSON(["path": saved.path], to: stdout)
            }
            return 0
        } catch let error as UsageError {
            return Self.report(error.message, code: 2, to: stderr)
        } catch is CancellationError {
            return Self.report("Operação interrompida.", code: 130, to: stderr)
        } catch let error as SpeechFailure {
            return Self.report(error.localizedDescription, code: 3, to: stderr)
        } catch let error as AudioArchive.Failure {
            let code: Int32 = if case .invalidAudio = error { 3 } else { 4 }
            return Self.report(error.localizedDescription, code: code, to: stderr)
        } catch {
            return Self.report("Erro ao escrever a saída do comando.", code: 4, to: stderr)
        }
    }

    private func voices(for provider: Provider) -> [Voice] {
        switch provider {
        case .local:
            return localVoices().map { Voice(id: $0.id, name: $0.title, language: $0.language) }
        case .openAI:
            return OpenAISpeech.voices.map { Voice(id: $0, name: $0.capitalized, language: nil) }
        case .elevenLabs:
            return ElevenLabsSpeech.voices.map { Voice(id: $0.id, name: $0.title, language: nil) }
        }
    }

    private func makeRecording(_ options: RenderOptions, stdin: FileHandle, stderr: FileHandle) async throws -> Recording {
        let available = voices(for: options.provider)
        guard let voice = options.voice ?? available.first?.id else {
            throw UsageError("Nenhuma voz instalada em português. Consulte o comando voices.")
        }
        if options.provider != .elevenLabs && !available.contains(where: { $0.id == voice }) {
            throw UsageError("Voz indisponível para este provedor. Consulte o comando voices.")
        }

        let text = try Self.readText(options.input, stdin: stdin)
        guard text.contains(where: { !$0.isWhitespace }) else { throw UsageError("A entrada de texto está vazia.") }
        if options.provider == .local {
            if let problem = SpeechText.problem(in: text) { throw UsageError(problem.localizedDescription) }
            do {
                let wav = try await renderLocal(text, voice, options.speed)
                return Recording(source: .local, parts: [wav])
            } catch let error as SpeechFailure {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SynthesisError("Falha na síntese de voz local.")
            }
        }

        guard let descriptor = options.keyDescriptor else {
            throw UsageError("Informe o descritor da chave do provedor com --key-fd.")
        }
        var info = stat()
        let descriptorError = "Use um pipe ou arquivo legível para --key-fd, com até 4096 bytes em UTF-8."
        guard fstat(descriptor, &info) == 0,
              [S_IFIFO, S_IFREG].contains(info.st_mode & S_IFMT) else { throw UsageError(descriptorError) }
        let rawKey = try Self.readUTF8(descriptor, limit: SpeechCredentials.maxKeyBytes, errorMessage: descriptorError,
                                      deadline: .now.advanced(by: keyReadTimeout))
        guard let key = SpeechCredentials.token(rawKey) else { throw UsageError("A chave está vazia ou é inválida.") }
        if let problem = SpeechText.problem(in: text, key: key) { throw UsageError(problem.localizedDescription) }
        let source: Recording.Source
        let limit: Int
        let synthesize: (String) async throws -> Data
        switch options.provider {
        case .local:
            throw UsageError("A chave só é usada com um provedor online.")
        case .openAI:
            source = .openAI
            limit = OpenAISpeech.byteLimit
            synthesize = { try await openAI.synthesize(text: $0, voice: voice, key: key) }
        case .elevenLabs:
            if let issue = ElevenLabsSpeech.voiceIDProblem(voice, key: key) {
                throw UsageError(issue.localizedDescription)
            }
            source = .elevenLabs
            limit = SpeechChunks.byteLimit
            synthesize = {
                try await elevenLabs.synthesize(text: $0, voiceID: voice, model: options.model,
                                                speed: options.speed, key: key)
            }
        }

        let ranges: [NSRange]
        do { ranges = try SpeechChunks.split(text, limit: limit) }
        catch let error as SpeechChunks.SplitError { throw UsageError(error.localizedDescription) }
        let original = text as NSString
        try Task.checkCancellation()
        try Self.writeLine(options.provider.notice, to: stderr)
        var parts: [Data] = []
        var bytes = 0
        for range in ranges {
            try Task.checkCancellation()
            let part = try await synthesize(original.substring(with: range))
            guard part.count <= Recording.maxBufferedBytes - bytes else {
                throw SynthesisError("Áudio longo demais. Divida o texto em leituras menores.")
            }
            parts.append(part)
            bytes += part.count
        }
        return Recording(source: source, parts: parts)
    }

    private static func readText(_ path: String?, stdin: FileHandle) throws -> String {
        let message = "Use texto UTF-8 de até 1 MiB em stdin ou em um arquivo legível."
        let limit = SpeechText.maxInputBytes
        guard let path, path != "-" else {
            return try readUTF8(stdin.fileDescriptor, limit: limit, errorMessage: message)
        }
        let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { throw UsageError(message) }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw UsageError(message) }
        return try readUTF8(descriptor, limit: limit, errorMessage: message)
    }

    private static func readUTF8(_ descriptor: Int32, limit: Int, errorMessage: String,
                                 deadline: ContinuousClock.Instant? = nil) throws -> String {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var input = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        while true {
            try Task.checkCancellation()
            if let deadline, ContinuousClock.now >= deadline {
                throw UsageError("Prazo para ler a chave esgotado. Feche a ponta de escrita do pipe após enviar a chave.")
            }
            // Uma entrada incompleta de um pipe continua cancelável com Ctrl+C.
            let ready = poll(&input, 1, 100)
            if ready < 0 && errno == EINTR { continue }
            guard ready >= 0 else { throw UsageError(errorMessage) }
            if ready == 0 { continue }

            let length = min(buffer.count, limit - data.count + 1)
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, length) }
            if count < 0 && (errno == EINTR || errno == EAGAIN) { continue }
            guard count >= 0, count <= limit - data.count else { throw UsageError(errorMessage) }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        guard let value = String(data: data, encoding: .utf8) else { throw UsageError(errorMessage) }
        return value
    }

    private static func writeJSON(_ value: some Encodable, to output: FileHandle) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(value)
        data.append(10)
        try output.write(contentsOf: data)
    }

    private static func writeLine(_ line: String, to output: FileHandle) throws {
        try output.write(contentsOf: Data((line + "\n").utf8))
    }

    private static func report(_ message: String, code: Int32, to stderr: FileHandle) -> Int32 {
        try? writeLine("sky-voice: " + message, to: stderr)
        return code
    }
}

private struct UsageError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

private struct SynthesisError: SpeechFailure {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private struct Voice: Encodable {
    let id: String
    let name: String
    let language: String?
}

private enum Provider: String {
    case local
    case openAI = "openai"
    case elevenLabs = "elevenlabs"

    var notice: String {
        switch self {
        case .local: return ""
        case .openAI: return "O texto será enviado à OpenAI e poderá gerar custos."
        case .elevenLabs: return "O texto será enviado à ElevenLabs e consumirá créditos."
        }
    }
}

private struct RenderOptions {
    let provider: Provider
    let voice: String?
    let speed: Double
    let model: ElevenLabsSpeech.Model
    let input: String?
    let outputDirectory: String?
    let keyDescriptor: Int32?

    init(provider: Provider, flags: [String: String]) throws {
        if provider == .local {
            guard flags["--allow-network"] == nil, flags["--key-fd"] == nil else {
                throw UsageError("--allow-network e --key-fd são opções dos provedores online.")
            }
        } else {
            guard flags["--allow-network"] != nil else {
                throw UsageError(provider.notice + " Use --allow-network para autorizar.")
            }
            guard let value = flags["--key-fd"], let number = Int32(value), number > 2 else {
                throw UsageError("Indique um descritor herdado maior que 2 com --key-fd.")
            }
        }
        if provider != .elevenLabs && flags["--model"] != nil {
            throw UsageError("--model é uma opção da ElevenLabs.")
        }
        guard let model = flags["--model"].map(ElevenLabsSpeech.Model.init(rawValue:)) ?? .multilingual else {
            throw UsageError("Modelo da ElevenLabs inválido. Consulte --help.")
        }
        if provider == .openAI && flags["--speed"] != nil {
            throw UsageError("O WAV da OpenAI preserva o ritmo gerado pela API. Remova --speed.")
        }
        let range = provider == .elevenLabs ? ElevenLabsSpeech.speedRange : 0.5...2.0
        guard let speed = flags["--speed"].map(Double.init) ?? 1, range.contains(speed) else {
            throw UsageError("Velocidade inválida para o provedor. Consulte --help.")
        }
        self.provider = provider
        self.model = model
        self.speed = speed
        voice = flags["--voice"]
        input = flags["--input"]
        outputDirectory = flags["--output-dir"]
        keyDescriptor = flags["--key-fd"].flatMap { Int32($0) }
    }
}

private enum Command {
    case help
    case voices(Provider)
    case render(RenderOptions)

    init(_ arguments: [String]) throws {
        var rest = arguments[...]
        let help = ["-h", "--help"]
        guard let verb = rest.popFirst() else {
            self = .help
            return
        }
        if rest.isEmpty && help.contains(verb) {
            self = .help
            return
        }
        guard verb == "voices" || verb == "render" else { throw UsageError("Comando desconhecido. Use --help.") }
        if rest.count == 1, let flag = rest.first, help.contains(flag) {
            self = .help
            return
        }

        let accepted: Set<String> = verb == "voices" ? ["--provider"] : [
            "--provider", "--voice", "--speed", "--model", "--input", "--output-dir", "--allow-network", "--key-fd"
        ]
        var flags: [String: String] = [:]
        while let flag = rest.popFirst() {
            guard accepted.contains(flag), flags[flag] == nil else {
                throw UsageError("Opção desconhecida ou repetida. Consulte --help.")
            }
            if flag == "--allow-network" {
                flags[flag] = "true"
            } else {
                guard let value = rest.popFirst(), !value.isEmpty, !value.hasPrefix("--") else {
                    throw UsageError("Falta um valor para \(flag). Consulte --help.")
                }
                flags[flag] = value
            }
        }
        guard let provider = Provider(rawValue: flags["--provider"] ?? "local") else {
            throw UsageError("Provedor inválido. Escolha local, openai ou elevenlabs.")
        }
        self = verb == "voices" ? .voices(provider) : .render(try RenderOptions(provider: provider, flags: flags))
    }
}

import AVFoundation
import Foundation

struct LocalVoice {
    let id: String
    let name: String
    let language: String
    let title: String
}

private enum LocalSpeechError: SpeechFailure {
    case missingVoice, emptyText, interrupted, format, tooLong

    var errorDescription: String? {
        switch self {
        case .missingVoice: return "A voz não está disponível neste Mac. Selecione outra voz em português."
        case .emptyText: return "Cole ou digite um texto para começar."
        case .interrupted: return "O macOS interrompeu a leitura. Tente novamente."
        case .format: return "A voz não produziu áudio compatível. Tente outra voz."
        case .tooLong: return "A leitura excede 256 MiB de áudio local. Divida o texto em partes."
        }
    }
}

@MainActor
final class LocalSpeech {
    private let player = AudioPlayer()
    private var rendering: Task<Void, Never>?
    private var tracking: Task<Void, Never>?
    private var paused = false
    private var completion: ((Result<Data, Error>) -> Void)?

    // Uma extensão de terceiros pode usar serviços externos. Oferecemos só
    // vozes da Apple que o sistema consegue abrir pelo identificador local.
    private static func installedVoice(_ id: String) -> AVSpeechSynthesisVoice? {
        guard id.hasPrefix("com.apple."),
              let voice = AVSpeechSynthesisVoice(identifier: id),
              voice.language.lowercased().hasPrefix("pt-"),
              !voice.voiceTraits.contains(.isPersonalVoice)
        else { return nil }
        return voice
    }

    static func availableVoices() -> [LocalVoice] {
        var ids = Set<String>()
        let voices = AVSpeechSynthesisVoice.speechVoices().compactMap { voice -> AVSpeechSynthesisVoice? in
            guard voice.language.lowercased().hasPrefix("pt-"),
                  ids.insert(voice.identifier).inserted else { return nil }
            return installedVoice(voice.identifier)
        }
        func rank(_ voice: AVSpeechSynthesisVoice) -> (Int, Int, Int, Int, String) {
            (voice.voiceTraits.contains(.isNoveltyVoice) ? 1 : 0,
             voice.language == "pt-BR" ? 0 : 1,
             -voice.quality.rawValue,
             voice.identifier.localizedCaseInsensitiveContains("luciana") ? 0 : 1,
             voice.name)
        }
        var titles: [String: Int] = [:]
        return voices.sorted { rank($0) < rank($1) }.map { voice in
            let region: String
            switch voice.language {
            case "pt-BR": region = "Brasil"
            case "pt-PT": region = "Portugal"
            default: region = voice.language
            }
            var title = "\(voice.name) · \(region)"
            if voice.quality == .premium { title += " · Premium" }
            if voice.quality == .enhanced { title += " · Aprimorada" }
            if voice.voiceTraits.contains(.isNoveltyVoice) { title += " · Efeito" }
            let number = titles[title, default: 0] + 1
            titles[title] = number
            if number > 1 { title += " (\(number))" }
            return LocalVoice(id: voice.identifier, name: voice.name, language: voice.language, title: title)
        }
    }

    static func utterance(text: String, voiceID: String, speed: Double) throws -> AVSpeechUtterance {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LocalSpeechError.emptyText
        }
        if let problem = SpeechText.problem(in: text) { throw problem }
        guard let voice = installedVoice(voiceID) else { throw LocalSpeechError.missingVoice }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(2, max(0.5, speed)))
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
        return utterance
    }

    func speak(text: String, voiceID: String, speed: Double,
               onProgress: @escaping (NSRange) -> Void,
               onFinish: @escaping (Result<Data, Error>) -> Void) {
        stop()
        completion = onFinish
        do {
            let utterance = try Self.utterance(text: text, voiceID: voiceID, speed: speed)
            rendering = Task { [weak self] in
                do {
                    let clip = try await Self.render(utterance)
                    guard let self, !Task.isCancelled else { return }
                    self.rendering = nil
                    // A velocidade já foi aplicada pelo sintetizador. O arquivo
                    // devolvido ao fim é o mesmo WAV usado nesta reprodução.
                    try self.player.prepare(clip.wav, speed: 1) { [weak self] success in
                        self?.complete(success ? .success(clip.wav) : .failure(LocalSpeechError.interrupted))
                    }
                    self.follow(clip.words, onProgress)
                    if !self.paused && !self.player.play() { throw LocalSpeechError.interrupted }
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.complete(.failure(error))
                }
            }
        } catch {
            complete(.failure(error))
        }
    }

    private func follow(_ words: [LocalAudio.Word], _ onProgress: @escaping (NSRange) -> Void) {
        tracking = Task { [weak self] in
            var index = 0
            while let self, !Task.isCancelled, index < words.count {
                if !self.paused {
                    let now = self.player.currentTime
                    let first = index
                    while index < words.count, words[index].start <= now { index += 1 }
                    if index > first { onProgress(words[index - 1].range) }
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    func pause() -> Bool {
        guard completion != nil, !paused else { return false }
        paused = true
        player.pause()
        return true
    }

    func resume() -> Bool {
        guard completion != nil, paused else { return false }
        paused = false
        if rendering == nil && !player.play() {
            complete(.failure(LocalSpeechError.interrupted))
            return false
        }
        return true
    }

    func stop() {
        completion = nil
        rendering?.cancel()
        rendering = nil
        tracking?.cancel()
        tracking = nil
        player.stop()
        paused = false
    }

    private func complete(_ result: Result<Data, Error>) {
        let callback = completion
        stop()
        callback?(result)
    }

    static func render(_ utterance: AVSpeechUtterance) async throws -> LocalAudio {
        try Task.checkCancellation()
        let synthesizer = AVSpeechSynthesizer()
        let (stream, output) = AsyncThrowingStream<LocalAudio.Event, Error>.makeStream()
        let budget = LocalAudio.Budget()
        // O prazo limita a inatividade, não o tempo total de um texto longo.
        func watchdog() -> Task<Void, Error> {
            Task {
                try await Task.sleep(for: .seconds(20))
                output.finish(throwing: LocalSpeechError.interrupted)
            }
        }
        var timeout = watchdog()
        defer {
            timeout.cancel()
            output.finish()
            synthesizer.stopSpeaking(at: .immediate)
        }
        let receive: @Sendable (AVAudioBuffer) -> Void = { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else {
                output.finish(throwing: LocalSpeechError.format)
                return
            }
            // O macOS indica fim com zero quadros ou um único quadro de silêncio.
            if pcm.frameLength <= 1 {
                output.yield(.end)
                output.finish()
                return
            }
            // O produtor também respeita o limite, inclusive quando o consumidor está ocupado.
            guard budget.reserve(bytes: Int(pcm.frameLength) * 2) else {
                output.finish(throwing: LocalSpeechError.tooLong)
                return
            }
            // O sistema pode reutilizar a memória assim que o callback retornar.
            do { output.yield(.audio(try LocalAudio.Block(pcm))) }
            catch { output.finish(throwing: error) }
        }
        let markers: @Sendable ([AVSpeechSynthesisMarker]) -> Void = { marks in
            let words = marks.filter { $0.mark == .word }.map {
                LocalAudio.Marker(offset: Int(clamping: $0.byteSampleOffset), range: $0.textRange)
            }
            if !words.isEmpty { output.yield(.markers(words)) }
        }
        var builder = LocalAudio.Builder()
        synthesizer.write(utterance, toBufferCallback: receive, toMarkerCallback: markers)
        for try await event in stream {
            try Task.checkCancellation()
            switch event {
            case .audio(let block):
                timeout.cancel()
                timeout = watchdog()
                try builder.append(block)
            case .markers(let words):
                builder.mark(words)
            case .end:
                return try builder.finish(text: utterance.speechString)
            }
        }
        throw LocalSpeechError.interrupted
    }

    static func playDirect(_ utterance: AVSpeechUtterance, onStart: () -> Void) async throws {
        try Task.checkCancellation()
        let synthesizer = AVSpeechSynthesizer()
        let (events, output) = AsyncThrowingStream<DirectSpeechDelegate.Event, Error>.makeStream(bufferingPolicy: .bufferingNewest(16))
        let delegate = DirectSpeechDelegate(output: output)
        synthesizer.delegate = delegate
        func watchdog() -> Task<Void, Error> {
            Task {
                try await Task.sleep(for: .seconds(20))
                output.finish(throwing: LocalSpeechError.interrupted)
            }
        }
        var timeout = watchdog()
        var started = false
        defer {
            timeout.cancel()
            output.finish()
            synthesizer.delegate = nil
            synthesizer.stopSpeaking(at: .immediate)
            withExtendedLifetime(delegate) {}
        }
        synthesizer.speak(utterance)
        for try await event in events {
            try Task.checkCancellation()
            if event == .finished { return }
            if !started {
                started = true
                onStart()
            }
            timeout.cancel()
            timeout = watchdog()
        }
        try Task.checkCancellation()
        throw LocalSpeechError.interrupted
    }
}

private final class DirectSpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    enum Event: Sendable { case progress, finished }
    let output: AsyncThrowingStream<Event, Error>.Continuation

    init(output: AsyncThrowingStream<Event, Error>.Continuation) {
        self.output = output
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
                           utterance: AVSpeechUtterance) { output.yield(.progress) }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        output.yield(.finished)
        output.finish()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        output.finish(throwing: LocalSpeechError.interrupted)
    }
}

struct LocalAudio {
    static let maxBytes = Recording.maxBufferedBytes
    let wav: Data
    let words: [Word]

    final class Budget: @unchecked Sendable {
        private let lock = NSLock()
        private var remaining = LocalAudio.maxBytes

        func reserve(bytes: Int) -> Bool {
            lock.withLock {
                guard (0...remaining).contains(bytes) else { return false }
                remaining -= bytes
                return true
            }
        }
    }

    struct Word {
        let start: TimeInterval
        let range: NSRange
    }

    struct Marker {
        let offset: Int
        let range: NSRange
    }

    enum Event { case audio(Block), markers([Marker]), end }

    struct Block {
        let samples: Data
        let rate: Int
        let frameSize: Int

        init(_ pcm: AVAudioPCMBuffer) throws {
            let count = Int(pcm.frameLength)
            let channels = Int(pcm.format.channelCount)
            guard let rate = Int(exactly: pcm.format.sampleRate), (8_000...192_000).contains(rate),
                  count > 0, channels > 0 else { throw LocalSpeechError.format }
            guard count <= maxBytes / 2 else { throw LocalSpeechError.tooLong }
            self.rate = rate
            frameSize = Int(pcm.format.streamDescription.pointee.mBytesPerFrame)
            let step = pcm.stride
            func convert(_ sample: (Int, Int) -> Float) -> Data {
                var bytes = Data(count: count * 2)
                bytes.withUnsafeMutableBytes { buffer in
                    let output = buffer.bindMemory(to: Int16.self)
                    for i in 0..<count {
                        var total: Float = 0
                        for ch in 0..<channels { total += sample(ch, i * step) }
                        let scaled = min(32_767, max(-32_768, total / Float(channels)))
                        output[i] = Int16(scaled.rounded()).littleEndian
                    }
                }
                return bytes
            }
            if let data = pcm.floatChannelData {
                samples = convert { data[$0][$1] * 32_768 }
            } else if let data = pcm.int16ChannelData {
                samples = convert { Float(data[$0][$1]) }
            } else if let data = pcm.int32ChannelData {
                samples = convert { Float(data[$0][$1]) / 65_536 }
            } else {
                throw LocalSpeechError.format
            }
        }
    }

    struct Builder {
        private var samples = Data()
        private var rate = 0
        private var frameSize = 0
        private var previousStart = 0
        private var markersBeforeAudio = false
        private var marks: [(base: Int, marker: Marker)] = []

        mutating func append(_ block: Block) throws {
            guard rate == 0 || rate == block.rate else { throw LocalSpeechError.format }
            guard samples.count <= maxBytes - block.samples.count else { throw LocalSpeechError.tooLong }
            rate = block.rate
            frameSize = block.frameSize
            previousStart = samples.count / 2
            samples.append(block.samples)
        }

        mutating func mark(_ words: [Marker]) {
            if samples.isEmpty { markersBeforeAudio = true }
            let base = markersBeforeAudio ? samples.count / 2 : previousStart
            for word in words { marks.append((base, word)) }
        }

        func finish(text: String) throws -> LocalAudio {
            guard !samples.isEmpty, frameSize > 0 else { throw LocalSpeechError.format }
            let wav = try PCM.wav(samples, sampleRate: rate, maxBytes: maxBytes)
            let totalFrames = samples.count / 2
            let length = text.utf16.count
            var words: [Word] = []
            for (base, marker) in marks {
                let range = marker.range
                guard range.length > 0, range.location <= length - range.length else { continue }
                let frame = base + marker.offset / frameSize
                let start = Double(frame) / Double(rate)
                guard frame < totalFrames && start > (words.last?.start ?? -1) else {
                    words.removeAll()
                    break
                }
                words.append(Word(start: start, range: range))
            }
            // Nem todas as vozes fornecem marcadores de palavra.
            if words.isEmpty {
                let duration = Double(totalFrames) / Double(rate)
                (text as NSString).enumerateSubstrings(in: NSRange(location: 0, length: length),
                                                       options: [.byWords, .substringNotRequired]) { _, range, _, _ in
                    let start = Double(range.location) * duration / Double(length)
                    words.append(Word(start: start, range: range))
                }
            }
            return LocalAudio(wav: wav, words: words)
        }
    }
}

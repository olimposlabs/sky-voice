import Foundation

@MainActor
protocol LocalReading: AnyObject {
    func speak(text: String, voiceID: String, speed: Double,
               onProgress: @escaping (NSRange) -> Void,
               onFinish: @escaping (Result<Data, Error>) -> Void)
    func pause() -> Bool
    func resume() -> Bool
    func stop()
}

@MainActor
protocol AudioPlaying: AnyObject {
    func prepare(_ data: Data, speed: Double, onFinish: @escaping (Bool) -> Void) throws
    func play() -> Bool
    func pause()
    func stop()
}

@MainActor
final class Reader {
    enum State { case idle, loading, playing, paused, saving }

    private struct OnlineReading {
        let text: NSString
        let ranges: [NSRange]
        let playbackSpeed: Double
        let source: Recording.Source
        let synthesize: @Sendable (String) async throws -> Data
        var index = 0
        var waitingToFetch = false
    }

    private let local: LocalReading
    private let service: OpenAISpeech
    private let elevenLabs: ElevenLabsSpeech
    private let player: AudioPlaying
    private let archive: AudioArchive
    private var parts: [Data] = []
    private var bufferedBytes = 0
    private var online: OnlineReading?
    private var request: Task<Void, Never>?
    private var generation = UUID()
    private(set) var state: State = .idle
    private(set) var message = ""
    private(set) var failed = false
    private(set) var savedFile: URL?
    var destination: URL { archive.directory }
    var onSaveFinished: ((Bool) -> Void)?
    var onChange: () -> Void = {}
    var onHighlight: (NSRange?) -> Void = { _ in }

    init(local: LocalReading, service: OpenAISpeech, player: AudioPlaying, elevenLabs: ElevenLabsSpeech,
         archive: AudioArchive) {
        self.local = local
        self.service = service
        self.player = player
        self.elevenLabs = elevenLabs
        self.archive = archive
    }

    func readLocal(_ text: String, voiceID: String, speed: Double) {
        guard state == .idle, !voiceID.isEmpty,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let id = generation
        savedFile = nil
        if rejectUnsafeText(text) { return }
        update(.playing)
        local.speak(text: text, voiceID: voiceID, speed: speed) { [weak self] range in
            guard let self, self.generation == id else { return }
            self.onHighlight(range)
        } onFinish: { [weak self] result in
            guard let self, self.generation == id else { return }
            switch result {
            case .success(let wav): self.save(Recording(source: .local, parts: [wav]))
            case .failure(let error): self.finish(error.localizedDescription, failed: true)
            }
        }
    }

    func saveAgentAlert(_ wav: Data) {
        guard state == .idle else { return }
        savedFile = nil
        save(Recording(source: .local, parts: [wav]), successMessage: "Aviso salvo")
    }

    func readOpenAI(_ text: String, voice: String, speed: Double, key: String) {
        guard (0.5...2.0).contains(speed) else { return }
        readOnline(text, key: key, source: .openAI, limit: OpenAISpeech.byteLimit, playbackSpeed: speed) { [service] chunk in
            try await service.synthesize(text: chunk, voice: voice, key: key)
        }
    }

    func readElevenLabs(_ text: String, voiceID: String, model: ElevenLabsSpeech.Model,
                        speed: Double, key: String) {
        readOnline(text, key: key, source: .elevenLabs, limit: SpeechChunks.byteLimit, playbackSpeed: 1) { [elevenLabs] chunk in
            try await elevenLabs.synthesize(text: chunk, voiceID: voiceID, model: model, speed: speed, key: key)
        }
    }

    // O provedor e as opções ficam definidos no clique, para todos os trechos desta leitura.
    private func readOnline(_ text: String, key: String, source: Recording.Source, limit: Int, playbackSpeed: Double,
                            synthesize: @escaping @Sendable (String) async throws -> Data) {
        guard state == .idle else { return }
        savedFile = nil
        if rejectUnsafeText(text, key: key) { return }
        do {
            let ranges = try SpeechChunks.split(text, limit: limit)
            guard !ranges.isEmpty else { return }
            online = OnlineReading(text: text as NSString, ranges: ranges,
                                   playbackSpeed: playbackSpeed, source: source, synthesize: synthesize)
            fetchNext()
        } catch {
            finish(error.localizedDescription, failed: true)
        }
    }

    private func rejectUnsafeText(_ text: String, key: String? = nil) -> Bool {
        guard let problem = SpeechText.problem(in: text, key: key) else { return false }
        finish(problem.localizedDescription, failed: true)
        return true
    }

    // Um único pedido por vez. Só enviamos o trecho seguinte depois de ouvir o anterior.
    private func fetchNext() {
        online?.waitingToFetch = false
        guard let job = online else { return }
        let id = generation
        let index = job.index
        let source = job.source
        let count = job.ranges.count
        let range = job.ranges[index]
        update(.loading)
        onHighlight(range)
        request = Task { [weak self] in
            do {
                let data = try await job.synthesize(job.text.substring(with: range))
                guard let self, self.generation == id else { return }
                self.request = nil
                guard data.count <= Recording.maxBufferedBytes - self.bufferedBytes else {
                    return self.finish("Áudio não salvo. Leitura maior que 256 MiB.", failed: true)
                }
                try self.player.prepare(data, speed: job.playbackSpeed) { [weak self] success in
                    guard let self, self.generation == id, self.online?.index == index else { return }
                    guard success else { return self.audioError() }
                    // Apenas após o término efetivo do som, nunca ao receber a resposta.
                    self.bufferedBytes += data.count
                    self.parts.append(data)
                    if index + 1 == count {
                        self.save(Recording(source: source, parts: self.parts))
                    } else {
                        self.online?.index += 1
                        // A pausa pode chegar entre o fim do áudio e este callback.
                        if self.state == .paused {
                            self.online?.waitingToFetch = true
                            self.update(.paused)
                        } else {
                            self.fetchNext()
                        }
                    }
                }
                if self.state != .paused { self.playAudio() }
            } catch {
                guard let self, self.generation == id else { return }
                if let failure = error as? SpeechFailure {
                    self.finish(failure.localizedDescription, failed: true)
                } else if error is CancellationError {
                    self.finish("Leitura interrompida")
                } else {
                    self.audioError()
                }
            }
        }
    }

    private func save(_ recording: Recording, successMessage: String = "Leitura concluída e salva") {
        // Solte o texto e a operação de síntese (que contém a chave) antes de gravar.
        generation = UUID()
        if online != nil { player.stop() } else { local.stop() }
        online = nil
        parts.removeAll()
        bufferedBytes = 0
        onHighlight(nil)
        update(.saving)
        request = Task { [weak self, archive] in
            do {
                let url = try await archive.save(recording)
                self?.savedFile = url
                self?.finish(successMessage)
            } catch {
                let reason = (error as? AudioArchive.Failure) ?? .write
                self?.finish("Áudio não salvo. " + reason.localizedDescription, failed: true)
            }
            let notify = self?.onSaveFinished
            self?.onSaveFinished = nil
            notify?(self?.savedFile != nil)
        }
    }

    private func audioError() {
        finish("Não foi possível reproduzir o áudio recebido. Tente outra voz.", failed: true)
    }

    private func playAudio() {
        guard player.play() else { return audioError() }
        update(.playing)
    }

    func togglePause() {
        switch state {
        case .idle, .saving: break
        case .loading: update(.paused)
        case .playing:
            if online != nil { player.pause() }
            else if !local.pause() { return }
            update(.paused)
        case .paused:
            if online == nil {
                if local.resume() { update(.playing) }
            } else if online?.waitingToFetch == true {
                fetchNext()
            } else if request != nil {
                update(.loading)
            } else {
                playAudio()
            }
        }
    }

    func stop() {
        if state != .idle && state != .saving { finish("Leitura interrompida") }
    }

    func clearMessage() {
        guard state == .idle else { return }
        message = ""
        failed = false
    }

    private func finish(_ message: String, failed: Bool = false) {
        let position: String
        if failed, let job = online, job.ranges.count > 1 {
            position = "Trecho \(job.index + 1) de \(job.ranges.count). "
        } else {
            position = ""
        }
        generation = UUID()
        request?.cancel()
        request = nil
        if state != .saving {
            if online != nil { player.stop() } else { local.stop() }
        }
        online = nil
        parts.removeAll()
        bufferedBytes = 0
        onHighlight(nil)
        state = .idle
        self.message = position + message
        self.failed = failed
        onChange()
    }

    private func update(_ state: State) {
        self.state = state
        failed = false
        let detail = online.map { " · Trecho \($0.index + 1) de \($0.ranges.count)" } ?? ""
        switch state {
        case .playing: message = "Lendo" + detail
        case .loading: message = "Gerando áudio" + detail
        case .paused: message = "Em pausa" + detail
        case .saving: message = "Salvando áudio…"
        case .idle: message = ""
        }
        onChange()
    }
}

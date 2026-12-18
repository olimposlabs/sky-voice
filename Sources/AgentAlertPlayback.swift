import Foundation

@MainActor
final class AgentAlertPlayback {
    private static let queueLimit = 16
    private static let recentLimit = 128
    private static let audioLimit = 4 * 1024 * 1024

    private let speaker: LocalReading
    private let voiceID: String
    private let batchDelay: Duration
    private var waiting: [AgentAlert] = []
    private var recent: [(key: AgentAlert.Key, expires: ContinuousClock.Instant)] = []
    private var batch: Task<Void, Never>?
    private var playing: UUID?
    private var readerIdle: Bool
    private(set) var lastAudio: Data?

    var hasPendingAudio: Bool { playing != nil || !waiting.isEmpty }

    init(speaker: LocalReading, voiceID: String, readerIdle: Bool, batchDelay: Duration = .milliseconds(150)) {
        self.speaker = speaker
        self.voiceID = voiceID
        self.readerIdle = readerIdle
        self.batchDelay = batchDelay
    }

    func enqueue(_ alert: AgentAlert, now: ContinuousClock.Instant = .now) {
        let key = alert.key
        recent.removeAll { $0.expires <= now }
        guard !recent.contains(where: { $0.key == key }), !waiting.contains(where: { $0.key == key }) else { return }
        if waiting.count == Self.queueLimit {
            guard alert.kind == .attention else { return }
            let remove = waiting.firstIndex { $0.kind == .finished } ?? waiting.startIndex
            waiting.remove(at: remove)
        }
        if recent.count == Self.recentLimit { recent.removeFirst() }
        let interval: Duration = key.occurrence == nil ? .seconds(3) : .seconds(300)
        recent.append((key, now.advanced(by: interval)))
        waiting.append(alert)
        advance()
    }

    func setReaderIdle(_ isIdle: Bool) {
        guard readerIdle != isIdle else { return }
        readerIdle = isIdle
        if readerIdle {
            if playing != nil { _ = speaker.resume() }
            advance()
        } else {
            cancelBatch()
            if playing != nil { _ = speaker.pause() }
        }
    }

    func silence() {
        cancelBatch()
        waiting.removeAll()
        playing = nil
        speaker.stop()
    }

    private func advance() {
        guard readerIdle, playing == nil, !waiting.isEmpty else { return }
        if let urgent = waiting.firstIndex(where: { $0.kind == .attention }) {
            cancelBatch()
            say(waiting.remove(at: urgent).announcement)
            return
        }
        guard batch == nil else { return }
        batch = Task { [weak self, batchDelay] in
            do { try await Task.sleep(for: batchDelay) }
            catch { return }
            guard !Task.isCancelled else { return }
            self?.playBatch()
        }
    }

    private func playBatch() {
        batch = nil
        guard readerIdle, playing == nil, let first = waiting.first else { return }
        let text: String
        if waiting.count == 1 {
            text = first.announcement
        } else {
            let agents = Set(waiting.map(\.agent))
            let source = agents.count == 1 ? " do \(first.agent.displayName)" : ""
            var projects: [String] = []
            for event in waiting {
                if let project = event.project, !projects.contains(project), projects.count < 3 {
                    projects.append(project)
                }
            }
            let location = projects.isEmpty ? "" : " Projetos: \(projects.joined(separator: ", "))."
            text = "\(waiting.count) respostas\(source) ficaram prontas.\(location)"
        }
        waiting.removeAll()
        say(text)
    }

    private func say(_ text: String) {
        let token = UUID()
        playing = token
        speaker.speak(text: text, voiceID: voiceID, speed: 1, onProgress: { _ in }) { [weak self] result in
            guard let self, self.playing == token else { return }
            self.playing = nil
            if case .success(let wav) = result, wav.count <= Self.audioLimit { self.lastAudio = wav }
            self.advance()
        }
    }

    private func cancelBatch() {
        batch?.cancel()
        batch = nil
    }
}

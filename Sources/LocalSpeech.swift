import AVFoundation
import Foundation

struct LocalVoice {
    let id: String
    let name: String
    let language: String
    let title: String
}

private enum LocalSpeechError: LocalizedError {
    case missingVoice, emptyText, interrupted

    var errorDescription: String? {
        switch self {
        case .missingVoice: return "A voz não está disponível neste Mac. Selecione outra voz em português."
        case .emptyText: return "Cole ou digite um texto para começar."
        case .interrupted: return "O macOS interrompeu a leitura. Tente novamente."
        }
    }
}

@MainActor
final class LocalSpeech {
    private var synthesizer: AVSpeechSynthesizer?
    private var delegate: SpeechEvents?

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
        guard let voice = installedVoice(voiceID) else { throw LocalSpeechError.missingVoice }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(2, max(0.5, speed)))
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
        return utterance
    }

    func speak(text: String, voiceID: String, speed: Double,
               onProgress: @escaping (NSRange) -> Void,
               onFinish: @escaping (Result<Void, Error>) -> Void) {
        stop()
        do {
            let utterance = try Self.utterance(text: text, voiceID: voiceID, speed: speed)
            let synthesizer = AVSpeechSynthesizer()
            // Cada leitura tem seu próprio delegado. Eventos já enfileirados
            // de uma leitura interrompida não afetam a próxima.
            let delegate = SpeechEvents { [weak self] origin, event in
                guard let self, self.delegate === origin else { return }
                switch event {
                case .progress(let range):
                    onProgress(range)
                case .finished, .cancelled:
                    self.delegate = nil
                    self.synthesizer = nil
                    if case .cancelled = event { onFinish(.failure(LocalSpeechError.interrupted)) }
                    else { onFinish(.success(())) }
                }
            }
            self.synthesizer = synthesizer
            self.delegate = delegate
            synthesizer.delegate = delegate
            synthesizer.speak(utterance)
        } catch {
            onFinish(.failure(error))
        }
    }

    func pause() -> Bool {
        synthesizer?.pauseSpeaking(at: .immediate) ?? false
    }

    func resume() -> Bool {
        synthesizer?.continueSpeaking() ?? false
    }

    func stop() {
        delegate = nil
        synthesizer?.delegate = nil
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
    }
}

private final class SpeechEvents: NSObject, AVSpeechSynthesizerDelegate {
    enum Event { case progress(NSRange), finished, cancelled }

    private let receive: @MainActor @Sendable (SpeechEvents, Event) -> Void

    init(receive: @escaping @MainActor @Sendable (SpeechEvents, Event) -> Void) {
        self.receive = receive
    }

    private func send(_ event: Event) {
        DispatchQueue.main.async { self.receive(self, event) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                           willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        send(.progress(range))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        send(.finished)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        send(.cancelled)
    }
}

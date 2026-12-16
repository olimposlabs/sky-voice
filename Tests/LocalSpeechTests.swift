import AVFoundation
import Foundation

private struct LocalTestFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func runLocalBufferTests() throws {
    let budget = LocalAudio.Budget()
    precondition(budget.reserve(bytes: LocalAudio.maxBytes - 2))
    precondition(!budget.reserve(bytes: 3) && budget.reserve(bytes: 2))
    precondition(!budget.reserve(bytes: 1))
    // Conversão sem instanciar um sintetizador ou uma saída de áudio.
    let format = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4)!
    buffer.frameLength = 4
    for (i, value) in [Float(-1), 0, 1, 0.5].enumerated() {
        buffer.floatChannelData![0][i] = value
        buffer.floatChannelData![1][i] = i == 3 ? -value : value
    }
    let block = try LocalAudio.Block(buffer)
    let expected = Data([0, 128, 0, 0, 255, 127, 0, 0])
    precondition(block.samples == expected)
    var builder = LocalAudio.Builder()
    precondition((try? builder.finish(text: "Oi")) == nil)
    try builder.append(block)
    builder.mark([.init(offset: 0, range: NSRange(location: 0, length: 2))])
    try builder.append(block)
    builder.mark([.init(offset: 4, range: NSRange(location: 3, length: 4))])
    let clip = try builder.finish(text: "Oi você")
    let rate = try PCM.checkedRate(clip.wav)
    precondition(rate == 22_050 && clip.wav.dropFirst(44) == expected + expected)
    precondition(clip.words.count == 2 && clip.words[1].start == 5.0 / 22_050)

    let other = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44_100,
                              channels: 1, interleaved: false)!
    let mono = AVAudioPCMBuffer(pcmFormat: other, frameCapacity: 2)!
    mono.frameLength = 2
    mono.int16ChannelData![0][0] = -1
    mono.int16ChannelData![0][1] = 42
    let second = try LocalAudio.Block(mono)
    precondition(second.samples == Data([255, 255, 42, 0]))
    precondition((try? builder.append(second)) == nil, "A taxa não pode mudar no meio da leitura.")
    var fallback = LocalAudio.Builder()
    try fallback.append(second)
    let words = try fallback.finish(text: "Oi você").words
    precondition(words.map(\.range) == [NSRange(location: 0, length: 2), NSRange(location: 3, length: 4)])
    precondition(words[1].start > words[0].start)
}

@MainActor
func runLocalSpeechTests() async throws {
    let voices = LocalSpeech.availableVoices()
    guard let first = voices.first else {
        throw LocalTestFailure("O macOS não retornou vozes locais em português.")
    }
    guard voices.allSatisfy({ $0.language.hasPrefix("pt-") && $0.id.hasPrefix("com.apple.") }),
          Set(voices.map(\.id)).count == voices.count,
          Set(voices.map(\.title)).count == voices.count else {
        throw LocalTestFailure("A lista contém vozes incompatíveis ou duplicadas.")
    }
    let demo = "Olá! Esta é uma demonstração de leitura em português."
    let utterance = try LocalSpeech.utterance(text: demo, voiceID: first.id, speed: 1)
    let slow = try LocalSpeech.utterance(text: demo, voiceID: first.id, speed: 0.5)
    let fast = try LocalSpeech.utterance(text: demo, voiceID: first.id, speed: 2)
    guard utterance.voice?.identifier == first.id, utterance.speechString == demo,
          slow.rate < utterance.rate, utterance.rate < fast.rate else {
        throw LocalTestFailure("A voz, o texto ou a velocidade não foram aplicados.")
    }
    let player = LocalSpeech()
    guard !player.pause(), !player.resume() else {
        throw LocalTestFailure("Os controles foram ativados sem leitura.")
    }
    var rejected = false
    player.speak(text: demo, voiceID: "", speed: 1, onProgress: { _ in },
                 onFinish: { if case .failure = $0 { rejected = true } })
    guard rejected else { throw LocalTestFailure("Voz indisponível não foi rejeitada.") }

    print("Vozes em português disponíveis: \(voices.count)")
    try await checkSignal(utterance, name: first.title)
    if let portuguese = voices.first(where: { $0.language == "pt-PT" && $0.id != first.id }) {
        let second = try LocalSpeech.utterance(text: demo, voiceID: portuguese.id, speed: 1)
        try await checkSignal(second, name: portuguese.title)
    }
}

@MainActor
private func checkSignal(_ utterance: AVSpeechUtterance, name: String) async throws {
    let clip = try await LocalSpeech.render(utterance)
    let rate = try PCM.checkedRate(clip.wav)
    let count = clip.wav.withUnsafeBytes { source -> Int in
        var voiced = 0
        for i in stride(from: 44, to: source.count, by: 2) {
            let sample = source.loadUnaligned(fromByteOffset: i, as: Int16.self)
            if Int16(littleEndian: sample).magnitude > 32 { voiced += 1 }
        }
        return voiced
    }
    guard count >= 1000, !clip.words.isEmpty,
          clip.words.allSatisfy({ NSMaxRange($0.range) <= utterance.speechString.utf16.count }) else {
        throw LocalTestFailure("A voz \(name) não concluiu a síntese com áudio e destaques válidos.")
    }
    print("Síntese local em memória: \(name), WAV \(rate) Hz, \(count) amostras com sinal, \(clip.words.count) destaques.")
}

import AVFoundation
import Foundation

private struct LocalTestFailure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// Verifica o sinal no primeiro canal antes de o macOS reutilizar o buffer.
private func voicedFrames(in buffer: AVAudioPCMBuffer) -> Int {
    let count = Int(buffer.frameLength)
    let step = buffer.stride
    var frames = 0
    let samples = stride(from: 0, to: count * step, by: step)
    if let data = buffer.floatChannelData?[0] {
        for i in samples where abs(data[i]) > 0.001 { frames += 1 }
    } else if let data = buffer.int16ChannelData?[0] {
        for i in samples where data[i].magnitude > 32 { frames += 1 }
    } else if let data = buffer.int32ChannelData?[0] {
        for i in samples where data[i].magnitude > 2_147_483 { frames += 1 }
    }
    return frames
}

private func collectSamples(_ output: AsyncStream<Int>.Continuation) -> AVSpeechSynthesizer.BufferCallback {
    { buffer in
        guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 1 else {
            output.yield(-1)
            output.finish()
            return
        }
        output.yield(voicedFrames(in: pcm))
    }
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
    let synth = AVSpeechSynthesizer()
    let (stream, output) = AsyncStream<Int>.makeStream()
    let timeout = Task {
        try await Task.sleep(for: .seconds(20))
        output.finish()
    }
    defer {
        timeout.cancel()
        output.finish()
        synth.stopSpeaking(at: .immediate)
    }
    synth.write(utterance, toBufferCallback: collectSamples(output))
    var count = 0
    var ended = false
    for await frames in stream {
        if frames == -1 { ended = true; break }
        count += frames
    }
    guard ended, count >= 1000 else {
        throw LocalTestFailure("A voz \(name) não concluiu a síntese com áudio suficiente em até 20 s.")
    }
    print("Síntese local em memória: \(name), \(count) amostras com sinal.")
}

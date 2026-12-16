import Foundation

// ID3v2.3 com um campo de título inteiramente sintético.
private let testTitle = Data("METADADO_PRIVADO_DE_TESTE".utf8)

private func syntheticTag() -> Data {
    let size = UInt8(testTitle.count + 1)
    var tag = Data("ID3".utf8)
    tag.append(contentsOf: [3, 0, 0, 0, 0, 0, 10 + size])
    tag.append(contentsOf: "TIT2".utf8)
    tag.append(contentsOf: [0, 0, 0, size, 0, 0, 0])
    tag.append(testTitle)
    return tag
}

// MPEG-1 Layer III a 128 kbps, sem CRC ou padding. Sem dados espectrais,
// os dois grânulos de cada quadro representam 1.152 amostras de silêncio.
private func silentFrames(count: Int = 16, stereo: Bool = false, rate: Int = 44_100) -> Data {
    var frame = Data(count: 144 * 128_000 / rate)
    frame[0] = 0xff
    frame[1] = 0xfb
    frame[2] = rate == 44_100 ? 0x90 : 0x94
    frame[3] = stereo ? 0x00 : 0xc0
    var frames = Data(capacity: frame.count * count)
    for _ in 0..<count { frames.append(frame) }
    return frames
}

func syntheticMP3() -> Data {
    syntheticTag() + silentFrames()
}

func runMP3DecoderTests() throws {
    let pcm = try MP3Decoder.decode(syntheticMP3())
    precondition(pcm.count.isMultiple(of: 2) && pcm.count > 16_384)
    precondition(pcm.count <= 16 * 1152 * 2)
    precondition(pcm.range(of: testTitle) == nil)
    precondition(pcm.allSatisfy { $0 == 0 })
    let stereo = try MP3Decoder.decode(silentFrames(stereo: true))
    precondition(stereo == pcm)

    let invalid = [Data(), Data([0xff, 0xfb, 0x90]), Data(count: 4096), syntheticTag(),
                   syntheticMP3().dropLast(1), syntheticMP3().dropLast(200),
                   Data("Resposta inválida".utf8), silentFrames(rate: 48_000)]
    for input in invalid {
        do {
            _ = try MP3Decoder.decode(input)
            preconditionFailure("O decodificador aceitou uma entrada inválida.")
        } catch MP3Decoder.Failure.invalidAudio {}
    }
    precondition(MP3Decoder.maxBytes == 64 * 1024 * 1024)
    let tooMany = MP3Decoder.maxBytes / (1152 * 2) + 16
    do {
        _ = try MP3Decoder.decode(silentFrames(count: tooMany))
        preconditionFailure("O decodificador aceitou mais de 64 MiB de PCM.")
    } catch MP3Decoder.Failure.tooLarge {}
}

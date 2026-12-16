import Foundation

enum PCM {
    static let maxBytes = 24 * 1024 * 1024

    enum Failure: LocalizedError {
        case invalidSamples
        var errorDescription: String? { "O áudio recebido está vazio, incompleto ou excede o limite de 24 MiB." }
    }

    /// A Realtime API entrega amostras PCM16 mono a 24 kHz, já em little-endian.
    /// O cabeçalho permite ao AVAudioPlayer abri-las diretamente na memória.
    static func wav(_ samples: Data) throws -> Data {
        guard !samples.isEmpty, samples.count.isMultiple(of: 2), samples.count <= maxBytes else {
            throw Failure.invalidSamples
        }
        var file = Data(capacity: 44 + samples.count)
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
        }

        file.append(contentsOf: "RIFF".utf8)
        write(UInt32(36 + samples.count))
        file.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))      // Tamanho do bloco de formato PCM
        write(UInt16(1))       // PCM linear
        write(UInt16(1))       // Canal único
        write(UInt32(24_000))  // Amostras por segundo
        write(UInt32(48_000))  // Bytes por segundo
        write(UInt16(2))       // Bytes por quadro
        write(UInt16(16))      // Bits por amostra
        file.append(contentsOf: "data".utf8)
        write(UInt32(samples.count))
        file.append(samples)
        return file
    }
}

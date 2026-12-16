import Foundation

enum PCM {
    static let maxBytes = 24 * 1024 * 1024

    enum Failure: LocalizedError {
        case invalidSamples
        var errorDescription: String? { "O áudio está vazio, incompleto ou excede o limite de tamanho." }
    }

    /// PCM16 mono little-endian. A Realtime API usa 24 kHz.
    static func wav(_ samples: Data, sampleRate: Int = 24_000, maxBytes: Int = PCM.maxBytes) throws -> Data {
        guard samples.count <= maxBytes else { throw Failure.invalidSamples }
        var file = try header(bytes: samples.count, sampleRate: sampleRate)
        file.append(samples)
        return file
    }

    static func header(bytes: Int, sampleRate: Int) throws -> Data {
        guard bytes > 0, bytes.isMultiple(of: 2), bytes <= Int(UInt32.max) - 36,
              (8_000...192_000).contains(sampleRate) else {
            throw Failure.invalidSamples
        }
        var file = Data(capacity: 44)
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
        }

        file.append(contentsOf: "RIFF".utf8)
        write(UInt32(36 + bytes))
        file.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))      // Tamanho do bloco de formato PCM
        write(UInt16(1))       // PCM linear
        write(UInt16(1))       // Canal único
        write(UInt32(sampleRate))
        write(UInt32(sampleRate * 2))
        write(UInt16(2))       // Bytes por quadro
        write(UInt16(16))      // Bits por amostra
        file.append(contentsOf: "data".utf8)
        write(UInt32(bytes))
        return file
    }

    /// Apenas o formato interno de 44 bytes, sem campos de texto ou outros blocos.
    static func checkedRate(_ wav: Data) throws -> Int {
        guard wav.count > 44 else { throw Failure.invalidSamples }
        let rate = wav.withUnsafeBytes { buffer in
            Int(UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: 24, as: UInt32.self)))
        }
        let expected = try header(bytes: wav.count - 44, sampleRate: rate)
        guard wav.prefix(44) == expected else { throw Failure.invalidSamples }
        return rate
    }
}

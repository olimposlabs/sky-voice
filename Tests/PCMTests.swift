import AudioToolbox
import Foundation

func runPCMTests() throws {
    // Valores Int16 -32768, 0, 32767 e 1, em little-endian.
    let samples = Data([0, 128, 0, 0, 255, 127, 1, 0])
    let wav = try PCM.wav(samples)
    precondition(wav.count == 44 + samples.count)
    precondition(wav.prefix(12) == Data("RIFF".utf8) + Data([44, 0, 0, 0]) + Data("WAVE".utf8))
    precondition(wav.dropFirst(36).prefix(8) == Data("data".utf8) + Data([8, 0, 0, 0]))
    try checkInMemoryWAV(wav, samples: samples)

    precondition(PCM.maxBytes == 24 * 1024 * 1024)
    for invalid in [Data(), Data([1, 2, 3]), Data(count: PCM.maxBytes + 2)] {
        do {
            _ = try PCM.wav(invalid)
            preconditionFailure("Amostras inválidas aceitas.")
        } catch PCM.Failure.invalidSamples {}
    }
    let maximum = try PCM.wav(Data(count: PCM.maxBytes))
    precondition(maximum.count == 44 + PCM.maxBytes)
}

// O leitor de arquivos do AudioToolbox recebe bytes da memória. Não criamos
// arquivos, AVAudioPlayer nem uma sessão de saída de áudio.
private func checkInMemoryWAV(_ wav: Data, samples: Data) throws {
    let source = Unmanaged.passRetained(wav as NSData)
    defer { source.release() }
    var handle: AudioFileID?
    let status = AudioFileOpenWithCallbacks(
        source.toOpaque(),
        { context, offset, requested, destination, actual in
            let bytes = Unmanaged<NSData>.fromOpaque(context).takeUnretainedValue()
            guard offset >= 0, offset < bytes.length else {
                actual.pointee = 0
                return noErr
            }
            let count = min(Int(requested), bytes.length - Int(offset))
            bytes.getBytes(destination, range: NSRange(location: Int(offset), length: count))
            actual.pointee = UInt32(count)
            return noErr
        },
        nil,
        { context in
            Int64(Unmanaged<NSData>.fromOpaque(context).takeUnretainedValue().length)
        },
        nil, 0, &handle
    )
    guard status == noErr, let handle else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    defer { AudioFileClose(handle) }
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout.size(ofValue: format))
    let info = AudioFileGetProperty(handle, kAudioFilePropertyDataFormat, &size, &format)
    precondition(info == noErr && format.mFormatID == kAudioFormatLinearPCM)
    precondition(format.mSampleRate == 24_000 && format.mChannelsPerFrame == 1)
    precondition(format.mBitsPerChannel == 16 && format.mBytesPerFrame == 2)
    precondition(format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0)
    precondition(format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0)
    var count = UInt32(samples.count)
    var decoded = Data(count: samples.count)
    let read = decoded.withUnsafeMutableBytes { buffer in
        AudioFileReadBytes(handle, false, 0, &count, buffer.baseAddress!)
    }
    precondition(read == noErr && count == samples.count && decoded == samples)
}

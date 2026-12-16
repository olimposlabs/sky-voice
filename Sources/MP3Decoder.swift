import AudioToolbox
import Foundation

/// Só as amostras PCM16 mono a 44,1 kHz seguem para o WAV. Os blocos ID3
/// e os demais dados do contêiner MP3 não são copiados para a saída.
enum MP3Decoder {
    static let maxBytes = 64 * 1024 * 1024

    enum Failure: LocalizedError {
        case invalidAudio, tooLarge

        var errorDescription: String? {
            switch self {
            case .invalidAudio: return "Não foi possível decodificar o áudio MP3 da ElevenLabs."
            case .tooLarge: return "O áudio de um trecho ultrapassou 64 MiB após a decodificação."
            }
        }
    }

    static func decode(_ mp3: Data) throws -> Data {
        try withValidatedFile(mp3, decodeFile)
    }

    static func validate(_ mp3: Data) throws {
        try withValidatedFile(mp3) { _ in }
    }

    private static func withValidatedFile<T>(_ mp3: Data, _ use: (AudioFileID) throws -> T) throws -> T {
        try Task.checkCancellation()
        guard !mp3.isEmpty else { throw Failure.invalidAudio }
        let source = Unmanaged.passRetained(mp3 as NSData)
        defer { source.release() }
        var file: AudioFileID?
        let opened = AudioFileOpenWithCallbacks(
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
            { Int64(Unmanaged<NSData>.fromOpaque($0).takeUnretainedValue().length) },
            nil, kAudioFileMP3Type, &file
        )
        guard opened == noErr, let file else { throw Failure.invalidAudio }
        defer { AudioFileClose(file) }

        var input = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: input))
        guard AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &size, &input) == noErr,
              input.mFormatID == kAudioFormatMPEGLayer3, input.mSampleRate == 44_100,
              (1...2).contains(input.mChannelsPerFrame) else { throw Failure.invalidAudio }
        try validatePackets(file)
        return try use(file)
    }

    private static func decodeFile(_ file: AudioFileID) throws -> Data {
        // A função Wrap mantém o arquivo sob responsabilidade do chamador.
        var stream: ExtAudioFileRef?
        guard ExtAudioFileWrapAudioFileID(file, false, &stream) == noErr, let stream
        else { throw Failure.invalidAudio }
        defer { ExtAudioFileDispose(stream) }
        var output = AudioStreamBasicDescription(
            mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
            mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        )
        guard ExtAudioFileSetProperty(stream, kExtAudioFileProperty_ClientDataFormat,
                                      UInt32(MemoryLayout.size(ofValue: output)), &output) == noErr
        else { throw Failure.invalidAudio }
        return try samples(from: stream)
    }

    // O codec pode tratar um último quadro truncado como fim normal do áudio.
    // Em MP3 os pacotes ocupam bytes contíguos. Comparamos a soma dos pacotes
    // completos ao tamanho da região de áudio, já descontadas as tags ID3.
    private static func validatePackets(_ file: AudioFileID) throws {
        func count(_ property: AudioFilePropertyID) throws -> Int64 {
            var value: UInt64 = 0
            var size = UInt32(MemoryLayout.size(ofValue: value))
            guard AudioFileGetProperty(file, property, &size, &value) == noErr,
                  value > 0, let result = Int64(exactly: value) else { throw Failure.invalidAudio }
            return result
        }
        let packets = try count(kAudioFilePropertyAudioDataPacketCount)
        let bytes = try count(kAudioFilePropertyAudioDataByteCount)
        var region = AudioPacketRangeByteCountTranslation(mPacket: 0, mPacketCount: packets,
                                                           mByteCountUpperBound: 0)
        var size = UInt32(MemoryLayout.size(ofValue: region))
        guard AudioFileGetProperty(file, kAudioFilePropertyPacketRangeByteCountUpperBound, &size, &region) == noErr,
              region.mByteCountUpperBound == bytes else { throw Failure.invalidAudio }
    }

    private static func samples(from stream: ExtAudioFileRef) throws -> Data {
        var pcm = Data()
        var block = Data(count: 16_384)
        try block.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            while true {
                try Task.checkCancellation()
                var frames = UInt32(bytes.count / 2)
                let buffer = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count),
                                         mData: bytes.baseAddress)
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
                guard ExtAudioFileRead(stream, &frames, &list) == noErr else { throw Failure.invalidAudio }
                if frames == 0 { break }
                let count = Int(frames) * 2
                guard count <= bytes.count, count == list.mBuffers.mDataByteSize else { throw Failure.invalidAudio }
                guard count <= maxBytes - pcm.count else { throw Failure.tooLarge }
                pcm.append(contentsOf: bytes.prefix(count))
            }
        }
        guard !pcm.isEmpty else { throw Failure.invalidAudio }
        return pcm
    }
}

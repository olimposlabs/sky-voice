import AVFoundation
import Foundation

// Use erros para permitir a limpeza da pasta de teste mesmo ao falhar uma verificação.
private func archiveCheck(_ condition: Bool, line: Int = #line) throws {
    guard condition else {
        throw NSError(domain: "AudioArchiveTests", code: line, userInfo: [
            NSLocalizedDescriptionKey: "Falha no teste do arquivo de áudio, linha \(line)."
        ])
    }
}

private final class ArchiveIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var attempts = 0
    var count: Int { lock.withLock { attempts } }

    func next(repeating id: UUID, times: Int, then fresh: UUID) -> UUID {
        lock.withLock {
            attempts += 1
            return attempts <= times ? id : fresh
        }
    }
}

private func checkArchiveWAV(_ wav: Data, rate: Int, samples: Data) throws {
    try archiveCheck(wav.count == 44 + samples.count)
    func uint32(_ offset: Int) -> Int {
        wav[offset..<(offset + 4)].reversed().reduce(0) { ($0 << 8) | Int($1) }
    }
    try archiveCheck(wav[0..<4] == Data("RIFF".utf8) && uint32(4) == wav.count - 8)
    try archiveCheck(wav[8..<16] == Data("WAVEfmt ".utf8) && uint32(16) == 16)
    try archiveCheck(wav[20..<24] == Data([1, 0, 1, 0])) // PCM linear, mono
    try archiveCheck(uint32(24) == rate && uint32(28) == rate * 2)
    try archiveCheck(wav[32..<36] == Data([2, 0, 16, 0])) // Dois bytes, 16 bits
    try archiveCheck(wav[36..<40] == Data("data".utf8) && uint32(40) == samples.count)
    try archiveCheck(wav.dropFirst(44) == samples)
}

func runAudioArchiveTests() async throws {
    let files = FileManager.default
    let directory = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
        .appendingPathComponent(".build/AudioArchiveTests-\(UUID().uuidString)", isDirectory: true)
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: directory) }

    // Inclui os arquivos ocultos. Uma falha não deve alterar gravações nem deixar temporários.
    var saved: [String: Data] = [:]
    func checkDirectory() throws {
        let names = try files.contentsOfDirectory(atPath: directory.path)
        try archiveCheck(Set(names) == Set(saved.keys))
        for (name, data) in saved {
            let url = directory.appendingPathComponent(name)
            let attributes = try files.attributesOfItem(atPath: url.path)
            try archiveCheck(attributes[.type] as? FileAttributeType == .typeRegular)
            try archiveCheck((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
            try archiveCheck(Data(contentsOf: url) == data)
        }
    }
    func verify(_ url: URL, id: UUID, rate: Int, samples: Data) throws {
        let name = "Sky Voice - \(id.uuidString).wav"
        try archiveCheck(url.standardizedFileURL == directory.appendingPathComponent(name).standardizedFileURL)
        try archiveCheck(saved[name] == nil)
        let data = try Data(contentsOf: url)
        try checkArchiveWAV(data, rate: rate, samples: samples)
        // Confira também se o leitor de arquivos do macOS consegue abrir e ler tudo.
        let file = try AVAudioFile(forReading: url)
        try archiveCheck(file.fileFormat.sampleRate == Double(rate) && file.fileFormat.channelCount == 1)
        try archiveCheck(file.length == samples.count / 2)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                      frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        try archiveCheck(buffer.frameLength == file.length)
        saved[name] = data
        try checkDirectory()
    }
    func reject(_ archive: AudioArchive, _ recording: Recording, cancelled: Bool = false) async throws {
        let operation = Task {
            if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
            return try await archive.save(recording)
        }
        if case .success = await operation.result { try archiveCheck(false) }
        try checkDirectory()
    }

    let localID = UUID()
    let localSamples = Data([0, 128, 255, 127, 0, 0])
    let localWAV = try PCM.wav(localSamples, sampleRate: 22_050)
    let local = Recording(source: .local, parts: [localWAV])
    let localURL = try await AudioArchive(directory: directory, nextID: { localID }).save(local)
    try verify(localURL, id: localID, rate: 22_050, samples: localSamples)

    // Sete colisões seguidas devem preservar o arquivo local e permitir a oitava tentativa.
    let openID = UUID()
    let ids = ArchiveIDs()
    let retry = AudioArchive(directory: directory) { ids.next(repeating: localID, times: 7, then: openID) }
    let first = Data([1, 0, 2, 0])
    let last = Data([15, 0, 25, 0, 0, 128])
    let firstWAV = try PCM.wav(first)
    let openAI = Recording(source: .openAI, parts: [firstWAV, try PCM.wav(last)])
    let openURL = try await retry.save(openAI)
    try archiveCheck(ids.count == 8)
    try verify(openURL, id: openID, rate: 24_000, samples: first + last)

    let elevenID = UUID()
    let mp3 = syntheticMP3()
    let tag = Data("METADADO_PRIVADO_DE_TESTE".utf8)
    try archiveCheck(mp3.range(of: tag) != nil)
    let pcm = try MP3Decoder.decode(mp3)
    let eleven = Recording(source: .elevenLabs, parts: [mp3, mp3])
    let elevenURL = try await AudioArchive(directory: directory, nextID: { elevenID }).save(eleven)
    try verify(elevenURL, id: elevenID, rate: 44_100, samples: pcm + pcm)
    try archiveCheck(Data(contentsOf: elevenURL).range(of: tag) == nil)

    let exhaustedIDs = ArchiveIDs()
    let exhausted = AudioArchive(directory: directory) {
        exhaustedIDs.next(repeating: localID, times: 8, then: UUID())
    }
    try await reject(exhausted, openAI)
    try archiveCheck(exhaustedIDs.count == 8)
    try await reject(AudioArchive(directory: localURL), openAI)

    let archive = AudioArchive(directory: directory)
    for source in [Recording.Source.local, .openAI, .elevenLabs] {
        try await reject(archive, Recording(source: source, parts: []))
        try await reject(archive, Recording(source: source, parts: [Data()]))
    }
    let bad = Data([0xff, 0, 0xff])
    try await reject(archive, Recording(source: .local, parts: [bad]))
    try await reject(archive, Recording(source: .openAI, parts: [firstWAV, bad]))
    try await reject(archive, Recording(source: .openAI, parts: [firstWAV, localWAV]))
    try await reject(archive, Recording(source: .elevenLabs, parts: [mp3, bad]))
    for recording in [local, openAI, eleven] {
        try await reject(archive, recording, cancelled: true)
    }

    // Interrompa com o temporário já escrito e um nome livre, antes de renomear.
    let interrupted = AudioArchive(directory: directory) {
        withUnsafeCurrentTask { $0?.cancel() }
        return UUID()
    }
    let lateCancel = Task { try await interrupted.save(openAI) }
    do {
        _ = try await lateCancel.value
        try archiveCheck(false)
    } catch is CancellationError {
        try checkDirectory()
    }
}

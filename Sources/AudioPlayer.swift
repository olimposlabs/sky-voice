import AVFoundation

extension LocalSpeech: LocalReading {}

@MainActor
final class AudioPlayer: NSObject, AudioPlaying, AVAudioPlayerDelegate {
    private enum PlaybackError: Error { case invalidAudio }
    private var player: AVAudioPlayer?
    private var completion: ((Bool) -> Void)?
    var currentTime: TimeInterval { player?.currentTime ?? 0 }

    func prepare(_ data: Data, speed: Double, onFinish: @escaping (Bool) -> Void) throws {
        stop()
        guard (0.5...2.0).contains(speed) else { throw PlaybackError.invalidAudio }
        // Sem uma dica fixa de formato, o macOS reconhece o WAV ou MP3 pelos dados.
        let next = try AVAudioPlayer(data: data)
        if speed != 1 {
            next.enableRate = true
            next.rate = Float(speed)
        }
        guard next.prepareToPlay() else { throw PlaybackError.invalidAudio }
        next.delegate = self
        player = next
        completion = onFinish
    }

    func play() -> Bool { player?.play() == true }
    func pause() { player?.pause() }

    func stop() {
        player?.delegate = nil
        player?.stop()
        player = nil
        completion = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        complete(player, success: flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        complete(player, success: false)
    }

    private nonisolated func complete(_ sender: AVAudioPlayer, success: Bool) {
        Task { @MainActor [weak self, weak sender] in
            guard let self, let sender, self.player === sender else { return }
            let callback = self.completion
            self.stop()
            callback?(success)
        }
    }
}

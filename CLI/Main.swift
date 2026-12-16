import Darwin
import Dispatch

@main
enum SkyVoiceCommand {
    @MainActor static func main() async {
        signal(SIGPIPE, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        let command = SkyVoiceCLI(openAI: OpenAISpeech(transport: LiveRealtimeSocket.open),
                                  elevenLabs: ElevenLabsSpeech(transport: SpeechHTTP.ephemeral))
        let arguments = Array(CommandLine.arguments.dropFirst())
        let job = Task { await command.run(arguments) }
        interrupt.setEventHandler { job.cancel() }
        interrupt.resume()
        let code = await job.value
        withExtendedLifetime(interrupt) { exit(code) }
    }
}

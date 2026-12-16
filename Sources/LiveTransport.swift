import Foundation

// Este arquivo não é compilado no executável de testes.
private func ephemeralSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.timeoutIntervalForResource = 120
    return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
}

// Impede o encaminhamento de texto e cabeçalhos de autenticação a outro destino.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

extension SpeechHTTP {
    static let ephemeral: Transport = { request in
        let session = ephemeralSession()
        defer { session.invalidateAndCancel() }
        let (body, response) = try await session.bytes(for: request)
        return (try await collectBody(body, response: response), response)
    }
}

final class LiveRealtimeSocket: RealtimeSocket {
    static let open: OpenAISpeech.Transport = { LiveRealtimeSocket($0) }

    private let session: URLSession
    private let task: URLSessionWebSocketTask

    private init(_ request: URLRequest) {
        session = ephemeralSession()
        task = session.webSocketTask(with: request)
        task.maximumMessageSize = OpenAISpeech.maxEventBytes
        task.resume()
    }

    func send(_ message: String) async throws {
        try Task.checkCancellation()
        try await task.send(.string(message))
    }

    func receive() async throws -> Data {
        do {
            switch try await task.receive() {
            case .string(let message): return Data(message.utf8)
            case .data(let data): return data
            @unknown default: throw OpenAISpeech.Failure.invalidResponse
            }
        } catch {
            try Task.checkCancellation()
            switch (task.response as? HTTPURLResponse)?.statusCode {
            case 401: throw OpenAISpeech.Failure.invalidKey
            case 403, 404: throw OpenAISpeech.Failure.access
            case 429: throw OpenAISpeech.Failure.limit
            default: throw error
            }
        }
    }

    func close() {
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }
}

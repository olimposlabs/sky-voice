import Foundation

/// Apenas erros locais, com texto controlado pelo app, chegam à interface.
protocol SpeechFailure: LocalizedError {}

enum SpeechCredentials {
    static let maxKeyBytes = 4096

    static func token(_ key: String) -> String? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxKeyBytes).contains(trimmed.utf8.count),
              trimmed.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return trimmed
    }
}

enum SpeechText {
    static let maxInputBytes = 1024 * 1024
    private static let keyPattern = try! NSRegularExpression(
        pattern: #"(?i)(?<![A-Za-z0-9])sk[-_][A-Za-z0-9_-]{24,}"#
    )

    enum Failure: SpeechFailure {
        case tooLong, containsKey

        var errorDescription: String? {
            switch self {
            case .tooLong: return "O texto excede 1 MiB em UTF-8. Divida a leitura."
            case .containsKey: return "O texto parece conter uma chave de API. Remova a chave antes de ler."
            }
        }
    }

    static func problem(in text: String, key: String? = nil) -> Failure? {
        guard text.utf8.count <= maxInputBytes else { return .tooLong }
        if let key = key.flatMap(SpeechCredentials.token), text.range(of: key, options: .literal) != nil {
            return .containsKey
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return keyPattern.firstMatch(in: text, range: range) == nil ? nil : .containsKey
    }
}

enum SpeechHTTP {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    static let maxAudioBytes = 16 * 1024 * 1024
    static let maxErrorBytes = 64 * 1024

    private enum BodyError: Error { case tooLarge }

    static func post(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    // Limita a recepção antes de acumular o corpo. Para um erro HTTP grande,
    // o código de status é suficiente e o corpo pode ser descartado.
    static func collectBody<Bytes: AsyncSequence>(_ body: Bytes, response: URLResponse) async throws -> Data
    where Bytes.Element == UInt8 {
        guard let http = response as? HTTPURLResponse else { return Data() }
        let success = http.statusCode == 200
        if success && !isMP3(http) { return Data() }
        let limit = success ? maxAudioBytes : maxErrorBytes
        if http.expectedContentLength > Int64(limit) {
            if success { throw BodyError.tooLarge }
            return Data()
        }
        var data = Data()
        for try await byte in body {
            if data.count.isMultiple(of: 8192) { try Task.checkCancellation() }
            if data.count == limit {
                if success { throw BodyError.tooLarge }
                return Data()
            }
            data.append(byte)
        }
        return data
    }

    private static func isMP3(_ reply: HTTPURLResponse) -> Bool {
        ["audio/mpeg", "audio/mp3", "application/octet-stream"].contains(reply.mimeType?.lowercased() ?? "")
    }

    static func mp3<Failure: SpeechFailure>(
        _ request: URLRequest, transport: Transport,
        connection: Failure, invalidAudio: Failure,
        httpError: (Int, Data) -> Failure
    ) async throws -> Data {
        let result: (Data, URLResponse)
        do {
            try Task.checkCancellation()
            result = try await transport(request)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            if error is BodyError { throw invalidAudio }
            // A descrição de um erro de rede pode conter dados da solicitação.
            throw connection
        }
        try Task.checkCancellation()
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else { throw invalidAudio }
        guard http.url == request.url else { throw connection }
        guard http.statusCode == 200 else {
            throw httpError(http.statusCode, data.count <= maxErrorBytes ? data : Data())
        }
        guard !data.isEmpty, data.count <= maxAudioBytes, isMP3(http) else { throw invalidAudio }
        return data
    }
}

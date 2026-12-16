import Foundation

/// Apenas erros locais, com texto controlado pelo app, chegam à interface.
protocol SpeechFailure: LocalizedError {}

enum SpeechCredentials {
    static func token(_ key: String) -> String? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.utf8.allSatisfy { (33...126).contains($0) } ? trimmed : nil
    }
}

enum SpeechHTTP {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static func post(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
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
            // A descrição de um erro de rede pode conter dados da solicitação.
            throw connection
        }
        try Task.checkCancellation()
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else { throw invalidAudio }
        guard http.statusCode == 200 else { throw httpError(http.statusCode, data) }
        let mime = http.mimeType?.lowercased() ?? ""
        guard !data.isEmpty, ["audio/mpeg", "audio/mp3", "application/octet-stream"].contains(mime)
        else { throw invalidAudio }
        return data
    }
}

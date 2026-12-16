import Foundation

enum SpeechChunks {
    static let byteLimit = 1800
    enum SplitError: LocalizedError {
        case characterTooLong

        var errorDescription: String? {
            "Um caractere ultrapassa o limite de um trecho. Remova-o ou use uma voz local."
        }
    }

    /// Índices UTF-16 no texto original. Só omite espaços e quebras nas bordas.
    static func split(_ text: String, limit: Int = byteLimit) throws -> [NSRange] {
        var ranges: [NSRange] = []
        var start = text.startIndex
        while start < text.endIndex {
            if text[start].isWhitespace {
                start = text.index(after: start)
                continue
            }

            var cursor = start
            var contentEnd = start
            var naturalBreak: String.Index?
            var wordBreak: String.Index?
            var endsSentence = false

            while cursor < text.endIndex {
                let character = text[cursor]
                let next = text.index(after: cursor)
                if character.isWhitespace {
                    wordBreak = contentEnd
                    if character.isNewline || endsSentence {
                        naturalBreak = contentEnd
                    }
                } else {
                    // Conte espaços internos e avance por caracteres inteiros, inclusive emojis.
                    guard text.utf8.distance(from: start, to: next) <= limit else { break }
                    contentEnd = next
                    if !"”’»\"')]}".contains(character) {
                        endsSentence = ".!?…".contains(character)
                    }
                }
                cursor = next
            }

            guard contentEnd > start else { throw SplitError.characterTooLong }
            let end = cursor == text.endIndex ? contentEnd : (naturalBreak ?? wordBreak ?? contentEnd)
            ranges.append(NSRange(start..<end, in: text))
            start = end
        }
        return ranges
    }
}

import Foundation

enum ReadingCheck {
    static func matches(_ original: String, _ transcript: String) -> Bool {
        let expected = tokens(original)
        return !expected.isEmpty && expected == tokens(transcript)
    }

    private static func tokens(_ text: String) -> [String] {
        let characters = Array(text.lowercased().precomposedStringWithCanonicalMapping)
        var result: [String] = []
        var word = ""
        var hasContent = false

        for (index, character) in characters.enumerated() {
            if character.isLetter || character.isNumber {
                word.append(character)
                hasContent = true
                continue
            }
            if !word.isEmpty {
                result.append(word)
                word = ""
            }

            // Preserve o valor escrito sem converter números nem presumir uma localidade.
            let suffix = characters[(index + 1)...]
            if character.isCurrencySymbol || "%％‰‱°×÷±=≤≥".contains(character) {
                result.append(String(character))
            } else if ".,:/".contains(character), suffix.first?.isNumber == true {
                let previous = index > 0 ? characters[index - 1] : nil
                if previous?.isNumber == true || (".,".contains(character) && previous?.isLetter != true) {
                    result.append(String(character))
                }
            } else if "-−–—－+＋<>".contains(character) {
                // Diferencie um sinal antes de um valor de um marcador de lista ou travessão.
                let value = suffix.drop { $0.isWhitespace || "*_`".contains($0) }
                if let next = value.first, next.isNumber || next.isCurrencySymbol || value.starts(with: "r$") {
                    result.append("-−–—－".contains(character) ? "-" : String(character))
                }
            }
        }
        if !word.isEmpty { result.append(word) }
        return hasContent ? result : []
    }
}

import Foundation

func runSpeechChunksTests() throws {
    func check(_ text: String, limit: Int, expected: [String]) throws {
        let ranges = try SpeechChunks.split(text, limit: limit)
        let chunks = ranges.map { (text as NSString).substring(with: $0) }
        precondition(chunks == expected)
        precondition(chunks.allSatisfy { $0.utf8.count <= limit })
    }

    try check("", limit: 10, expected: [])
    try check("  \n\r\n\t ", limit: 2, expected: [])
    try check("  Olá,   você!   ", limit: 15, expected: ["Olá,   você!"])
    try check("Um. Dois e três", limit: 12, expected: ["Um.", "Dois e três"])
    try check("“Oi!” Tudo bem?", limit: 14, expected: ["“Oi!”", "Tudo bem?"])
    try check("Ler\r\neste texto", limit: 10, expected: ["Ler", "este texto"])
    try check("um dois três", limit: 8, expected: ["um dois", "três"])
    try check("café", limit: 4, expected: ["caf", "é"])
    try check("a\u{301}b", limit: 3, expected: ["a\u{301}", "b"])

    let astronaut = "👩🏽‍🚀"
    let text = " \(astronaut) \tSim!"
    let ranges = try SpeechChunks.split(text, limit: astronaut.utf8.count)
    precondition(ranges == [
        NSRange(location: 1, length: astronaut.utf16.count),
        NSRange(location: 3 + astronaut.utf16.count, length: 4)
    ])
    do {
        _ = try SpeechChunks.split("A \(astronaut)", limit: astronaut.utf8.count - 1)
        preconditionFailure("O limite não permite esse emoji.")
    } catch SpeechChunks.SplitError.characterTooLong {}

    let longText = String(repeating: "á", count: 1801)
    let parts = try SpeechChunks.split(longText)
    precondition(parts == [
        NSRange(location: 0, length: 900),
        NSRange(location: 900, length: 900),
        NSRange(location: 1800, length: 1)
    ])
}

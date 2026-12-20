import Foundation

/// Trennt eine Anzahl vom Namen: „3 Milch", „3x Milch", „Milch 3" und „drei Milch" ergeben (3, „Milch").
/// Gebraucht wird das im Suchfeld und später für Artikel, die Home Assistant als Text liefert.
nonisolated enum QuantityParser {
    static let maximum = 99

    struct Result: Equatable {
        /// nil, wenn keine Anzahl genannt wurde.
        var quantity: Int?
        var name: String
    }

    private static let numberWords: [String: Int] = [
        "ein": 1, "eine": 1, "einen": 1, "eins": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "funf": 5,
        "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12, "zwolf": 12,
    ]

    static func parse(_ text: String) -> Result {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 2 else {
            return Result(quantity: nil, name: words.first ?? "")
        }
        if let quantity = number(words[0], allowWords: true) {
            return Result(quantity: quantity, name: words.dropFirst().joined(separator: " "))
        }
        // Am Ende nur Ziffern: „Müllsäcke 60 l" endet nicht auf eine Zahl, „Milch 3" schon.
        if let last = words.last, let quantity = number(last, allowWords: false) {
            return Result(quantity: quantity, name: words.dropLast().joined(separator: " "))
        }
        return Result(quantity: nil, name: words.joined(separator: " "))
    }

    /// „3", „3x", „3×" oder (vorn) ein Zahlwort bis zwölf.
    private static func number(_ word: String, allowWords: Bool) -> Int? {
        let lowered = word.lowercased()
        if allowWords, let value = numberWords[lowered] { return value }
        var digits = Substring(lowered)
        if digits.hasSuffix("x") || digits.hasSuffix("×") { digits = digits.dropLast() }
        guard !digits.isEmpty, digits.allSatisfy(\.isASCII), let value = Int(digits), (1...maximum).contains(value) else {
            return nil
        }
        return value
    }
}

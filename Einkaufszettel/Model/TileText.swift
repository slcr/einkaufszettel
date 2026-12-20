import Foundation

/// Zeilenumbruch für die schmalen Kacheln im Hinzufügen-Raster. Die automatische Silbentrennung des
/// Systems trennt deutsche Komposita irgendwo („Toilettenpapi-er"); hier entscheidet die Markierung:
/// umbrochen wird nur an Leerzeichen und an mit „|" markierten Wortfugen.
nonisolated enum TileText {
    /// Schreibweisen des Namens, die beste zuerst: einzeilig, dann zweizeilig an einem Leerzeichen,
    /// dann zweizeilig an einer Wortfuge; jeweils die späteste Stelle zuerst. Die Kachel nimmt die
    /// erste, die in ihre Breite passt.
    static func candidates(markup: String) -> [String] {
        let characters = Array(markup)
        var atSpaces: [String] = []
        var atJoints: [String] = []
        for index in characters.indices.reversed() {
            let left = String(characters[..<index]).replacingOccurrences(of: "|", with: "")
            let right = String(characters[(index + 1)...]).replacingOccurrences(of: "|", with: "")
            guard !left.isEmpty, !right.isEmpty else { continue }
            switch characters[index] {
            case " ":
                atSpaces.append(left + "\n" + right)
            case "|":
                // Nach „-" oder „/" steht schon ein Trennzeichen.
                let needsHyphen = left.last?.isLetter ?? false
                atJoints.append(left + (needsHyphen ? "-" : "") + "\n" + right)
            default:
                continue
            }
        }
        return [plain(markup)] + atSpaces + atJoints
    }

    /// Die Schreibweise mit der kürzesten längsten Zeile: der Notnagel, wenn keine passt
    /// (wird dann verkleinert dargestellt).
    static func mostCompact(markup: String) -> String {
        candidates(markup: markup).min { longestLine($0) < longestLine($1) } ?? plain(markup)
    }

    static func plain(_ markup: String) -> String {
        markup.replacingOccurrences(of: "|", with: "")
    }

    private static func longestLine(_ text: String) -> Int {
        text.split(separator: "\n").map(\.count).max() ?? 0
    }
}

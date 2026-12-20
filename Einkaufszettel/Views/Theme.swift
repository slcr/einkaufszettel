import SwiftUI

/// Farben und Maße der App. Es gibt nur den hellen Look.
enum Theme {
    /// Heller, leicht warmer Hintergrund.
    static let background = Color(red: 0.969, green: 0.957, blue: 0.937)
    static let card = Color.white
    /// Das Blau der Tüte. Im Widget ausdrücklich nötig: dort ist `Color.accentColor` das Systemblau.
    static let accent = Color("AccentColor")
    static let hairline = Color.black.opacity(0.08)
    static let cardRadius: CGFloat = 16
    /// Preise und Hinweise der Angebote: ein warmes Rot wie auf den Preisschildern im Laden.
    static let offer = Color(red: 0.80, green: 0.22, blue: 0.12)

    /// Farbe der Buchstaben-Kachel je Kategorie, solange ein Artikel kein Icon hat.
    static func tint(forCategory id: String) -> Color {
        switch id {
        case "obst-gemuese": Color(red: 0.24, green: 0.62, blue: 0.30)
        case "brot": Color(red: 0.71, green: 0.47, blue: 0.20)
        case "kuehlregal": Color(red: 0.16, green: 0.56, blue: 0.82)
        case "fleisch-fisch-veggie": Color(red: 0.82, green: 0.36, blue: 0.36)
        case "fruehstueck": Color(red: 0.86, green: 0.58, blue: 0.10)
        case "vorrat": Color(red: 0.58, green: 0.47, blue: 0.36)
        case "tiefkuehl": Color(red: 0.20, green: 0.66, blue: 0.74)
        case "getraenke": Color(red: 0.36, green: 0.40, blue: 0.82)
        case "suesses": Color(red: 0.86, green: 0.36, blue: 0.60)
        case "haushalt": Color(red: 0.30, green: 0.55, blue: 0.56)
        case "drogerie": Color(red: 0.58, green: 0.40, blue: 0.78)
        default: Color(red: 0.50, green: 0.52, blue: 0.56)
        }
    }
}

/// Gibt beim Drücken sofort nach, statt erst beim Loslassen zu reagieren.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

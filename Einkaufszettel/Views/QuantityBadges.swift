import SwiftUI

// Die Zeichen für die Anzahl eines Artikels, überall gleich: im Hinzufügen-Sheet und beim Bearbeiten.

/// Plus, solange der Artikel nicht auf der Liste steht, sonst seine Anzahl.
struct CountBadge: View {
    /// Klein auf der Kachel, groß in den Zeilen der Listen und im Edit-Sheet.
    enum Size {
        case small
        case large

        var diameter: CGFloat {
            switch self {
            case .small: 22
            case .large: 30
            }
        }

        var font: Font {
            switch self {
            case .small: .caption.weight(.bold)
            case .large: .subheadline.weight(.bold)
            }
        }
    }

    let count: Int
    var size = Size.small

    var body: some View {
        Group {
            if count > 0 {
                Text(verbatim: "\(count)")
                    .font(size.font)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(.white)
                    .frame(minWidth: size.diameter, minHeight: size.diameter)
                    .background(Color.accentColor, in: .capsule)
            } else {
                Image(systemName: "plus")
                    .font(size.font)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: size.diameter, height: size.diameter)
                    .background(Color.accentColor.opacity(0.12), in: .circle)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Das Minus neben der Anzahl. Grau, auf getöntem Grund besser weiß.
struct MinusBadge: View {
    var size = CountBadge.Size.small
    var fill = Color.black.opacity(0.06)

    var body: some View {
        Image(systemName: "minus")
            .font(size.font)
            .foregroundStyle(.secondary)
            .frame(width: size.diameter, height: size.diameter)
            .background(fill, in: .circle)
            .accessibilityHidden(true)
    }
}

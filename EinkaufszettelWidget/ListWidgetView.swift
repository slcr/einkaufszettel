import AppIntents
import SwiftUI
import WidgetKit

/// Name der Liste, darunter die Artikel: klein in einer Spalte, sonst in zweien.
/// Eine Zeile antippen hakt ab, die Kopfzeile und alles Freie öffnen die Liste in der App.
struct ListWidgetView: View {
    let entry: ListEntry

    @Environment(\.widgetFamily) private var family
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 26

    private var columns: Int { family == .systemSmall ? 1 : 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let listID = entry.listID {
                Button(intent: OpenListIntent(listID: listID)) { header }
                    .buttonStyle(.plain)
            } else {
                header
            }
            if entry.rows.isEmpty {
                empty
            } else {
                GeometryReader { area in
                    rows(perColumn: max(1, Int(area.size.height / rowHeight)))
                }
            }
        }
        // Die App kennt nur den hellen Look; ohne das würde der Text im Dunkelmodus weiß auf hell.
        .environment(\.colorScheme, .light)
        .widgetURL(entry.listID.flatMap { URL(string: "einkaufszettel://liste/\($0)") })
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(entry.listName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .widgetAccentable()
            Spacer(minLength: 4)
            if entry.openCount > 0 {
                Text(verbatim: "\(entry.openCount)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(entry.openCount) offen")
            }
        }
        .contentShape(.rect)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "basket")
                .font(.title2)
            Text("Nichts auf dem Zettel")
                .font(.footnote)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Spalte für Spalte von oben nach unten gefüllt; was nicht passt, zeigt die Zahl oben an.
    private func rows(perColumn: Int) -> some View {
        let visible = Array(entry.rows.prefix(perColumn * columns))
        return HStack(alignment: .top, spacing: 10) {
            ForEach(0..<columns, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(visible.dropFirst(column * perColumn).prefix(perColumn)) { row in
                        RowButton(row: row, showsIcon: family != .systemSmall)
                            .frame(height: rowHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

private struct RowButton: View {
    let row: ListEntry.Row
    let showsIcon: Bool

    var body: some View {
        Button(intent: ToggleItemIntent(itemID: row.id)) {
            HStack(spacing: 5) {
                Image(systemName: row.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline)
                    .foregroundStyle(row.isDone ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.accent.opacity(0.55)))
                if showsIcon {
                    ItemIcon(name: row.name, catalogID: row.catalogID, categoryID: row.categoryID,
                             custom: row.icon, size: 22)
                        .saturation(row.isDone ? 0 : 1)
                        .opacity(row.isDone ? 0.4 : 1)
                }
                // Lange Namen erst kleiner, dann gekürzt. `minimumScaleFactor` kürzt Namen mit
                // Bindestrich („Brotdosen-Snacks"), statt sie zu verkleinern.
                ViewThatFits(in: .horizontal) {
                    name(.subheadline)
                    name(.footnote)
                    name(.caption)
                }
                Spacer(minLength: 0)
                if row.quantity > 1 {
                    Text(verbatim: "\(row.quantity)×")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(row.isDone ? .secondary : .primary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(row.isDone ? "abgehakt" : "offen")
    }

    private func name(_ font: Font) -> some View {
        Text(row.name)
            .font(font.weight(.medium))
            .lineLimit(1)
            .strikethrough(row.isDone)
            .foregroundStyle(row.isDone ? .secondary : .primary)
    }
}

#Preview(as: .systemMedium) {
    ListWidget()
} timeline: {
    ListEntry.sample
}

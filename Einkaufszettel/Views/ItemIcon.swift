import ImageIO
import SwiftUI
import WidgetKit

/// Das Bild eines Artikels: das Icon aus dem Asset-Katalog (`Icons/<Katalog-ID>`), bei
/// Freitext-Artikeln das selbst gewählte Bild (`CustomIcon`), sonst eine Kachel mit dem
/// Anfangsbuchstaben in der Farbe der Kategorie.
struct ItemIcon: View {
    let name: String
    let catalogID: String?
    let categoryID: String
    var custom: CustomIcon?
    var size: CGFloat = 44

    /// Das Katalog-Icon, das zu zeigen ist: das eigene des Artikels oder das gewählte.
    private var iconID: String? {
        if let catalogID, IconLibrary.hasIcon(catalogID) { return catalogID }
        if case .catalog(let id) = custom, IconLibrary.hasIcon(id) { return id }
        return nil
    }

    private var photo: CGImage? {
        guard catalogID == nil, case .photo(let data) = custom else { return nil }
        return PhotoCache.image(for: data)
    }

    var body: some View {
        if let image = iconID.map({ Image("Icons/\($0)") }) ?? photo.map({ Image(decorative: $0, scale: 1) }) {
            image
                .resizable()
                // Im getönten Home-Bildschirm färbt das System Widget-Bilder sonst zu einer Fläche ein.
                .widgetAccentedRenderingMode(.fullColor)
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            let tint = Theme.tint(forCategory: categoryID)
            // Etwas kleiner als der Rahmen: die Fotos füllen ihn auch nicht ganz, so wirken beide gleich groß.
            let tile = size * 0.82
            RoundedRectangle(cornerRadius: tile * 0.28, style: .continuous)
                .fill(tint.opacity(0.15))
                .frame(width: tile, height: tile)
                .overlay {
                    Text(name.prefix(1).uppercased())
                        .font(.system(size: tile * 0.46, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                }
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

/// Die entpackten Fotos, damit Listen sie nicht bei jedem Zeichnen neu dekodieren.
enum PhotoCache {
    private static let cache = NSCache<NSData, CGImage>()

    static func image(for data: Data) -> CGImage? {
        let key = data as NSData
        if let hit = cache.object(forKey: key) { return hit }
        guard let source = CGImageSourceCreateWithData(key, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

/// Weiß, für welche Katalog-Artikel schon ein Icon im Bundle liegt.
enum IconLibrary {
    private static var known: [String: Bool] = [:]

    static func hasIcon(_ id: String) -> Bool {
        if let hit = known[id] { return hit }
        #if canImport(UIKit)
        let exists = UIImage(named: "Icons/\(id)") != nil
        #else
        let exists = NSImage(named: "Icons/\(id)") != nil
        #endif
        known[id] = exists
        return exists
    }
}

/// Markiert in langen Wörtern eine Trennstelle nahe der Wortmitte („|", siehe `TileText`), damit
/// auch Freitext-Namen in den schmalen Kacheln umbrechen können. Katalog-Artikel bringen ihre
/// Wortfugen selbst mit (`CatalogItem.tileMarkup`), weil die Silbentrennung keine Wortfugen kennt.
enum Hyphenation {
    private static var cache: [String: String] = [:]

    static func markup(_ text: String) -> String {
        if let hit = cache[text] { return hit }
        let result = text.split(separator: " ", omittingEmptySubsequences: false)
            .map { hyphenated(String($0)) }
            .joined(separator: " ")
        cache[text] = result
        return result
    }

    private static func hyphenated(_ word: String) -> String {
        let locale = Locale(identifier: "de_DE") as CFLocale
        guard word.count > 9, CFStringIsHyphenationAvailableForLocale(locale) else { return word }
        let string = NSMutableString(string: word)
        let length = string.length
        var index = length
        var points: [Int] = []
        while index > 0 {
            let point = CFStringGetHyphenationLocationBeforeIndex(
                string, index, CFRange(location: 0, length: length), 0, locale, nil)
            guard point != kCFNotFound, point > 0, point < index else { break }
            points.append(point)
            index = point
        }
        let middle = Double(length) / 2
        guard let best = points.min(by: { abs(Double($0) - middle) < abs(Double($1) - middle) }) else { return word }
        string.insert("|", at: best)
        return string as String
    }
}

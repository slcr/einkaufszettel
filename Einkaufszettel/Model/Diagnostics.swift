import Foundation
import OSLog

/// Ein kurzes Protokoll in einer Datei der App. Was beim Abgleich mit iCloud und beim Teilen schiefgeht,
/// zeigt sich nur auf echten Geräten; von dort lässt sich die Datei mit `devicectl` holen:
/// `xcrun devicectl device copy from --domain-type appDataContainer
///  --domain-identifier de.chrisjahn.einkaufszettel --source Library/Caches/diagnose.log …`
/// Hinein gehören Abläufe und Fehlertexte, keine Listen- oder Artikelnamen.
nonisolated enum Diagnostics {
    private static let logger = Logger(subsystem: "de.chrisjahn.einkaufszettel", category: "Diagnose")
    private static let queue = DispatchQueue(label: "de.chrisjahn.einkaufszettel.diagnose")
    private static let fileURL = URL.cachesDirectory.appending(path: "diagnose.log")
    private static let maxBytes = 300_000

    static func note(_ message: String) {
        logger.notice("\(message, privacy: .public)")
        let line = Data("\(Date.now.formatted(.iso8601)) \(message)\n".utf8)
        queue.async {
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > maxBytes { try? FileManager.default.removeItem(at: fileURL) }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                try? line.write(to: fileURL)
            }
        }
    }

    /// Fehler mit Domain und Code; bei CloudKit steckt die Ursache oft erst in den Teilfehlern.
    static func describe(_ error: Error) -> String {
        let error = error as NSError
        return String("\(error.domain) \(error.code): \(error.localizedDescription) \(error.userInfo)".prefix(900))
    }
}

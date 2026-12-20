import Foundation

/// Häufigkeit mit Vergessen: jedes Hinzufügen zählt 1, und der Wert halbiert sich alle 90 Tage.
/// So steht oben, was ihr oft *und* in letzter Zeit gekauft habt.
nonisolated enum Frequency {
    static let halfLife: TimeInterval = 90 * 24 * 60 * 60

    /// Wert von `score` (gültig zum Zeitpunkt `last`) zum Zeitpunkt `now`.
    static func decayed(_ score: Double, since last: Date?, now: Date) -> Double {
        guard let last, now > last else { return score }
        return score * pow(0.5, now.timeIntervalSince(last) / halfLife)
    }

    /// Neuer Wert nach einem weiteren Hinzufügen zum Zeitpunkt `now`.
    static func bumped(_ score: Double, since last: Date?, now: Date) -> Double {
        decayed(score, since: last, now: now) + 1
    }
}

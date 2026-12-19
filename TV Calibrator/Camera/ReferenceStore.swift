import CalibrationKit
import Foundation
import SwiftUI

/// Speichert den Referenz-Abgleich (Änderung gegenüber TV Calibrator by Slidebean).
///
/// Die Oberfläche liest `correction` und `enabled`; die Messung (die nicht auf dem Main Actor läuft) liest
/// den Stand über `ReferenceStore.active`, der mit einem Lock geschützt ist.
@MainActor
final class ReferenceStore: ObservableObject {
    static let shared = ReferenceStore()

    private static let key = "referenceCorrection"
    private static let enabledKey = "referenceCorrection.enabled"
    private nonisolated static let lock = NSLock()
    private nonisolated(unsafe) static var _active: ReferenceCorrection?

    /// Die Korrektur, die gerade auf Messungen angewendet wird (nil: keine).
    nonisolated static var active: ReferenceCorrection? {
        lock.lock()
        defer { lock.unlock() }
        return _active
    }

    @Published private(set) var correction: ReferenceCorrection?
    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
            publish()
        }
    }

    private init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: Self.enabledKey) as? Bool ?? true
        if let data = d.data(forKey: Self.key),
           let c = try? JSONDecoder().decode(ReferenceCorrection.self, from: data) {
            correction = c
        }
        publish()
    }

    func save(_ c: ReferenceCorrection) {
        correction = c
        if let data = try? JSONEncoder().encode(c) { UserDefaults.standard.set(data, forKey: Self.key) }
        enabled = true
        publish()
    }

    /// Eine Farbe der Referenz speichern (Weiß muss schon gemessen sein).
    func saveColour(_ id: String, rgb: [Double]) {
        guard var c = correction else { return }
        var colours = c.colourRGB ?? [:]
        colours[id] = rgb
        c.colourRGB = colours
        save(c)
    }

    func clearColours() {
        guard var c = correction else { return }
        c.colourRGB = nil
        save(c)
    }

    func clear() {
        correction = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
        publish()
    }

    private func publish() {
        let value = enabled ? correction : nil
        Self.lock.lock()
        Self._active = value
        Self.lock.unlock()
    }
}

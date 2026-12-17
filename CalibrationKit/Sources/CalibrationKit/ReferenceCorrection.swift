import Foundation

// Referenz-Abgleich (Änderung gegenüber TV Calibrator by Slidebean):
//
// Ein iPhone ohne eigenes Kameraprofil misst mit dem Standardprofil, und auch ein passendes Profil
// liegt auf einem Paneltyp, auf dem es nicht trainiert wurde, oft daneben. Wird einmal ein Display
// gemessen, das bekanntermaßen auf D65 steht (iPad Pro im Referenzmodus, oder ein Apple-Display mit
// True Tone und Night Shift aus), lässt sich dieser Fehler für Graustufen ausgleichen:
//
// Das Kamerasignal (R, G, B der Photosites) wird pro Kanal so skaliert, dass die Referenz genau auf
// ihrem Sollwert landet. Das ist ein von-Kries-Abgleich im Sensorraum: Er korrigiert den Weißpunkt,
// lässt die Helligkeit (Y) der Referenz unverändert und wirkt auf alle späteren Messungen gleich.

/// Die gespeicherte Referenzmessung.
public struct ReferenceCorrection: Codable, Equatable, Sendable {
    /// Gemitteltes Kamerasignal auf dem Referenzdisplay (dunkelkorrigiert, pro Sekunde Belichtung).
    public var cameraRGB: [Double]
    /// Farbort, den das Referenzdisplay zeigt (Standard: D65).
    public var targetX: Double
    public var targetY: Double
    /// Wann gemessen wurde.
    public var measuredAt: Date
    /// Wie viele Einzelmessungen gemittelt wurden.
    public var readings: Int
    /// Frei wählbarer Name, z. B. "iPad Pro (Referenzmodus)".
    public var label: String

    public init(cameraRGB: [Double], target: Point2 = ColourMath.d65, measuredAt: Date = Date(),
                readings: Int, label: String) {
        self.cameraRGB = cameraRGB
        self.targetX = target.x
        self.targetY = target.y
        self.measuredAt = measuredAt
        self.readings = readings
        self.label = label
    }

    public var target: Point2 { Point2(targetX, targetY) }

    var rgb: Vec3? {
        guard cameraRGB.count == 3, cameraRGB.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        return Vec3(cameraRGB[0], cameraRGB[1], cameraRGB[2])
    }

    /// Was die Kamera ohne Korrektur auf der Referenz misst (XYZ), mit dieser Umrechnung.
    public func uncorrectedXYZ(profile: CameraProfile, panel: String?) -> Vec3? {
        guard let rgb else { return nil }
        return profile.xyz(cameraRGB: rgb, panel: panel)
    }

    /// Faktoren pro Kamerakanal, mit denen die Referenz genau auf ihrem Sollwert landet.
    /// nil, wenn die Messung unbrauchbar ist oder die Korrektur unplausibel groß wäre (mehr als Faktor 2).
    public func gains(profile: CameraProfile, panel: String?) -> Vec3? {
        guard let rgb, let measured = uncorrectedXYZ(profile: profile, panel: panel), measured.y > 0 else { return nil }
        let wanted = ColourMath.xyYToXYZ(target, measured.y)
        // Für einen Grauton nimmt das Profil die Grau-Umrechnung des Paneltyps, sonst dessen Hauptumrechnung.
        let m = profile.neutralMatrix(panel: panel)
        let targetRGB = ColourMath.solve3(m, wanted)
        let g = Vec3(targetRGB.x / rgb.x, targetRGB.y / rgb.y, targetRGB.z / rgb.z)
        let ok = [g.x, g.y, g.z].allSatisfy { $0.isFinite && $0 > 0.5 && $0 < 2.0 }
        return ok ? g : nil
    }

    /// Ein Kamerasignal korrigieren.
    public func apply(_ rgb: Vec3, profile: CameraProfile, panel: String?) -> Vec3 {
        guard let g = gains(profile: profile, panel: panel) else { return rgb }
        return rgb * g
    }

    /// Abweichung der unkorrigierten Kamera von der Referenz (dE2000, Helligkeit ignoriert).
    public func cameraError(profile: CameraProfile, panel: String?) -> Double? {
        guard let xyz = uncorrectedXYZ(profile: profile, panel: panel) else { return nil }
        let t = ColourMath.xyYToXYZ(target, xyz.y)
        let lab1 = ColourMath.xyzToLab(xyz, white: t)
        let lab2 = ColourMath.xyzToLab(t, white: t)
        return ColourMath.de2000(lab1, lab2)
    }

    /// R, G, B der unkorrigierten Messung relativ zur Helligkeit (1, 1, 1 = genau D65), wie in der Live-Anzeige.
    public func cameraBalance(profile: CameraProfile, panel: String?) -> Vec3? {
        guard let xyz = uncorrectedXYZ(profile: profile, panel: panel), xyz.y > 0 else { return nil }
        return ColourMath.xyzToRGB709(xyz) / xyz.y
    }
}

public extension CameraProfile {
    /// Die Umrechnung, die das Profil für Grautöne auf diesem Paneltyp nimmt.
    func neutralMatrix(panel key: String?) -> Mat3 {
        guard let p = panel(key) else { return matrix }
        if let n = p.neutral, n.count == 3, n.allSatisfy({ $0.count == 3 }) { return n }
        return p.matrix
    }
}

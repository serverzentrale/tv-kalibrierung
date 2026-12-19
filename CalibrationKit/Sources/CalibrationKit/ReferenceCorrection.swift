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
    /// Optional: Kamerasignal der sechs 75-%-Farben auf demselben Referenzdisplay ("RED" … "YELLOW").
    public var colourRGB: [String: [Double]]?

    public init(cameraRGB: [Double], target: Point2 = ColourMath.d65, measuredAt: Date = Date(),
                readings: Int, label: String, colourRGB: [String: [Double]]? = nil) {
        self.cameraRGB = cameraRGB
        self.targetX = target.x
        self.targetY = target.y
        self.measuredAt = measuredAt
        self.readings = readings
        self.label = label
        self.colourRGB = colourRGB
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

// MARK: - Farb-Abgleich
//
// Der Weißabgleich oben korrigiert nur Grautöne. Für gesättigte Farben misst die Kamera auf einem fremden
// Paneltyp oft deutlich daneben. Werden die sechs 75-%-Farben (Rec. 709) auf demselben Referenzdisplay
// gemessen, lässt sich eine 3x3-Korrektur in XYZ berechnen (gewichtete kleinste Quadrate, Weiß stark
// gewichtet, damit Grautöne unverändert bleiben). Sie wird nach der Umrechnung des Profils angewendet.

public extension ReferenceCorrection {
    static let colourIDs = ["RED", "GREEN", "BLUE", "CYAN", "MAGENTA", "YELLOW"]

    /// Welche Kanäle bei einer Testfarbe an sind.
    static func channels(_ id: String) -> Vec3? {
        switch id.uppercased() {
        case "RED": return Vec3(1, 0, 0)
        case "GREEN": return Vec3(0, 1, 0)
        case "BLUE": return Vec3(0, 0, 1)
        case "CYAN": return Vec3(0, 1, 1)
        case "MAGENTA": return Vec3(1, 0, 1)
        case "YELLOW": return Vec3(1, 1, 0)
        default: return nil
        }
    }

    /// Sollwert einer 75-%-Farbe in XYZ, bei Weiß mit der Helligkeit whiteY (Rec. 709, Gamma 2,4).
    static func colourTarget(_ id: String, whiteY: Double) -> Vec3? {
        guard let ch = channels(id) else { return nil }
        let lin = ch * pow(0.75, 2.4)
        return ColourMath.matvec(ColourMath.m709, lin) * whiteY
    }

    var hasColours: Bool {
        guard let c = colourRGB else { return false }
        return Self.colourIDs.allSatisfy { id in (c[id]?.count ?? 0) == 3 }
    }

    /// Was die Kamera (mit Weißabgleich) auf der Referenz misst: Weiß und die gemessenen Farben.
    private func samples(profile: CameraProfile, panel: String?) -> (white: Vec3, colours: [(String, Vec3)])? {
        guard let rgb else { return nil }
        let white = profile.xyz(cameraRGB: apply(rgb, profile: profile, panel: panel), panel: panel)
        guard white.y > 0 else { return nil }
        var out: [(String, Vec3)] = []
        for id in Self.colourIDs {
            guard let v = colourRGB?[id], v.count == 3, v.allSatisfy({ $0.isFinite && $0 >= 0 }) else { continue }
            let raw = Vec3(v[0], v[1], v[2])
            out.append((id, profile.xyz(cameraRGB: apply(raw, profile: profile, panel: panel), panel: panel)))
        }
        return (white, out)
    }

    /// Die 3x3-Farbkorrektur in XYZ (nil, solange nicht alle sechs Farben gemessen sind oder sie unplausibel wäre).
    func colourMatrix(profile: CameraProfile, panel: String?) -> Mat3? {
        guard hasColours, let s = samples(profile: profile, panel: panel), s.colours.count == 6 else { return nil }
        let targetWhite = ColourMath.xyYToXYZ(target, s.white.y)
        var xs: [(Vec3, Vec3, Double)] = [(s.white, targetWhite, 30.0)]
        for (id, x) in s.colours {
            guard let t = Self.colourTarget(id, whiteY: s.white.y) else { return nil }
            xs.append((x, t, 1.0))
        }
        // Normalgleichungen: A = Σ w x xᵀ, b_r = Σ w t_r x
        var A: Mat3 = Array(repeating: Array(repeating: 0, count: 3), count: 3)
        var B: [Vec3] = [Vec3(0, 0, 0), Vec3(0, 0, 0), Vec3(0, 0, 0)]
        for (x, t, w) in xs {
            for i in 0..<3 { for j in 0..<3 { A[i][j] += w * x[i] * x[j] } }
            for r in 0..<3 { B[r] += x * (w * t[r]) }
        }
        let K: Mat3 = (0..<3).map { r in
            let k = ColourMath.solve3(A, B[r])
            return [k.x, k.y, k.z]
        }
        // Plausibel: endlich, Diagonale in der Nähe von 1.
        let flat = K.flatMap { $0 }
        guard flat.allSatisfy({ $0.isFinite }),
              (0..<3).allSatisfy({ K[$0][$0] > 0.5 && K[$0][$0] < 2.0 }) else { return nil }
        return K
    }

    /// Eine Messung (XYZ nach dem Profil) mit dem Farb-Abgleich korrigieren.
    func correctXYZ(_ xyz: Vec3, profile: CameraProfile, panel: String?) -> Vec3 {
        guard let K = colourMatrix(profile: profile, panel: panel) else { return xyz }
        return ColourMath.matvec(K, xyz)
    }

    /// Wie weit jede Farbe der Referenz ohne und mit Farb-Abgleich danebenliegt (dE2000).
    func colourReport(profile: CameraProfile, panel: String?) -> [(id: String, before: Double, after: Double?)] {
        guard let s = samples(profile: profile, panel: panel) else { return [] }
        let tw = ColourMath.xyYToXYZ(target, s.white.y)
        let K = colourMatrix(profile: profile, panel: panel)
        return s.colours.compactMap { id, x in
            guard let t = Self.colourTarget(id, whiteY: s.white.y) else { return nil }
            let lt = ColourMath.xyzToLab(t, white: tw)
            let before = ColourMath.de2000(ColourMath.xyzToLab(x, white: tw), lt)
            let after = K.map { ColourMath.de2000(ColourMath.xyzToLab(ColourMath.matvec($0, x), white: tw), lt) }
            return (id, before, after)
        }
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

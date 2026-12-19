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
// Paneltyp oft deutlich daneben, und zwar nicht linear: Eine einzige 3x3-Korrektur für alle Farben kann
// einzelne Farben sogar verschlechtern. Deshalb wird pro Farbe korrigiert:
//
// Für jede der sechs 75-%-Farben (Rec. 709), gemessen auf dem Referenzdisplay, ist bekannt, wie weit die
// Kamera danebenliegt (Verschiebung im Farbort xy und Faktor für die Helligkeit). Eine Messung am TV bekommt
// die Korrektur der Farben links und rechts von ihrem Farbton, linear nach dem Farbwinkel gemischt und mit
// der Sättigung skaliert: Graue bleiben unverändert, und jede Referenzfarbe landet genau auf ihrem Ziel.

/// Die Korrektur für eine Referenzfarbe.
public struct ColourAnchor: Sendable {
    public let id: String
    /// Farbwinkel und Abstand von D65 der (weißkorrigierten) Kameramessung, in u'v'.
    public let angle: Double
    public let r: Double
    /// Ziel minus Messung im Farbort.
    public let dx: Double
    public let dy: Double
    /// Ziel-Helligkeit / gemessene Helligkeit.
    public let yRatio: Double
    public let measured: Vec3
    public let target: Vec3
}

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

    /// Die Korrektur pro gemessener Farbe (nur plausible), nach Farbwinkel sortiert.
    func colourAnchors(profile: CameraProfile, panel: String?) -> [ColourAnchor] {
        guard let s = samples(profile: profile, panel: panel) else { return [] }
        var out: [ColourAnchor] = []
        for (id, m) in s.colours {
            guard m.y > 0, let t = Self.colourTarget(id, whiteY: s.white.y) else { continue }
            let mxy = ColourMath.xyzToXY(m), txy = ColourMath.xyzToXY(t)
            let p = ColourMath.polar(mxy)
            let ratio = t.y / m.y
            let dx = txy.x - mxy.x, dy = txy.y - mxy.y
            guard p.r > 0.02, ratio > 0.4, ratio < 2.5, hypot(dx, dy) < 0.15 else { continue }
            out.append(ColourAnchor(id: id, angle: ColourMath.pmod(p.angle, 360), r: p.r, dx: dx, dy: dy,
                                    yRatio: ratio, measured: m, target: t))
        }
        return out.sorted { $0.angle < $1.angle }
    }

    /// Ob der Farb-Abgleich wirkt: alle sechs Farben gemessen und plausibel.
    func colourCorrectionActive(profile: CameraProfile, panel: String?) -> Bool {
        hasColours && colourAnchors(profile: profile, panel: panel).count == 6
    }

    /// Eine Messung (XYZ nach dem Profil) mit dem Farb-Abgleich korrigieren.
    func correctXYZ(_ xyz: Vec3, profile: CameraProfile, panel: String?) -> Vec3 {
        guard hasColours else { return xyz }
        let anchors = colourAnchors(profile: profile, panel: panel)
        guard anchors.count == 6 else { return xyz }
        return Self.correct(xyz, anchors: anchors)
    }

    static func correct(_ xyz: Vec3, anchors: [ColourAnchor]) -> Vec3 {
        guard xyz.y > 0, anchors.count >= 2 else { return xyz }
        let xy = ColourMath.xyzToXY(xyz)
        let p = ColourMath.polar(xy)
        guard p.r > 1e-4 else { return xyz }
        let a = ColourMath.pmod(p.angle, 360)
        // Nachbarn links und rechts vom Farbwinkel (zyklisch).
        var lo = anchors.count - 1, hi = 0
        for i in 0..<anchors.count where anchors[i].angle <= a { lo = i; hi = (i + 1) % anchors.count }
        let A = anchors[lo], B = anchors[hi]
        let span = ColourMath.pmod(B.angle - A.angle, 360)
        let f = span > 0 ? min(1, max(0, ColourMath.pmod(a - A.angle, 360) / span)) : 0
        let dx = A.dx + (B.dx - A.dx) * f
        let dy = A.dy + (B.dy - A.dy) * f
        let yr = A.yRatio + (B.yRatio - A.yRatio) * f
        let rRef = A.r + (B.r - A.r) * f
        let k = rRef > 0 ? min(1, p.r / rRef) : 0
        let nxy = Point2(xy.x + dx * k, xy.y + dy * k)
        return ColourMath.xyYToXYZ(nxy, xyz.y * (1 + (yr - 1) * k))
    }

    /// Wie weit jede Farbe der Referenz ohne und mit Farb-Abgleich danebenliegt (dE2000).
    func colourReport(profile: CameraProfile, panel: String?) -> [(id: String, before: Double, after: Double?)] {
        guard let s = samples(profile: profile, panel: panel) else { return [] }
        let tw = ColourMath.xyYToXYZ(target, s.white.y)
        let anchors = colourAnchors(profile: profile, panel: panel)
        let active = hasColours && anchors.count == 6
        return s.colours.compactMap { id, x in
            guard let t = Self.colourTarget(id, whiteY: s.white.y) else { return nil }
            let lt = ColourMath.xyzToLab(t, white: tw)
            let before = ColourMath.de2000(ColourMath.xyzToLab(x, white: tw), lt)
            let after: Double? = active
                ? ColourMath.de2000(ColourMath.xyzToLab(Self.correct(x, anchors: anchors), white: tw), lt) : nil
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

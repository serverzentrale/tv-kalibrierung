import CalibrationKit
import Foundation

/// Menünamen und Einstellhinweise pro Marke (deutsche Menüs). Die Namen schwanken etwas zwischen Modellen
/// und Jahrgängen.
enum Brand: String, Codable, CaseIterable, Identifiable {
    case lg, samsung, sony, tcl, hisense, panasonic, philips, vizio, toshiba, sharp, roku, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lg: return "LG"
        case .samsung: return "Samsung"
        case .sony: return "Sony"
        case .tcl: return "TCL"
        case .hisense: return "Hisense"
        case .panasonic: return "Panasonic"
        case .philips: return "Philips"
        case .vizio: return "Vizio"
        case .toshiba: return "Toshiba"
        case .sharp: return "Sharp"
        case .roku: return "Roku TV"
        case .other: return "Andere"
        }
    }

    /// What the brand calls the bright-end and dark-end white-balance controls.
    var gainName: String { "Gain" }
    var offsetName: String {
        switch self {
        case .sony: return "Bias"
        case .panasonic: return "Cutoff"
        default: return "Offset"
        }
    }

    var whiteBalancePath: String {
        switch self {
        case .lg: return "Bild › Erweiterte Einstellungen › Farbe › Weißabgleich (auf 2 Punkte stellen)"
        case .samsung: return "Bild › Experteneinstellungen › Weißabgleich › 2 Punkte"
        case .sony: return "Bild › Erweiterte Einstellungen › Farbe › Weißabgleich"
        case .tcl: return "Bild › Erweiterte (oder Experten-)Einstellungen › Weißabgleich"
        case .hisense: return "Bild › Bildmodus-Einstellungen › Weißabgleich"
        case .panasonic: return "Bild › Erweiterte Einstellungen › Weißabgleich (2 Punkte)"
        case .philips: return "Bild › Erweitert › Farbe › Farbtemperatur › Benutzerdefiniert"
        case .vizio: return "Picture › Picture Mode Edit › Color Calibration › Color Temperature"
        case .toshiba: return "Bild › Erweiterte Einstellungen › Weißabgleich"
        case .sharp: return "Bild › Experteneinstellungen › Weißabgleich"
        case .roku: return "★-Taste › Erweiterte Bildeinstellungen › Experteneinstellungen › Weißabgleich"
        case .other: return "das Menü Weißabgleich (oft unter Bild › Erweitert oder Experteneinstellungen)"
        }
    }

    var colourMenuPath: String {
        switch self {
        case .lg: return "Bild › Erweiterte Einstellungen › Farbe › Farbmanagement"
        case .samsung: return "Bild › Experteneinstellungen › Farbraumeinstellungen › Benutzerdef."
        case .sony: return "Bild › Erweiterte Einstellungen › Farbe › Erweiterte Farbeinstellung"
        case .tcl: return "Bild › Erweiterte Einstellungen › Farbtuner"
        case .hisense: return "Bild › Bildmodus-Einstellungen › Farbtuner"
        case .panasonic: return "Bild › Erweiterte Einstellungen › Farbmanagement"
        case .philips: return "Bild › Erweitert › Farbe › Farbsteuerung"
        case .vizio: return "Picture › Picture Mode Edit › Color Calibration › Color Tuner"
        case .toshiba: return "Bild › Erweiterte Einstellungen › Farbtuner"
        case .sharp: return "Bild › Experteneinstellungen › Farbtuner"
        case .roku: return "★-Taste › Erweiterte Bildeinstellungen › Experteneinstellungen › Farbabstimmung"
        case .other: return "das Farbmanagement-Menü (oft Farbtuner, CMS oder Farbraum genannt)"
        }
    }

    /// The usual colour menu type for the brand (the user confirms it).
    var colourMenu: ColourMenu { self == .samsung ? .rgbSliders : .hsl }

    /// The usual multipoint white balance for the brand (the user confirms it).
    var multipoint: Multipoint {
        switch self {
        case .lg, .samsung, .hisense: return .twenty
        case .sony, .panasonic, .vizio, .tcl: return .ten
        case .philips, .toshiba, .sharp, .roku, .other: return .none
        }
    }

    /// The calibrated picture mode, per format.
    func pictureMode(_ mode: SignalMode) -> String {
        switch (self, mode) {
        case (.samsung, .dv): return "Samsung-TVs unterstützen kein Dolby Vision: kalibriere stattdessen HDR10 oder HDR10+"
        case (.lg, .dv): return "Dolby Vision Filmmaker-Modus (oder Kino Home)"
        case (.sony, .sdr), (.sony, .hdr10), (.sony, .hdr10p): return "Professionell (oder Benutzerdefiniert)"
        case (.vizio, .dv): return "Dolby Vision Dark"
        case (.vizio, _): return "Calibrated Dark"
        case (.roku, _): return mode == .dv ? "Dolby Vision Dark" : "Film"
        case (.panasonic, .dv): return "Dolby Vision Dunkel (oder Dolby Vision Kino)"
        case (.hisense, .sdr): return "Filmmaker-Modus (oder Kino Nacht)"
        case (.sharp, .sdr): return "Film (oder Filmmaker-Modus)"
        case (_, .dv): return "Dolby Vision Dunkel (oder Dolby Vision Kino)"
        case (_, .sdr): return "Filmmaker-Modus (oder Film / Kino)"
        case (_, .hdr10), (_, .hdr10p): return "Filmmaker-Modus (oder Film / Kino)"
        }
    }

    /// Picture settings to make before measuring (after the picture mode).
    func extras(_ mode: SignalMode) -> [String] {
        var items: [String] = []
        switch self {
        case .lg:
            items = ["Energiesparen und KI-Helligkeit: Aus"]
            if mode == .sdr { items.append("Gamma: BT.1886, Farbtemperatur: Warm 50") }
            if mode.isHDR { items.append("Dynamisches Tone Mapping: Aus") }
        case .samsung:
            items = ["Kontrastverbesserung: Aus (Bild › Experteneinstellungen)",
                     "Energiesparmodus und Helligkeitsoptimierung: Aus (Allgemein › Energie und Energiesparen)"]
            if mode == .sdr {
                items.append("Farbton: Warm2")
                items.append("Gamma: BT.1886, BT.1886-Regler: 0, Schattendurchzeichnung: 0")
                items.append("Farbraumeinstellungen: Auto")
            }
            if mode.isHDR { items.append("HDR-Dynamikkompression: Statisch, ST.2084: 0") }
            items.append("Messwerte springen? Helligkeitsoptimierung aus und, falls vorhanden, Local Dimming auf Niedrig")
        case .sony:
            items = ["Lichtsensor, Live Colour und Erweiterte Kontrastverbesserung: Aus"]
            if mode == .sdr { items.append("Farbtemperatur: Experte 1") }
            if mode.isHDR { items.append("HDR-Tone-Mapping: Aus") }
        case .tcl, .hisense, .toshiba, .sharp:
            items = ["Dynamischer Kontrast, Eco / Energiesparen und Lichtsensor: Aus"]
            if mode == .sdr { items.append("Farbtemperatur: Warm (oder Niedrig)") }
            if mode.isHDR { items.append("Jedes dynamische Tone Mapping: Aus") }
            if self == .hisense || self == .tcl { items.append("Local Dimming: Niedrig oder Mittel") }
        case .panasonic:
            items = ["Umgebungssensor und Dynamischer Kontrast: Aus"]
            if mode == .sdr { items.append("Farbtemperatur: Warm2") }
            if mode.isHDR { items.append("HDR-Helligkeitsverbesserung / Dynamischer HDR-Effekt: Aus") }
        case .philips:
            items = ["Ambilight, Lichtsensor und Dynamischer Kontrast: Aus"]
            if mode == .sdr { items.append("Farbtemperatur: Warm") }
            if mode.isHDR { items.append("HDR Plus / Tone Mapping: Aus oder Standard") }
        case .vizio:
            items = ["Auto Brightness Control: Aus, Contrast Control: Aus"]
            if mode == .sdr { items.append("Color Temperature: Normal (bei Vizio ist das der Filmstandard)") }
        case .roku:
            items = ["Dynamischer Kontrast und Bewegungsglättung: Aus"]
            if mode == .sdr { items.append("Farbtemperatur: Warm") }
        case .other:
            items = ["Energiesparen, Lichtsensoren und Kontrastverstärker: Aus"]
            if mode == .sdr { items.append("Farbtemperatur: Warm") }
            if mode.isHDR { items.append("Dynamisches Tone Mapping: Aus") }
        }
        if mode == .hdr10p { items.append("HDR10+-Modus: die normale Einstellung, nicht Adaptiv / Dynamisch") }
        return items
    }

    /// Everything to set before measuring, as one list (picture mode first).
    func setup(_ mode: SignalMode) -> [String] {
        ["Bildmodus: \(pictureMode(mode))"] + extras(mode)
    }
}

/// Multipoint white balance menus.
enum Multipoint: Int, Codable, CaseIterable, Identifiable {
    case twenty = 20, ten = 11, none = 0
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .twenty: return "20 Punkte (5 %, 10 % … 100 %)"
        case .ten: return "10 Punkte (10 %, 20 % … 100 %)"
        case .none: return "Keiner (nur 2 Punkte)"
        }
    }
}

extension ColourMenu {
    var label: String {
        switch self {
        case .rgbSliders: return "Regler für Rot / Grün / Blau"
        case .hsl: return "Farbton / Sättigung / Helligkeit"
        case .off: return "Keins"
        }
    }
}

let colourSwatch: [String: (Double, Double, Double)] = [
    "RED": (0.90, 0.27, 0.24), "GREEN": (0.24, 0.78, 0.44), "BLUE": (0.25, 0.47, 0.91),
    "CYAN": (0.25, 0.82, 0.85), "MAGENTA": (0.84, 0.36, 0.82), "YELLOW": (0.91, 0.85, 0.29),
]

/// The kind of screen: each makes white and colours from a different mix of light, and the camera needs a
/// matching conversion (its profile has one per kind it was trained on).
enum PanelType: String, Codable, CaseIterable, Identifiable {
    case woled, qdoled, qdlcd, lcd, rgbled, plasma, unknown
    var id: String { rawValue }

    var label: String {
        switch self {
        case .woled: return "OLED"
        case .qdoled: return "QD-OLED"
        case .qdlcd: return "Quantum-Dot-LED oder Mini-LED"
        case .lcd: return "LED (LCD)"
        case .rgbled: return "Micro-RGB oder RGB-Mini-LED"
        case .plasma: return "Plasma"
        case .unknown: return "Weiß nicht"
        }
    }

    /// Examples, to help pick.
    var detail: String? {
        switch self {
        case .woled: return "LG OLED, Panasonic, Philips, die meisten Sony-OLEDs"
        case .qdoled: return "Samsung S90 und S95, Sony A95"
        case .qdlcd: return "QLED, Neo QLED, QNED, Bravia 7 und 9, TCL- und Hisense-Mini-LED"
        case .lcd: return "Andere LED-TVs (z. B. Samsung Crystal UHD) und die meisten Monitore"
        case .rgbled: return "RGB-Hintergrundbeleuchtung von Hisense, Samsung und Sony"
        case .plasma: return "Panasonic, Pioneer, Samsung, LG plasma"
        case .unknown: return "Die Messwerte sind dann nur ungefähr"
        }
    }

    /// The key in a camera profile's `panels`, nil when not known.
    var profileKey: String? { self == .unknown ? nil : rawValue }
}

/// Colours far outside their targets, all the same way, mean a setting (the TV's colour gamut, or the
/// player's output) rather than something the colour sliders can fix. Seen on an LG C5 fed by an Apple TV:
/// red and green outside the SDR gamut, green almost twice as bright as it should be.
enum GamutCheck {
    /// A note for the Before results and the Colours step, or nil when the colours are in range.
    static func note(_ report: Report, mode: SignalMode, brand: Brand) -> String? {
        let primaries = report.colours.filter { ["RED", "GREEN", "BLUE"].contains($0.name.uppercased()) }
        // Stronger: well outside the target, or far brighter than it next to the TV's own white.
        let over = primaries.filter { $0.sat > 10 || $0.lum > 40 }.count
        let under = primaries.filter { $0.sat < -12 }.count
        guard over >= 2 || under >= 2 else { return nil }
        let how = over >= 2 ? "kräftigere" : "blassere"
        return "Dein TV zeigt \(how) Farben, als \(mode.label) vorsieht. Das liegt meist an einer Einstellung, nicht an etwas, "
            + "das die Farbregler beheben können. Prüfe, ob der Bildmodus Filmmaker oder Kino ist und \(brand.gamutSetting). "
            + "Spielst du von einem Apple TV oder einer anderen Box ab? Stell sie so ein, dass sie den Dynamikumfang des Videos übernimmt "
            + "(Apple TV: Einstellungen › Video und Audio › Inhalt anpassen › Dynamikbereich anpassen), damit der TV das Video unverändert bekommt."
    }
}

extension Brand {
    /// Where the TV's colour gamut setting is, and what it should be.
    var gamutSetting: String {
        switch self {
        case .lg: return "Bild › Erweiterte Einstellungen › Farbe › Farbskala auf Automatisch steht"
        case .samsung: return "Bild › Experteneinstellungen › Farbraumeinstellungen auf Auto steht"
        case .sony: return "Live Colour aus ist"
        default: return "die Einstellung Farbskala (oder Farbraum) auf Auto steht"
        }
    }
}

extension Brand {
    /// What this brand calls the colour menu's three controls: LG says Tint and Luminance, Sony Lightness;
    /// most others say Hue, Saturation and Luminance.
    var cmsNames: (hue: String, saturation: String, brightness: String) {
        switch self {
        case .lg: return ("Farbton", "Sättigung", "Helligkeit")
        case .sony: return ("Farbton", "Sättigung", "Helligkeit")
        case .vizio: return ("Hue", "Saturation", "Brightness")
        default: return ("Farbton", "Sättigung", "Helligkeit")
        }
    }

    /// "Tint / Saturation / Luminance".
    var cmsMenuLabel: String { "\(cmsNames.hue) / \(cmsNames.saturation) / \(cmsNames.brightness)" }
}

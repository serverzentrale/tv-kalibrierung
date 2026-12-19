import CalibrationKit
import Foundation

// Testbild-Videos für TV-App und iPad-Referenzanzeige (Änderung gegenüber TV Calibrator by Slidebean).
// Die Videos erzeugt tools/make_clips.py; beim Bauen kopiert die CI sie als "<format>_<id>.mp4" in die App.

/// Das Format der Testbilder auf TV und iPad.
enum DisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case sdr, hdr10, hdr10p

    var id: String { rawValue }

    init(_ mode: SignalMode) {
        switch mode {
        case .sdr: self = .sdr
        case .hdr10, .dv: self = .hdr10
        case .hdr10p: self = .hdr10p
        }
    }

    var label: String {
        switch self {
        case .sdr: return "SDR"
        case .hdr10: return "HDR10"
        case .hdr10p: return "HDR10+"
        }
    }

    var isHDR: Bool { self != .sdr }
}

/// Wo ein Testbild gezeigt wird.
enum DisplayTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case tv, pad, both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tv: return "TV"
        case .pad: return "iPad"
        case .both: return "Beide"
        }
    }

    var includesTV: Bool { self != .pad }
    var includesPad: Bool { self != .tv }
}

/// clips-catalog.json: welche Testbilder und Abläufe es pro Format gibt.
struct ClipCatalog: Decodable {
    struct Entry: Decodable, Identifiable, Hashable {
        let id: String
        let name: String?
        let file: String
        let seconds: Int?
    }

    struct Mode: Decodable {
        let patches: [Entry]
        let sequences: [Entry]
    }

    let modes: [String: Mode]

    static let shared: ClipCatalog? = {
        guard let url = Bundle.main.url(forResource: "clips-catalog", withExtension: "json")
                ?? Bundle.main.url(forResource: "clips-catalog", withExtension: "json", subdirectory: "Clips"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ClipCatalog.self, from: data)
    }()

    func patches(_ mode: DisplayMode) -> [Entry] { modes[mode.rawValue]?.patches ?? [] }

    func name(_ mode: DisplayMode, _ id: String) -> String {
        if id == "QUICK" { return "Schnellprüfung" }
        if id == "FINDER" { return "Punktsuche" }
        return patches(mode).first { $0.id == id }?.name ?? id
    }

    func has(_ mode: DisplayMode, _ id: String) -> Bool {
        guard let m = modes[mode.rawValue] else { return false }
        return (m.patches + m.sequences).contains { $0.id == id }
    }

    static func url(_ mode: DisplayMode, _ id: String) -> URL? {
        let name = "\(mode.rawValue)_\(id)"
        return Bundle.main.url(forResource: name, withExtension: "mp4")
            ?? Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: "Clips")
    }

    static func isSequence(_ id: String) -> Bool { id == "QUICK" || id == "FINDER" }
}

/// Netzwerk-Kleinigkeiten für Zentrale und Steuerung.
enum HubNet {
    static let port: UInt16 = 8787
    static let bonjourType = "_tvkal._tcp"

    static func encode(_ obj: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: obj)
    }

    static func decode(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// IPv4-Adressen dieses Geräts im WLAN (zum Anzeigen).
    static func localAddresses() -> [String] {
        var out: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return out }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            if let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 {
                let name = String(cString: p.pointee.ifa_name)
                if name.hasPrefix("en") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0,
                                   NI_NUMERICHOST) == 0 {
                        out.append(String(cString: host))
                    }
                }
            }
            ptr = p.pointee.ifa_next
        }
        return out
    }
}

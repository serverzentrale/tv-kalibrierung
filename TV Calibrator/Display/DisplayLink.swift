import CalibrationKit
import Foundation
import Network
import SwiftUI
import UIKit

/// Die Verbindung des iPhones zur iPad-Zentrale (Änderung gegenüber TV Calibrator by Slidebean).
///
/// Findet die Zentrale über Bonjour im WLAN und schickt ihr, welches Testbild gerade gebraucht wird. Läuft die
/// App selbst auf dem iPad, geht alles direkt an die eigene Zentrale.
@MainActor
final class DisplayLink: ObservableObject {
    static let shared = DisplayLink()

    @Published private(set) var connected = false
    @Published private(set) var tvConnected = false
    @Published private(set) var tvName: String?
    @Published private(set) var tvMode: String?
    @Published private(set) var tvID: String?
    @Published private(set) var tvError: String?
    @Published private(set) var tvHDR: Bool?
    @Published private(set) var tvHDR10p: Bool?
    @Published private(set) var padID: String?

    /// Testbilder in der Kalibrierung automatisch schalten.
    @Published var autoDrive: Bool {
        didSet { UserDefaults.standard.set(autoDrive, forKey: "display.autoDrive") }
    }

    private var browser: NWBrowser?
    private var conn: NWConnection?
    private var lastCue: String?

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private init() {
        autoDrive = UserDefaults.standard.object(forKey: "display.autoDrive") as? Bool ?? true
    }

    /// Ob Testbilder gerade irgendwohin geschickt werden können.
    var available: Bool { isPad ? HubServer.shared.running : connected }

    // MARK: Suchen und verbinden

    func start() {
        if isPad {
            HubServer.shared.start()
            return
        }
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: HubNet.bonjourType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in
                guard let self, self.conn == nil, let first = results.first else { return }
                self.connect(first.endpoint)
            }
        }
        b.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                if case .failed = st { self?.restartBrowsing() }
            }
        }
        b.start(queue: .main)
        browser = b
    }

    private func restartBrowsing() {
        browser?.cancel()
        browser = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self.start()
        }
    }

    private func connect(_ endpoint: NWEndpoint) {
        let params = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let c = NWConnection(to: endpoint, using: params)
        conn = c
        c.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                guard let self else { return }
                switch st {
                case .ready:
                    self.connected = true
                    self.send(["t": "hello", "role": "meter", "name": UIDevice.current.name])
                    self.receive(c)
                case .failed, .cancelled:
                    self.lost()
                default:
                    break
                }
            }
        }
        c.start(queue: .main)
    }

    private func lost() {
        conn?.cancel()
        conn = nil
        connected = false
        tvConnected = false
        restartBrowsing()
    }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self else { return }
                if let data, let msg = HubNet.decode(data), msg["t"] as? String == "state" { self.apply(msg) }
                if error == nil { self.receive(c) } else { self.lost() }
            }
        }
    }

    private func apply(_ msg: [String: Any]) {
        let tv = msg["tv"] as? [String: Any] ?? [:]
        tvConnected = tv["connected"] as? Bool ?? false
        tvName = tv["name"] as? String
        tvMode = tv["mode"] as? String
        tvID = tv["id"] as? String
        tvError = tv["error"] as? String
        tvHDR = tv["hdr"] as? Bool
        tvHDR10p = tv["hdr10p"] as? Bool
        padID = (msg["pad"] as? [String: Any])?["id"] as? String
    }

    private func send(_ obj: [String: Any]) {
        guard let c = conn, let data = HubNet.encode(obj) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "tvk", metadata: [meta])
        c.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed { _ in })
    }

    // MARK: Testbilder schicken

    /// Ein Testbild oder einen Ablauf ("QUICK", "FINDER") zeigen lassen.
    func show(_ mode: DisplayMode, _ id: String, target: DisplayTarget = .tv) {
        guard ClipCatalog.shared?.has(mode, id) ?? false else { return }
        if isPad {
            HubServer.shared.show(mode, id, target: target)
        } else {
            send(["t": "show", "mode": mode.rawValue, "id": id, "target": target.rawValue])
        }
    }

    func black(target: DisplayTarget = .tv) {
        if isPad { HubServer.shared.black(target: target) } else { send(["t": "black", "target": target.rawValue]) }
    }

    /// Von der Kalibrierung: "jetzt wird dieses Testbild gebraucht". Schaltet nur, wenn automatisch an ist.
    func cue(_ mode: SignalMode, _ key: String, target: DisplayTarget = .tv) {
        guard autoDrive, available else { return }
        let tag = "\(mode.rawValue)|\(key)|\(target.rawValue)"
        // Abläufe immer neu starten (das Messen wartet auf die Sync-Blitze), Einzelbilder nur bei Wechsel.
        if !ClipCatalog.isSequence(key), tag == lastCue, tvID == key || target == .pad { return }
        lastCue = tag
        show(DisplayMode(mode), key, target: target)
    }

    /// Zeigen und kurz warten, bis das Bild sicher steht (für Messungen direkt danach).
    func showAndSettle(_ mode: DisplayMode, _ id: String, target: DisplayTarget) async {
        guard available else { return }
        show(mode, id, target: target)
        try? await Task.sleep(nanoseconds: 2_000_000_000)
    }
}

/// Unsichtbar: Meldet beim Erscheinen (und bei jedem Wechsel), welches Testbild gerade gebraucht wird.
struct DisplayCue: View {
    let mode: SignalMode
    let key: String
    var target: DisplayTarget = .tv

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { DisplayLink.shared.cue(mode, key, target: target) }
            .onChange(of: key) { _, k in DisplayLink.shared.cue(mode, k, target: target) }
    }
}

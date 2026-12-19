import Foundation
import Network
import SwiftUI
import UIKit

/// Die Zentrale auf dem iPad (Änderung gegenüber TV Calibrator by Slidebean).
///
/// Ein WebSocket-Server auf Port 8787 im WLAN. Die TV-App (sucht das iPad selbst im Netz) und die iPhone-App
/// (findet es über Bonjour) verbinden sich hierher. Wer "zeige Testbild X" schickt, dem folgen TV und/oder
/// iPad. Der Zustand (was zeigt der TV, kann er HDR …) geht an alle iPhones zurück.
@MainActor
final class HubServer: ObservableObject {
    static let shared = HubServer()

    struct TVState: Equatable {
        var name: String
        var hdr: Bool?
        var hevcPQ: Bool?
        var hdr10p: Bool?
        var mode: String?
        var id: String?
        var playing = false
        var error: String?
    }

    @Published private(set) var running = false
    @Published private(set) var problem: String?
    @Published private(set) var tv: TVState?
    @Published private(set) var meters = 0
    @Published private(set) var addresses: [String] = []
    /// Zur Fehlersuche: eingehende Verbindungen und der letzte Fehler dabei.
    @Published private(set) var attempts = 0
    @Published private(set) var lastAttempt: String?
    @Published private(set) var lastError: String?

    /// Was das iPad zeigt (nil: nichts) und ob die Vollbild-Anzeige offen ist.
    @Published var padMode: DisplayMode = .sdr
    @Published var padID: String?
    @Published var padFullScreen = false

    /// Zuletzt gewählt im Steuerpult.
    @Published var mode: DisplayMode = .sdr
    @Published var target: DisplayTarget = .both

    private final class Client {
        let conn: NWConnection
        var role = "?"
        init(_ c: NWConnection) { conn = c }
    }

    private var listener: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]

    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    // MARK: Starten

    func start() {
        guard listener == nil, let port = NWEndpoint.Port(rawValue: HubNet.port) else { return }
        let params = NWParameters.tcp
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        params.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: params, on: port)
            l.service = NWListener.Service(name: "TV Kalibrierung", type: HubNet.bonjourType)
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in self?.listenerState(st) }
            }
            l.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.accept(conn) }
            }
            l.start(queue: .main)
            listener = l
            addresses = HubNet.localAddresses()
        } catch {
            problem = "Die Zentrale konnte nicht starten: \(error.localizedDescription)"
        }
    }

    private func listenerState(_ st: NWListener.State) {
        switch st {
        case .ready:
            running = true
            problem = nil
            addresses = HubNet.localAddresses()
        case .failed(let e):
            running = false
            problem = "Die Zentrale ist ausgefallen: \(e.localizedDescription)"
            listener?.cancel()
            listener = nil
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self.start()
            }
        case .cancelled:
            running = false
        default:
            break
        }
    }

    // MARK: Verbindungen

    private func accept(_ conn: NWConnection) {
        let c = Client(conn)
        clients[ObjectIdentifier(c)] = c
        attempts += 1
        if case let .hostPort(host, _) = conn.endpoint { lastAttempt = "\(host)" }
        conn.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                switch st {
                case .failed(let e):
                    self?.lastError = e.localizedDescription
                    self?.drop(c)
                case .waiting(let e):
                    self?.lastError = e.localizedDescription
                case .cancelled: self?.drop(c)
                default: break
                }
            }
        }
        conn.start(queue: .main)
        receive(c)
    }

    private func drop(_ c: Client) {
        guard clients.removeValue(forKey: ObjectIdentifier(c)) != nil else { return }
        if c.role == "tv" { tv = nil }
        recount()
        broadcastState()
    }

    private func recount() {
        meters = clients.values.filter { $0.role == "meter" }.count
    }

    private func receive(_ c: Client) {
        c.conn.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self else { return }
                if let data, let msg = HubNet.decode(data) { self.handle(msg, from: c) }
                if error == nil { self.receive(c) } else { c.conn.cancel() }
            }
        }
    }

    private func handle(_ msg: [String: Any], from c: Client) {
        let t = msg["t"] as? String ?? ""
        switch t {
        case "hello":
            c.role = msg["role"] as? String ?? "?"
            if c.role == "tv" {
                let caps = msg["caps"] as? [String: Any] ?? [:]
                tv = TVState(name: (msg["name"] as? String) ?? (caps["model"] as? String) ?? "Fernseher",
                             hdr: caps["hdr"] as? Bool, hevcPQ: caps["hevcPQ"] as? Bool, hdr10p: caps["hdr10p"] as? Bool)
            }
            recount()
            broadcastState()
        case "status":
            guard c.role == "tv", var s = tv else { return }
            s.mode = msg["mode"] as? String
            s.id = msg["id"] as? String
            s.playing = msg["playing"] as? Bool ?? false
            s.error = msg["error"] as? String
            tv = s
            broadcastState()
        case "show":
            guard let m = (msg["mode"] as? String).flatMap(DisplayMode.init(rawValue:)), let id = msg["id"] as? String else { return }
            let target = (msg["target"] as? String).flatMap(DisplayTarget.init(rawValue:)) ?? .tv
            show(m, id, target: target)
        case "black":
            let target = (msg["target"] as? String).flatMap(DisplayTarget.init(rawValue:)) ?? .tv
            black(target: target)
        default:
            break
        }
    }

    private func send(_ obj: [String: Any], to c: Client) {
        guard let data = HubNet.encode(obj) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "tvk", metadata: [meta])
        c.conn.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed { _ in })
    }

    private func orNull(_ v: Any?) -> Any { v ?? NSNull() }

    private func broadcastState() {
        var tvObj: [String: Any] = ["connected": tv != nil]
        if let tv {
            tvObj["name"] = tv.name
            tvObj["mode"] = orNull(tv.mode)
            tvObj["id"] = orNull(tv.id)
            tvObj["playing"] = tv.playing
            tvObj["error"] = orNull(tv.error)
            tvObj["hdr"] = orNull(tv.hdr)
            tvObj["hdr10p"] = orNull(tv.hdr10p)
        }
        let pad: [String: Any] = ["mode": padMode.rawValue, "id": orNull(padID)]
        let obj: [String: Any] = ["t": "state", "tv": tvObj, "pad": pad]
        for c in clients.values where c.role == "meter" { send(obj, to: c) }
    }

    // MARK: Anzeigen

    /// Ein Testbild (oder einen Ablauf "QUICK"/"FINDER") auf TV und/oder iPad zeigen.
    func show(_ mode: DisplayMode, _ id: String, target: DisplayTarget) {
        if target.includesTV {
            for c in clients.values where c.role == "tv" {
                send(["t": "show", "mode": mode.rawValue, "id": id], to: c)
            }
        }
        if target.includesPad {
            padMode = mode
            padID = id
            padFullScreen = true
        }
        self.mode = mode
        broadcastState()
    }

    func black(target: DisplayTarget) {
        if target.includesTV {
            for c in clients.values where c.role == "tv" { send(["t": "black"], to: c) }
        }
        if target.includesPad { padID = nil }
        broadcastState()
    }

    /// Nächstes / vorheriges Testbild im gewählten Format.
    func step(_ delta: Int) {
        guard let cat = ClipCatalog.shared else { return }
        let list = cat.patches(mode)
        guard !list.isEmpty else { return }
        let current = target.includesPad ? padID : tv?.id
        let i = list.firstIndex { $0.id == current } ?? -delta
        let next = list[(i + delta + list.count * 2) % list.count]
        show(mode, next.id, target: target)
    }
}

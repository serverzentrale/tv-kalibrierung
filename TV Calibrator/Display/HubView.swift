import AVFoundation
import CalibrationKit
import SwiftUI
import UIKit

// iPad: Zentrale, Steuerpult und Referenzanzeige (Änderung gegenüber TV Calibrator by Slidebean).

/// Spielt ein Testbild-Video (Einzelbild in Dauerschleife, Ablauf einmal). HDR10 erscheint auf dem iPad Pro
/// automatisch in HDR; im Referenzmodus normgerecht.
struct PatternPlayerView: UIViewRepresentable {
    let url: URL?
    let loop: Bool

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator {
        var current: URL?
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?

        func play(_ url: URL?, loop: Bool, in view: PlayerView) {
            guard url != current else { return }
            current = url
            player?.pause()
            looper = nil
            guard let url else {
                view.playerLayer.player = nil
                player = nil
                return
            }
            let item = AVPlayerItem(url: url)
            let p = AVQueuePlayer()
            p.isMuted = true
            p.preventsDisplaySleepDuringVideoPlayback = true
            if loop {
                looper = AVPlayerLooper(player: p, templateItem: item)
            } else {
                p.insert(item, after: nil)
            }
            view.playerLayer.player = p
            player = p
            p.play()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {
        context.coordinator.play(url, loop: loop, in: uiView)
    }

    static func dismantleUIView(_ uiView: PlayerView, coordinator: Coordinator) {
        coordinator.player?.pause()
    }
}

/// Vollbild-Anzeige auf dem iPad: das Testbild, rechts tippen = weiter, links = zurück, oben ein Schließen-Knopf.
struct ReferenceDisplayView: View {
    @ObservedObject var hub = HubServer.shared
    @State private var chrome = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let id = hub.padID {
                    PatternPlayerView(url: ClipCatalog.url(hub.padMode, id), loop: !ClipCatalog.isSequence(id))
                }
                HStack(spacing: 0) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { tap(-1) }
                    Color.clear.contentShape(Rectangle()).onTapGesture { tap(1) }
                }
                if chrome {
                    VStack {
                        HStack {
                            Text(caption)
                                .font(.system(size: 15))
                                .foregroundStyle(Color(white: 0.45))
                            Spacer()
                            Button {
                                hub.padFullScreen = false
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(Color(white: 0.6))
                                    .frame(width: 44, height: 44)
                                    .background(Circle().stroke(Color(white: 0.25)))
                            }
                            .accessibilityLabel("Anzeige schließen")
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleHide()
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: hub.padID) { _, _ in showChrome() }
    }

    private var caption: String {
        guard let id = hub.padID else { return "Schwarz · tippen zum Wechseln" }
        let name = ClipCatalog.shared?.name(hub.padMode, id) ?? id
        return "\(hub.padMode.label) · \(name) · rechts tippen: weiter"
    }

    private func tap(_ delta: Int) {
        if let id = hub.padID, ClipCatalog.isSequence(id) { showChrome(); return }
        hub.step(delta)
        showChrome()
    }

    private func showChrome() {
        withAnimation { chrome = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.8)) { chrome = false } }
        }
    }
}

/// Öffnet auf dem iPad die Vollbild-Anzeige, sobald ein Testbild für das iPad kommt (egal, welcher Bildschirm offen ist).
struct PadDisplayHost: ViewModifier {
    @ObservedObject var hub = HubServer.shared

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $hub.padFullScreen) { ReferenceDisplayView() }
    }
}

/// Das Steuerpult der Zentrale.
struct HubView: View {
    @ObservedObject var hub = HubServer.shared

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                statusCard
                controlCard
                patternsCard
                helpCard
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("Zentrale & Referenzanzeige")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { hub.start() }
    }

    // MARK: Status

    private var statusCard: some View {
        Card(spacing: 10) {
            Eyebrow(text: "Verbindungen")
            row("Zentrale", hub.running ? "läuft · \(hub.addresses.joined(separator: ", ")) · Port \(HubNet.port)" : "startet …",
                ok: hub.running)
            if let p = hub.problem { TipRow(tone: .limit, text: p) }
            if let tv = hub.tv {
                row("Fernseher", tv.name, ok: true)
                row("HDR", tv.hdr.map { $0 ? "ja (vom TV gemeldet)" : "nein" } ?? "nicht abfragbar", ok: tv.hdr ?? true)
                row("HDR10+", tv.hdr10p.map { $0 ? "ja (laut Modelljahr)" : "nein" } ?? "unbekannt", ok: tv.hdr10p ?? true)
                if let id = tv.id, let m = tv.mode.flatMap(DisplayMode.init(rawValue:)) {
                    row("TV zeigt", "\(m.label) · \(ClipCatalog.shared?.name(m, id) ?? id)\(tv.playing ? "" : " (lädt …)")", ok: tv.playing)
                }
                if let e = tv.error { TipRow(tone: .limit, text: "TV: \(e)") }
            } else {
                row("Fernseher", "nicht verbunden – TV-App starten", ok: false)
            }
            row("iPhone", hub.meters == 0 ? "nicht verbunden" : "\(hub.meters) verbunden", ok: hub.meters > 0)
            row("Versuche", "\(hub.attempts) eingehende Verbindungen" + (hub.lastAttempt.map { " · zuletzt von \($0)" } ?? ""),
                ok: true)
            if let e = hub.lastError { row("Letzter Fehler", e, ok: false) }
            if hub.tv == nil, let ip = hub.addresses.first {
                TipRow(tone: .todo, text: "Findet der TV dieses iPad nicht? In der TV-App mit OK die Übersicht öffnen, mit ▼ ins Feld „iPad-IP von Hand“ und **\(ip)** eingeben.")
            }
        }
    }

    private func row(_ k: String, _ v: String, ok: Bool) -> some View {
        HStack(alignment: .top) {
            Text(k)
                .font(.captionBrand)
                .secondaryText()
                .frame(width: 110, alignment: .leading)
            Text(v)
                .font(.captionBrand)
                .foregroundStyle(ok ? .white : Theme.limit)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Steuerung

    private var controlCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Anzeigen auf")
            Picker("Ziel", selection: $hub.target) {
                ForEach(DisplayTarget.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Eyebrow(text: "Format")
            Picker("Format", selection: $hub.mode) {
                ForEach(DisplayMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            if hub.mode == .hdr10p, hub.tv?.hdr10p == false {
                TipRow(tone: .limit, text: "Laut Modell kann dieser Fernseher kein HDR10+.")
            }
            if hub.mode.isHDR, hub.tv?.hdr == false {
                TipRow(tone: .limit, text: "Der Fernseher meldet, dass er kein HDR kann.")
            }
            HStack(spacing: 10) {
                Button("◀ Zurück") { hub.step(-1) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Weiter ▶") { hub.step(1) }
                    .buttonStyle(PrimaryButtonStyle())
            }
            HStack(spacing: 10) {
                Button("Schnellprüfung") { hub.show(hub.mode, "QUICK", target: hub.target) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Punktsuche") { hub.show(hub.mode, "FINDER", target: hub.target) }
                    .buttonStyle(SecondaryButtonStyle())
            }
            HStack(spacing: 16) {
                Button("Schwarz") { hub.black(target: hub.target) }
                    .buttonStyle(LinkButtonStyle())
                Spacer()
                Button("iPad-Anzeige öffnen") { hub.padFullScreen = true }
                    .buttonStyle(LinkButtonStyle())
            }
        }
    }

    private var patternsCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Testbilder · \(hub.mode.label)")
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(ClipCatalog.shared?.patches(hub.mode) ?? []) { e in
                    Button {
                        hub.show(hub.mode, e.id, target: hub.target)
                    } label: {
                        Text(e.name ?? e.id)
                            .font(.captionBrand)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.horizontal, 10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }
            }
            if ClipCatalog.shared == nil {
                TipRow(tone: .limit, text: "In diesem Build fehlen die Testbild-Videos.")
            }
        }
    }

    private var helpCard: some View {
        Card(spacing: 8) {
            Eyebrow(text: "So geht's")
            TipRow(tone: .todo, text: "iPad: Einstellungen → Anzeige & Helligkeit → **Referenzmodus** an.")
            TipRow(tone: .todo, text: "Am Samsung-TV die App **TV Kalibrierung** starten. Sie sucht dieses iPad im WLAN selbst.")
            TipRow(tone: .todo, text: "Auf dem iPhone die App öffnen: Sie verbindet sich automatisch und schaltet die Testbilder während der Kalibrierung selbst.")
            TipRow(tone: .todo, text: "Ziel „Beide“: iPad und TV zeigen dasselbe Bild. Im Live-Messgerät am iPhone kannst du sie direkt vergleichen.")
        }
    }
}

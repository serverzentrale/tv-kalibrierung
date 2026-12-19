import CalibrationKit
import SwiftUI
import UIKit

// Bedienelemente für die Testbild-Steuerung auf dem iPhone (Änderung gegenüber TV Calibrator by Slidebean).

/// Status der Verbindung zur iPad-Zentrale, für Einstellungen und Startseite.
struct DisplayStatusCard: View {
    @ObservedObject var link = DisplayLink.shared
    @ObservedObject var hub = HubServer.shared

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        Card(spacing: 10) {
            Eyebrow(text: "Testbilder auf TV und iPad")
            if isPad {
                Text(hub.running ? "Dieses iPad ist die Zentrale." : "Die Zentrale startet …")
                    .font(.bodyBrand)
                    .foregroundStyle(.white)
                Text(hub.tv.map { "Fernseher verbunden: \($0.name)" } ?? "Fernseher nicht verbunden – TV-App starten.")
                    .font(.captionBrand)
                    .secondaryText()
            } else {
                Text(link.connected ? "Mit der iPad-Zentrale verbunden" : "Keine iPad-Zentrale gefunden")
                    .font(.bodyBrand)
                    .foregroundStyle(link.connected ? .white : Theme.limit)
                if link.connected {
                    Text(link.tvConnected ? "Fernseher: \(link.tvName ?? "verbunden")" : "Fernseher nicht verbunden – TV-App starten.")
                        .font(.captionBrand)
                        .secondaryText()
                } else {
                    Text("Öffne auf dem iPad „Zentrale & Referenzanzeige“. iPhone und iPad müssen im selben WLAN sein.")
                        .font(.captionBrand)
                        .secondaryText()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle(isOn: $link.autoDrive) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Testbilder automatisch schalten")
                        .font(.bodyBrand)
                        .foregroundStyle(.white)
                    Text("Die Kalibrierung schaltet TV und iPad selbst auf das passende Testbild.")
                        .font(.captionBrand)
                        .secondaryText()
                }
            }
        }
    }
}

/// Leiste fürs Live-Messgerät: Ziel (TV/iPad), Format, Testbild vor und zurück – zum direkten Vergleichen.
struct DisplayControlBar: View {
    @ObservedObject var link = DisplayLink.shared
    @State private var mode: DisplayMode = .sdr
    @State private var target: DisplayTarget = .tv
    @State private var index = 0

    private var list: [ClipCatalog.Entry] { ClipCatalog.shared?.patches(mode) ?? [] }

    var body: some View {
        if link.available {
            Card(spacing: 10) {
                HStack {
                    Eyebrow(text: "Testbild zeigen auf")
                    Spacer()
                    if !list.isEmpty {
                        Text(list[min(index, list.count - 1)].name ?? "")
                            .font(.captionBrand)
                            .secondaryText()
                    }
                }
                Picker("Ziel", selection: $target) {
                    Text("TV").tag(DisplayTarget.tv)
                    Text("iPad").tag(DisplayTarget.pad)
                }
                .pickerStyle(.segmented)
                Picker("Format", selection: $mode) {
                    ForEach(DisplayMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack(spacing: 10) {
                    Button("◀") { move(-1) }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Zeigen") { send() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("▶") { move(1) }
                        .buttonStyle(SecondaryButtonStyle())
                }
                Text("Zum Vergleichen: Testbild auf dem iPad messen, dann „TV“ wählen und dasselbe Testbild am Fernseher messen.")
                    .font(.small)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onChange(of: target) { _, _ in send() }
            .onChange(of: mode) { _, _ in index = 0; send() }
        }
    }

    private func move(_ d: Int) {
        guard !list.isEmpty else { return }
        index = (index + d + list.count) % list.count
        send()
    }

    private func send() {
        guard !list.isEmpty else { return }
        link.show(mode, list[min(index, list.count - 1)].id, target: target)
    }
}

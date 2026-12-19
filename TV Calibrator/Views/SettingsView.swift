import CalibrationKit
import SwiftUI

/// Settings (Figma "14 Settings"): the camera profile, the pattern videos and about, each on a card.
struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var profiles: ProfileService
    @EnvironmentObject var links: LinksService
    @ObservedObject private var notifications = Notifications.shared
    @AppStorage(Chime.enabledKey) private var sounds = true

    var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                profileCard
                DisplayStatusCard()
                referenceCard
                videosCard
                notificationsCard
                aboutCard
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .screenBackground()
        .navigationTitle("Einstellungen")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Camera profile

    private var profileCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Kameraprofil")
            SettingsRow(title: "Dieses iPhone",
                        detail: profiles.profile == nil ? profiles.model : "\(profiles.model) · \(profiles.profileLabel)",
                        symbol: "camera")
            if let p = profiles.profile {
                if profiles.isStandard {
                    Text(profiles.summary)
                        .font(.captionBrand)
                        .foregroundStyle(Theme.limit)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsRow(title: "Abgeglichene TVs",
                            detail: "An \(p.stats.tvs.count) TV\(p.stats.tvs.count == 1 ? "" : "s") abgeglichen",
                            symbol: "checkmark")
                if let u = p.stats.unseen {
                    SettingsRow(title: "Genauigkeit: \(p.accuracyWord)", detail: "dE \(fmt(u, 2)) an einem neuen TV",
                                symbol: "info.circle")
                } else if let a = p.stats.deAvg {
                    SettingsRow(title: "Genauigkeit: \(p.accuracyWord)", detail: "dE \(fmt(a, 2)) im Training",
                                symbol: "info.circle")
                }
                if let ap = p.camera.aperture {
                    SettingsRow(title: "Blende", detail: String(format: "f/%.1f", ap), symbol: "camera.aperture")
                }
            } else {
                Text(profiles.summary)
                    .font(.captionBrand)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                Button("Nach neuerem Profil suchen") { Task { await profiles.refresh() } }
                    .buttonStyle(LinkButtonStyle())
                if let d = profiles.lastChecked {
                    Text("Zuletzt geprüft: \(d.formatted(date: .abbreviated, time: .shortened))")
                        .font(.small)
                        .secondaryText()
                }
            }
            Text("Die Kamera jedes iPhone-Modells wurde mit einem professionellen Colorimeter abgeglichen, damit die Messwerte auf jedem iPhone dasselbe bedeuten. Die Profile sind in der App enthalten. Ein iPhone ohne eigenes Profil nutzt das Standardprofil – dafür gibt es den Referenz-Abgleich.")
                .font(.captionBrand)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Referenz-Abgleich

    @ObservedObject private var reference = ReferenceStore.shared

    private var referenceCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Referenz-Abgleich")
            NavigationLink(value: Route.reference) {
                SettingsRow(title: reference.correction?.label ?? "Keine Referenz gemessen",
                            detail: reference.correction == nil ? "Kamera mit einem D65-Display abgleichen"
                                : (reference.enabled ? "Abgleich aktiv" : "Abgleich ausgeschaltet"),
                            symbol: "ipad.and.iphone")
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Pattern videos

    private var videosCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Testbild-Videos")
            if let page = URL(string: "https://serverzentrale.github.io/tv-kalibrierung/") {
                Link(destination: page) {
                    SettingsRow(title: "Testbild-Seite fürs iPad", detail: "Ohne YouTube, Weiter per Tippen, per AirPlay auf den TV",
                                symbol: "ipad.landscape")
                }
                .buttonStyle(.plain)
            }
            ForEach([SignalMode.sdr, .hdr10], id: \.self) { m in
                if let url = links.links.playlist(m) {
                    Link(destination: url) {
                        SettingsRow(title: "\(m.label)-Playlist", detail: "YouTube", symbol: "arrow.up.right.square")
                    }
                    .buttonStyle(.plain)
                }
            }
            ForEach([SignalMode.hdr10p, .dv], id: \.self) { m in
                if let url = links.links.download(m) {
                    Link(destination: url) {
                        SettingsRow(title: "\(m.label)-Testbilder", detail: "Download für USB", symbol: "arrow.down.circle")
                    }
                    .buttonStyle(.plain)
                }
            }
            if let url = links.links.explainerURL {
                Link(destination: url) {
                    SettingsRow(title: "So funktioniert Kalibrieren", detail: "Das Video von Slidebean (Englisch)", symbol: "play.rectangle")
                }
                .buttonStyle(.plain)
            }
            if let help = links.links.helpURL {
                Link(destination: help) {
                    SettingsRow(title: "Hilfe und Videos (Englisch)", symbol: "questionmark.circle")
                }
                .buttonStyle(.plain)
            }
            Text("SDR- und HDR10-Testbilder laufen in der YouTube-App des TVs. HDR10+- und Dolby-Vision-Testbilder sind ein Download, abgespielt vom USB-Stick oder aus einer Medien-App.")
                .font(.captionBrand)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Notifications and sounds

    private var notificationsCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Mitteilungen und Töne")
            switch notifications.status {
            case .authorized, .provisional, .ephemeral:
                Toggle(isOn: $notifications.recheck) {
                    SettingsRow(title: "Erinnerung zum Nachprüfen", detail: "Sechs Monate nach dem Kalibrieren")
                }
                if Notifications.pushConfigured {
                    Toggle(isOn: $notifications.videos) {
                        SettingsRow(title: "Neue Slidebean-Videos", detail: "Wenn ein neues Video auf YouTube erscheint")
                    }
                }
            case .denied:
                SettingsRow(title: "Mitteilungen sind aus", detail: "Schalte sie in den iPhone-Einstellungen für TV Kalibrierung ein",
                            symbol: "bell.slash")
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    Link("Einstellungen öffnen", destination: url)
                        .buttonStyle(LinkButtonStyle())
                }
            default:
                SettingsRow(title: "Mitteilungen", detail: "Erinnerungen zum Nachprüfen", symbol: "bell")
                Button("Mitteilungen einschalten") { Task { await notifications.turnOn() } }
                    .buttonStyle(LinkButtonStyle())
            }
            Toggle(isOn: $sounds) {
                SettingsRow(title: "Töne", detail: "Ein Signalton, wenn eine Einstellung ihr Ziel erreicht")
            }
        }
        .task { await notifications.refreshStatus() }
    }

    // MARK: About

    private var aboutCard: some View {
        Card(spacing: 12) {
            SettingsRow(title: "TV Kalibrierung · basiert auf TV Calibrator by Slidebean (CC BY-NC 4.0)", detail: "Version \(version)", symbol: "info.circle")
            if let ig = links.links.instagramURL {
                Link(destination: ig) {
                    SettingsRow(title: "Fragen an Slidebean?", detail: "Nachricht auf Instagram (Englisch)",
                                symbol: "bubble.left")
                }
                .buttonStyle(.plain)
            }
            if AppModel.isLabBuild {
                NavigationLink(value: Route.lab) {
                    SettingsRow(title: "Labormodus", detail: "Mit dem Mac trainieren", symbol: "flask")
                }
                .buttonStyle(.plain)
            }
            Text("Messungen bleiben auf diesem iPhone; die App lädt nur Kameraprofile herunter.")
                .font(.captionBrand)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A settings row: a label over a secondary line, with a teal icon on the right (Figma "Settings row").
private struct SettingsRow: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.bodyBrand)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.captionBrand)
                        .secondaryText()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Theme.tealBright)
                    .frame(width: 22)
            }
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

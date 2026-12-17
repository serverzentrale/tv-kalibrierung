import SwiftUI

/// For people who found the app in the App Store without seeing the Slidebean video: what calibration
/// is, how the app does it, what you need, and the video that explains it. Shown once on first launch,
/// and again from "How it works" on the home screen.
struct WelcomeView: View {
    @EnvironmentObject var links: LinksService
    @Environment(\.dismiss) private var dismiss
    let onFinish: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                Walkthrough(pages: pages, finishTitle: "Los geht's", section: "So funktioniert es") {
                    onFinish()
                    dismiss()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .screenBackground()
            .pinnedActionHost()
            .navigationTitle("Willkommen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        onFinish()
                        dismiss()
                    } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Schließen")
                }
            }
        }
    }

    private var pages: [WalkPage] {
        var p: [WalkPage] = []
        if let url = links.links.explainerURL {
            p.append(WalkPage(symbol: "",
                              title: "Neu beim Kalibrieren? Fang mit dem Video an",
                              text: "Die App gehört zu den (englischen) Videos von Slidebean darüber, was Kalibrieren mit dem Bild eines TVs macht, mit einer kompletten Sitzung von Anfang bis Ende. Wenn du sie noch nicht kennst, lohnen sich vorher ein paar Minuten.",
                              extra: AnyView(VideoPreview(url: url))))
        }
        p.append(WalkPage(symbol: "tv",
                          title: "Lass deinen TV so aussehen, wie der Film gemacht wurde",
                          text: "Die meisten TVs sind ab Werk zu blau, zu hell und zu bunt. TV Kalibrierung führt dich durch die Bildeinstellungen deines TVs, bis sie dem Standard entsprechen, nach dem Filme und Serien gemacht werden."))
        p.append(WalkPage(symbol: "camera.viewfinder",
                          title: "Dein iPhone ist das Messgerät",
                          text: "Der TV spielt Testbild-Videos vom YouTube-Kanal von Slidebean. Die Kamera deines iPhones misst jede Farbe, und die App sagt dir, welche Einstellung du wie weit ändern musst. Auf dem TV wird nichts installiert.",
                          bullets: ["Mit dem genauesten Bildmodus starten (oft Filmmaker-Modus) und ihn dann fein abstimmen",
                                    "Schritt für Schritt: Weiß, Grautöne, dann Farben",
                                    "Am Ende ein Vorher-Nachher-Ergebnis"]))
        p.append(WalkPage(symbol: "", title: "Was du brauchst",
                          text: "Kein TV zur Hand? Probier die Demo auf der Startseite aus.",
                          bullets: ["Die Fernbedienung deines TVs",
                                    "Die YouTube-App auf dem TV",
                                    "Etwas, worauf das iPhone 15–30 cm vor dem Bildschirm stehen kann",
                                    "Einen dunklen Raum"],
                          art: AnyView(PlacementArt())))
        return p
    }
}

/// The explainer video as something that plainly plays on YouTube: a 16:9 frame with the
/// glowing colour chart from the app icon, a play button, the Slidebean logo and "YouTube". `compact` is
/// the small thumbnail-and-text row for the home screen.
struct VideoPreview: View {
    let url: URL
    var compact = false

    var body: some View {
        Link(destination: url) {
            if compact {
                HStack(spacing: 12) {
                    frame(play: 30)
                        .frame(width: 112)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Neu hier? Sieh dir an, wie es funktioniert")
                            .font(.bodyStrong)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        source
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    frame(play: 60)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("So funktioniert TV-Kalibrierung (Video)")
                            .font(.bodyStrong)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        source
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("So funktioniert TV-Kalibrierung, auf YouTube")
        .accessibilityAddTraits(.isLink)
    }

    private var source: some View {
        HStack(spacing: 4) {
            Text("Slidebean · öffnet YouTube")
            Image(systemName: "arrow.up.right")
                .font(.system(size: 11, weight: .semibold))
        }
        .font(.small)
        .foregroundStyle(Theme.tealBright)
    }

    /// The 16:9 picture: dark teal, the app icon's glowing colour chart behind, a white play button in front.
    private func frame(play: CGFloat) -> some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0x0A / 255, green: 0x3A / 255, blue: 0x4A / 255),
                                    Color(red: 0x01 / 255, green: 0x0D / 255, blue: 0x12 / 255)],
                           center: UnitPoint(x: 0.3, y: 0.25), startRadius: 0, endRadius: 260)
            Image("BrandChart")
                .resizable()
                .scaledToFit()
                .padding(.vertical, compact ? 4 : 10)
                .opacity(0.6)
            Color.black.opacity(0.25)
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: play, height: play)
                    .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
                Image(systemName: "play.fill")
                    .font(.system(size: play * 0.4, weight: .bold))
                    .foregroundStyle(Color(red: 0x01 / 255, green: 0x0D / 255, blue: 0x12 / 255))
                    .offset(x: play * 0.04)
            }
            if !compact {
                VStack {
                    HStack(spacing: 6) {
                        Image("SlidebeanLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 18)
                        Text("Slidebean")
                            .font(.captionStrong)
                            .foregroundStyle(.white)
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            Image(systemName: "play.rectangle.fill")
                            Text("YouTube")
                        }
                        .font(.captionStrong)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                    }
                }
                .padding(12)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 16))
        .overlay(RoundedRectangle(cornerRadius: compact ? 10 : 16).stroke(Theme.hairline, lineWidth: 1))
    }
}

import CalibrationKit
import SwiftUI

/// Referenz-Abgleich (Änderung gegenüber TV Calibrator by Slidebean): einmal ein Display messen, das genau
/// auf D65 steht, und den Fehler der iPhone-Kamera bei allen späteren Messungen herausrechnen.
struct ReferenceView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var camera: CameraMeter
    @ObservedObject private var store = ReferenceStore.shared
    @State private var measuring = false
    @State private var progress = 0
    @State private var problem: String?
    @State private var label = "iPad Pro (Referenzmodus)"
    @State private var measuringColour: String?
    @State private var colourProblem: String?

    private let count = 12
    private let colourCount = 8

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                introCard
                if let blocker = app.cameraBlocker {
                    TipRow(tone: .limit, text: blocker)
                    NavigationLink("Kamera einrichten", value: Route.camera)
                        .buttonStyle(LinkButtonStyle())
                }
                CameraViewfinder(camera: camera)
                    .frame(maxWidth: 260)
                    .frame(maxWidth: .infinity)
                measureCard
                if let c = store.correction {
                    resultCard(c)
                    colourCard(c)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .screenBackground()
        .navigationTitle("Referenz-Abgleich")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Erklärung

    private var introCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Warum?")
            Text("Die Kamera deines iPhones misst Farben nicht exakt, vor allem ohne eigenes Kameraprofil. Miss einmal ein Display, das genau auf D65 steht. Die App rechnet die Abweichung danach aus allen Messungen heraus. Dein Fernseher wird dann so eingestellt, dass er aussieht wie die Referenz.")
                .font(.captionBrand)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
            TipRow(tone: .todo, text: "**Beste Referenz:** iPad Pro im **Referenzmodus** (Einstellungen → Anzeige & Helligkeit → Referenzmodus).")
            TipRow(tone: .todo, text: "**Sonst:** ein anderes iPhone oder iPad mit **True Tone und Night Shift aus**.")
            VStack(alignment: .leading, spacing: 6) {
                step(1, "Auf dem Referenzdisplay eine weiße Fläche im Vollbild zeigen, z. B. das Video „SDR 01 – Weiß“.")
                step(2, "Dieses iPhone 15–30 cm davor halten, das gelbe Kästchen mittig auf der weißen Fläche.")
                step(3, "„Referenz messen“ tippen und das iPhone ruhig halten.")
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n).")
                .font(.captionStrong)
                .foregroundStyle(Theme.tealBright)
                .frame(width: 18, alignment: .leading)
            Text(text)
                .font(.captionBrand)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Messen

    private var measureCard: some View {
        Card(spacing: 12) {
            Eyebrow(text: "Referenz messen")
            TextField("Name der Referenz", text: $label)
                .font(.bodyBrand)
                .foregroundStyle(.white)
                .textFieldStyle(.roundedBorder)
            if measuring {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Messe … \(progress) von \(count)")
                        .font(.bodyBrand)
                        .secondaryText()
                        .monospacedDigit()
                }
            }
            if let problem {
                TipRow(tone: .limit, text: problem)
            }
            Button(store.correction == nil ? "Referenz messen" : "Referenz neu messen") {
                Task { await measure() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(measuring || app.cameraBlocker != nil)
        }
    }

    // MARK: Ergebnis

    private func resultCard(_ c: ReferenceCorrection) -> some View {
        let profile = app.profiles.profile
        let de = profile.flatMap { c.cameraError(profile: $0, panel: nil) }
        let bal = profile.flatMap { c.cameraBalance(profile: $0, panel: nil) }
        let usable = profile.flatMap { c.gains(profile: $0, panel: nil) } != nil
        return Card(spacing: 12) {
            Eyebrow(text: "Gespeicherte Referenz")
            VStack(alignment: .leading, spacing: 4) {
                Text(c.label)
                    .font(.bodyStrong)
                    .foregroundStyle(.white)
                Text("Gemessen am \(c.measuredAt.formatted(date: .abbreviated, time: .shortened)) · \(c.readings) Messungen")
                    .font(.captionBrand)
                    .secondaryText()
            }
            if let de {
                Text("Abweichung der Kamera ohne Abgleich: dE \(fmt(de, 1))")
                    .font(.captionBrand)
                    .foregroundStyle(.white)
            }
            if let bal {
                Text("Kamera sah: Rot \(signed((bal.x - 1) * 100, 0)) %, Grün \(signed((bal.y - 1) * 100, 0)) %, Blau \(signed((bal.z - 1) * 100, 0)) %")
                    .font(.captionBrand)
                    .monospacedDigit()
                    .secondaryText()
            }
            if !usable {
                TipRow(tone: .limit, text: "Diese Messung weicht zu stark ab, um sie zu verwenden. Prüfe, ob wirklich eine weiße Fläche gemessen wurde, und miss neu.")
            }
            Toggle(isOn: $store.enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Abgleich verwenden")
                        .font(.bodyBrand)
                        .foregroundStyle(.white)
                    Text("Gilt für alle Messungen am Fernseher und im Live-Messgerät.")
                        .font(.captionBrand)
                        .secondaryText()
                }
            }
            NavigationLink("Im Live-Messgerät prüfen", value: Route.live)
                .buttonStyle(LinkButtonStyle())
            Text("Zum Prüfen die Referenz noch einmal ins Live-Messgerät halten: Mit Abgleich sollte sie nahe dE 0 liegen.")
                .font(.small)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
            Button("Referenz löschen", role: .destructive) { store.clear() }
                .buttonStyle(LinkButtonStyle())
        }
    }

    // MARK: Farben

    private func colourCard(_ c: ReferenceCorrection) -> some View {
        let profile = app.profiles.profile
        let report = profile.map { c.colourReport(profile: $0, panel: nil) } ?? []
        let done = c.colourRGB ?? [:]
        let active = profile.map { c.colourCorrectionActive(profile: $0, panel: nil) } ?? false
        return Card(spacing: 12) {
            Eyebrow(text: "Farben abgleichen (empfohlen)")
            Text("Der Weiß-Abgleich korrigiert nur Grautöne. Damit auch Rot, Grün, Blau, Cyan, Magenta und Gelb stimmen, miss jede Farbe einmal am iPad: auf der Testbild-Seite „08 · Rot“ bis „13 · Gelb“ öffnen und hier die passende Farbe antippen.")
                .font(.captionBrand)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
            ForEach(ReferenceCorrection.colourIDs, id: \.self) { id in
                let row = report.first { $0.id == id }
                HStack(spacing: 10) {
                    Text(colourName(id))
                        .font(.bodyBrand)
                        .foregroundStyle(.white)
                        .frame(width: 80, alignment: .leading)
                    if let row {
                        Text(row.after.map { "dE \(fmt(row.before, 1)) → \(fmt($0, 1))" } ?? "gemessen · dE \(fmt(row.before, 1))")
                            .font(.captionBrand)
                            .monospacedDigit()
                            .secondaryText()
                    } else {
                        Text(done[id] == nil ? "noch nicht gemessen" : "gemessen")
                            .font(.captionBrand)
                            .secondaryText()
                    }
                    Spacer(minLength: 8)
                    Button(done[id] == nil ? "Messen" : "Neu") {
                        Task { await measureColour(id) }
                    }
                    .buttonStyle(LinkButtonStyle(font: .captionBrand))
                    .disabled(measuring || app.cameraBlocker != nil)
                }
            }
            if measuringColour != nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Messe \(colourName(measuringColour ?? "")) … \(progress) von \(colourCount)")
                        .font(.captionBrand)
                        .secondaryText()
                        .monospacedDigit()
                }
            }
            if let colourProblem {
                TipRow(tone: .limit, text: colourProblem)
            }
            if active {
                TipRow(tone: .ok, text: "Farb-Abgleich aktiv. Die Zahlen zeigen, wie weit die Kamera am iPad danebenlag: vorher → mit Abgleich.")
            } else if c.hasColours {
                TipRow(tone: .limit, text: "Die Farbmessungen passen nicht zusammen. Prüfe, ob jeweils die richtige Farbe auf dem iPad lief, und miss die auffälligen neu.")
            } else {
                Text("\(done.count) von 6 Farben gemessen. Der Farb-Abgleich wirkt, sobald alle sechs gemessen sind.")
                    .font(.small)
                    .secondaryText()
            }
            if !done.isEmpty {
                Button("Farbmessungen löschen", role: .destructive) { store.clearColours() }
                    .buttonStyle(LinkButtonStyle())
            }
        }
    }

    // MARK: Ablauf

    /// Mittelt `n` Kameramessungen; nil (mit Meldung in `onProblem`) wenn das nicht klappt.
    private func collect(_ n: Int, onProblem: (String) -> Void) async -> [Double]? {
        var rgbs: [[Double]] = []
        var misses = 0
        progress = 0
        while rgbs.count < n {
            let (reading, message) = await camera.measure()
            if let reading, reading.rgb.count == 3 {
                rgbs.append(reading.rgb)
                progress = rgbs.count
            } else {
                misses += 1
                if let message, message.hasPrefix("Zu hell") {
                    onProblem("Zu hell für die Kamera. Halte das iPhone etwas weiter weg.")
                    return nil
                }
                if misses > 6 {
                    onProblem(message ?? "Die Kamera konnte nicht messen. Versuch es noch einmal.")
                    return nil
                }
            }
        }
        let mean = (0..<3).map { k in rgbs.map { $0[k] }.reduce(0, +) / Double(rgbs.count) }
        let spread = (0..<3).map { k -> Double in
            let v = rgbs.map { $0[k] }
            return ((v.max() ?? 0) - (v.min() ?? 0)) / max(mean[k], 1e-9)
        }
        // Bei Farben ist ein Kanal fast dunkel und rauscht stark: nur die helleren Kanäle prüfen.
        let top = mean.max() ?? 0
        let steady = (0..<3).filter { mean[$0] > top * 0.2 }.map { spread[$0] }.max() ?? 0
        guard top > 0 else {
            onProblem("Die Kamera sieht nichts. Ist das Display an und das Kästchen auf dem Feld?")
            return nil
        }
        if steady > 0.15 {
            onProblem("Die Messungen schwanken stark. Halte das iPhone ruhiger (am besten in einer Halterung) und miss neu.")
            return nil
        }
        return mean
    }

    private func measure() async {
        guard app.cameraBlocker == nil, let profile = app.profiles.profile else { return }
        measuring = true
        problem = nil
        defer { measuring = false }
        await DisplayLink.shared.showAndSettle(.sdr, "W0", target: .pad)
        guard let mean = await collect(count, onProblem: { problem = $0 }) else { return }
        let xyz = profile.xyz(cameraRGB: Vec3(mean[0], mean[1], mean[2]), panel: nil)
        let r = ColourMath.polar(ColourMath.xyzToXY(xyz)).r
        if r > 0.06 {
            problem = "Das sieht nicht nach einer weißen Fläche aus. Zeig ein reines Weiß im Vollbild und miss neu."
            return
        }
        let name = label.trimmingCharacters(in: .whitespaces)
        var c = ReferenceCorrection(cameraRGB: mean, readings: count, label: name.isEmpty ? "Referenz" : name)
        c.colourRGB = store.correction?.colourRGB   // gemessene Farben behalten
        guard c.gains(profile: profile, panel: nil) != nil else {
            problem = "Die Abweichung ist unplausibel groß (mehr als Faktor 2). Prüfe die Referenz und miss neu."
            return
        }
        store.save(c)
        Chime.shared.play()
    }

    private func measureColour(_ id: String) async {
        guard app.cameraBlocker == nil, let profile = app.profiles.profile, let ref = store.correction,
              let want = ReferenceCorrection.colourTarget(id, whiteY: 1) else { return }
        measuring = true
        measuringColour = id
        colourProblem = nil
        defer { measuring = false; measuringColour = nil }
        await DisplayLink.shared.showAndSettle(.sdr, id, target: .pad)
        guard let mean = await collect(colourCount, onProblem: { colourProblem = $0 }) else { return }
        // Grob prüfen, ob die richtige Farbe lief: Farbton (mit Weiß-Abgleich) in der Nähe des Sollwerts.
        let raw = Vec3(mean[0], mean[1], mean[2])
        let xyz = profile.xyz(cameraRGB: ref.apply(raw, profile: profile, panel: nil), panel: nil)
        let seen = ColourMath.polar(ColourMath.xyzToXY(xyz))
        let expected = ColourMath.polar(ColourMath.xyzToXY(want))
        if seen.r < 0.03 {
            colourProblem = "Die Kamera sieht ein Grau, keine Farbe. Läuft auf dem iPad „\(colourName(id))“?"
            return
        }
        if abs(ColourMath.wrap(seen.angle - expected.angle)) > 50 {
            colourProblem = "Das sieht nicht nach \(colourName(id)) aus. Prüfe, ob auf dem iPad die richtige Farbe läuft, und miss neu."
            return
        }
        store.saveColour(id, rgb: mean)
        Chime.shared.play()
    }
}

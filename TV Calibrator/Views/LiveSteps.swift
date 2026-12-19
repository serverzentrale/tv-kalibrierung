import CalibrationKit
import SwiftUI

enum WBKind {
    case gain, offset, fine
}

/// "This TV's readings wobble…" and "Average of 5 readings · latest 42.1 cd/m²  [Restart]".
struct AverageLine: View {
    let reading: LiveReading
    let restart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if reading.jitter >= 0.004 {
                Text("Die Messwerte dieses TVs schwanken um etwa ±\(fmt(reading.jitter * 100)) %, deshalb zeigen die Balken einen Mittelwert.")
                    .font(.small)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .center, spacing: 8) {
                Text("Mittelwert aus \(reading.averaged) Messung\(reading.averaged == 1 ? "" : "en")"
                     + (reading.averaged < reading.need ? " (für einen stabilen Wert braucht es \(reading.need))" : "")
                     + " · zuletzt \(fmt(reading.latestY, reading.latestY < 10 ? 2 : 1)) cd/m²")
                    .font(.small)
                    .monospacedDigit()
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Neu starten", action: restart)
                    .buttonStyle(LinkButtonStyle(font: .captionStrong))
                    .accessibilityHint("Nach dem Ändern einer Einstellung tippen, um die Wirkung schneller zu sehen")
            }
        }
    }
}

/// The step's tips, each one a `TipRow` (to do, on target, at the TV's limit).
struct TipList: View {
    let tips: [(text: String, kind: TipKind)]
    enum TipKind { case todo, ok, done, limit }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(tips.enumerated()), id: \.offset) { _, t in
                TipRow(tone: TipList.tone(t.kind), text: t.text)
            }
        }
    }

    static func tone(_ kind: TipKind) -> TipRow.Tone {
        switch kind {
        case .todo: return .todo
        case .ok, .done: return .ok
        case .limit: return .limit
        }
    }
}

// MARK: - Shared parts of the live steps

/// A big signed reading with a true minus sign: "+3.2%", "−2.1". One decimal below 10, none above.
fileprivate func bigSigned(_ v: Double?, suffix: String = "") -> String {
    guard let v, v.isFinite else { return "–" }
    let digits = abs(v) < 9.95 ? 1 : 0
    return String(format: "%+.\(digits)f", v).replacingOccurrences(of: "-", with: "\u{2212}") + suffix
}

/// One channel of the white balance: "Red  +3.2%" over a centred bar with a green tolerance zone.
fileprivate struct ChannelBalanceRow: View {
    let label: String
    let value: Double?          // fraction, e.g. 0.032 = 3.2% too much
    let colour: Color
    var fullScale = 0.05        // this much fills half the bar
    var tolerance = 0.012
    /// Names this setting for the success chime (Chime); nil: no chime.
    var chime: String? = nil

    var ok: Bool { value.map { abs($0) <= tolerance } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Text(label)
                    .font(.brand(16, .semibold, relativeTo: .headline))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    if ok {
                        Image(systemName: "checkmark")
                            .font(.system(size: 28, weight: .semibold))
                    }
                    Text(bigSigned(value.map { $0 * 100 }, suffix: "%"))
                        .font(.reading(38))
                        .tracking(-1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(ok ? Theme.green : Color.white)
            }
            CentredTrack(value: value, colour: colour, fullScale: fullScale, tolerance: tolerance, ok: ok)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(ok ? "Im Ziel" : bigSigned(value.map { $0 * 100 }, suffix: " Prozent"))
        .onChange(of: value) { _, v in Chime.shared.observe(chime, ok: v.map { abs($0) <= tolerance } ?? false) }
    }
}

/// The centred track: the white target line in the middle, the green tolerance zone around it, and the
/// channel's amount growing left (too little) or right (too much).
fileprivate struct CentredTrack: View {
    let value: Double?
    let colour: Color
    let fullScale: Double
    let tolerance: Double
    let ok: Bool

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let mid = w / 2
            let zone = min(w, max(4, CGFloat(tolerance / fullScale) * mid * 2))
            let off = CGFloat(clamp((value ?? 0) / fullScale, -1, 1)) * mid
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07))
                Rectangle()
                    .fill(Theme.green.opacity(0.16))
                    .frame(width: zone, height: 20)
                    .offset(x: mid - zone / 2)
                if value != nil {
                    if ok {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Theme.green)
                            .frame(width: 8, height: 10)
                            .offset(x: mid - 4)
                    } else {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(colour)
                            .frame(width: max(abs(off), 4), height: 10)
                            .offset(x: off < 0 ? mid + off : mid)
                    }
                }
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: 20)
                    .offset(x: mid - 1)
            }
            .frame(width: w, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(height: 20)
    }
}

/// "Too little · On target · Too much" under the balance bars.
fileprivate struct BalanceScale: View {
    var body: some View {
        HStack(spacing: 0) {
            Text("Zu wenig").secondaryText().frame(maxWidth: .infinity, alignment: .leading)
            Text("Im Ziel").foregroundStyle(Theme.green)
            Text("Zu viel").secondaryText().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.tiny)
        .accessibilityHidden(true)
    }
}

/// One colour-menu control, drawn like the white balance bars: "Saturation  +3.1" over a centred track.
/// The centre line is the target; the bar grows right when it's too much (lower it) and left when it's too
/// little (raise it). Under it, what to do: "Too strong: lower it".
fileprivate struct ColourControlRow: View {
    let label: String
    let value: Double?          // signed error: + too much, − too little
    let colour: Color
    let fullScale: Double       // this much fills half the track
    let tolerance: Double
    var caption: String? = nil
    /// Names this setting for the success chime (Chime); nil: no chime.
    var chime: String? = nil

    var ok: Bool { value.map { abs($0) <= tolerance } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(label)
                    .font(.brand(16, .semibold, relativeTo: .headline))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if ok {
                        Image(systemName: "checkmark")
                            .font(.system(size: 20, weight: .semibold))
                    }
                    Text(bigSigned(value))
                        .font(.reading(30))
                        .tracking(-1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .foregroundStyle(ok ? Theme.green : Color.white)
            }
            CentredTrack(value: value, colour: colour, fullScale: fullScale, tolerance: tolerance, ok: ok)
            if let caption, !ok, value != nil {
                Text(caption)
                    .font(.small)
                    .secondaryText()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(ok ? "Im Ziel" : (caption ?? bigSigned(value)))
        .onChange(of: value) { _, v in Chime.shared.observe(chime, ok: v.map { abs($0) <= tolerance } ?? false) }
    }
}

/// Demo TVs: what the readings are, in place of the video to play.
fileprivate struct DemoNote: View {
    var body: some View {
        Card(hero: true) {
            Text("Demo · simulierte Messwerte")
                .font(.captionStrong)
                .foregroundStyle(Theme.accent)
            Text("Probier die Fernbedienungstasten unten aus.")
                .font(.small)
                .secondaryText()
        }
    }
}

/// Shown until the first reading arrives.
fileprivate struct WaitingForReading: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(Theme.tealBright)
            Text("Starte das Video auf dem TV: Messwerte erscheinen, sobald die Kamera es sieht.")
                .font(.captionBrand)
                .secondaryText()
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 3, 4 + fine-tune: live white balance

struct WhiteBalanceStep: View {
    @ObservedObject var guided: GuidedController
    let kind: WBKind
    let pid: String
    @State private var still: (q: [Double], since: Date)?

    var brand: Brand { guided.tv.brand }
    var suggestion: Int? { kind == .fine ? guided.suggestions[pid] : nil }

    /// "10% grey", "50% grey (92 nits)", "100 nits".
    var greyName: String {
        var s = shortName(Patterns.patch(hdr: guided.hdr, id: pid)?.name ?? pid)
        if let r = s.range(of: "%") { s.replaceSubrange(r, with: " % Grau") }
        return s
    }

    /// What to adjust: "Adjust Red and Blue Gain".
    var instructions: String {
        switch kind {
        case .gain: return "Rot- und Blau-\(brand.gainName) einstellen"
        case .offset: return "Rot- und Blau-\(brand.offsetName) einstellen"
        case .fine:
            if let s = suggestion { return "Rot und Blau am \(s)-%-Regler einstellen" }
            return "Rot und Blau am Regler einstellen, der diesem Grau am nächsten ist"
        }
    }

    var whereText: String {
        kind == .fine ? brand.whiteBalancePath.replacingOccurrences(of: " (auf 2 Punkte stellen)", with: "").replacingOccurrences(of: " › 2 Punkte", with: "") + " › 10 oder 20 Punkte"
            : brand.whiteBalancePath
    }

    /// The reading, when it's for the pattern on screen.
    var valid: LiveReading? {
        guard let r = guided.live.reading, r.mismatch == nil else { return nil }
        return r
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            live
            if guided.tv.isDemo {
                DemoRemote(guided: guided, controls: demoControls)
                    .padding(.top, 4)
            }
            HStack(spacing: 20) {
                Button("Näher geht nicht") {
                    guided.markLimit(kind == .gain ? "bright" : kind == .offset ? "dark" : "fine:\(pid)")
                    next(done: true)
                }
                if kind == .fine && nextGrey(after: pid) != nil {
                    Button("Zurück zur Prüfung") { guided.go(.check) }
                }
            }
            .buttonStyle(LinkButtonStyle())
            VStack(alignment: .leading, spacing: 6) {
                Text("TV-Menü: \(whereText)")
                    .font(.small)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
                if let r = valid {
                    AverageLine(reading: r) { guided.live.restartAverage() }
                }
            }
        }
        .pinnedAction(nextTitle) { next(done: guided.live.reading?.steady ?? false) }
        .onAppear { guided.showLive(pid) }
        .onChange(of: guided.live.reading?.qR) { _, _ in trackStill() }
    }

    /// The instruction, then the white-point target, big: the dot has to land in the centre ring. Then the
    /// video to play (the grey's details when fine-tuning).
    @ViewBuilder var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if kind == .fine {
                Eyebrow(text: "Feinabstimmung \(greyName)")
            }
            Text(instructions)
                .stepTitleStyle()
            Text("Bis beide Balken auf der Linie stehen. Grün nicht verändern.")
                .font(.captionBrand)
                .secondaryText()
        }
        if let r = valid {
            BigWhiteTarget(reading: r)
        }
        if guided.tv.isDemo {
            DemoNote()
        } else if let f = guided.file(pid) {
            PlayFileCard(file: f, mode: guided.mode, compact: true,
                         patch: Patterns.patch(hdr: guided.hdr, id: pid))
        }
        if !guided.tv.isDemo { DisplayCue(mode: guided.mode, key: pid) }
    }

    var nextTitle: String {
        switch kind {
        case .gain: return "Weiter: dunkles Ende"
        case .offset: return "Weiter: Prüfung"
        case .fine: return nextGrey(after: pid) != nil ? "Nächstes Grau" : "Zurück zur Prüfung"
        }
    }

    func nextGrey(after p: String) -> String? {
        let f = guided.plan.fine
        guard let i = f.firstIndex(of: p), i + 1 < f.count else { return nil }
        return f[i + 1]
    }

    /// Moves on. The step is marked done only when it was on target and steady (or at the TV's limit).
    /// Fine-tune works out the grey at call time: the pinned button can outlive this view.
    func next(done: Bool) {
        switch kind {
        case .gain: guided.go(.dark, markDone: done ? .bright : nil)
        case .offset: guided.go(.check, markDone: done ? .dark : nil)
        case .fine:
            let cur = guided.progress.finePid ?? guided.plan.fine[0]
            if let n = nextGrey(after: cur) {
                guided.setFinePid(n)
                guided.showLive(n)
            } else {
                guided.go(.check)
            }
        }
    }

    var demoControls: [(label: String, key: String)] {
        switch kind {
        case .gain: return [("Rot-\(brand.gainName)", "gain:R"), ("Blau-\(brand.gainName)", "gain:B")]
        case .offset: return [("Rot-\(brand.offsetName)", "offset:R"), ("Blau-\(brand.offsetName)", "offset:B")]
        case .fine:
            let p = suggestion ?? Int((Patterns.patch(hdr: guided.hdr, id: pid)?.percent ?? 50).rounded())
            return [("Rot \(p) %", "p20:R:\(p)"), ("Blau \(p) %", "p20:B:\(p)")]
        }
    }

    /// Fine-tune: notice when the bars haven't moved for a minute (maybe the wrong control).
    func trackStill() {
        guard kind == .fine, let r = guided.live.reading, let qR = r.qR, let qB = r.qB else { return }
        if let s = still, abs(s.q[0] - qR) <= 0.006, abs(s.q[1] - qB) <= 0.006 { return }
        still = ([qR, qB], Date())
    }

    @ViewBuilder var live: some View {
        if let e = guided.live.error {
            TipRow(tone: .limit, text: e)
        }
        if let r = guided.live.reading {
            if let m = r.mismatch {
                TipRow(tone: .limit, text: "\(m) Läuft das richtige Video, und zeigt die Kamera auf die Mitte?")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ChannelBalanceRow(label: "Rot", value: r.qR, colour: Theme.red, chime: chimeKey("R"))
                    ChannelBalanceRow(label: "Blau", value: r.qB, colour: Theme.blue, chime: chimeKey("B"))
                    BalanceScale()
                }
                if let stuck = stillNotice(r) {
                    TipRow(tone: .limit, text: stuck)
                }
            }
        } else {
            WaitingForReading()
        }
    }

    /// The success chime's name for one channel of this step: per TV, format, step and grey.
    func chimeKey(_ channel: String) -> String {
        "\(guided.tv.id)|\(guided.mode)|\(kind)|\(pid)|\(channel)"
    }

    /// Fine-tune: the bars haven't moved for a minute, so it may be the wrong control.
    func stillNotice(_ r: LiveReading) -> String? {
        guard kind == .fine, !r.ok, let s = still, Date().timeIntervalSince(s.since) > 60 else { return nil }
        return "Die Balken haben sich seit einer Minute nicht bewegt. Wenn du verstellt hast, ist es vielleicht der falsche Regler: Probier den eine Stufe darüber oder darunter, und wähle ihn dann unter „Der Regler, der dieses Grau bewegt“."
    }

    func tips(_ r: LiveReading) -> [(text: String, kind: TipList.TipKind)] {
        if r.steady { return [("Beide Kanäle sind im Ziel. Behalte diese TV-Einstellungen.", .done)] }
        var out = [wbTip("Rot", r.qR ?? 0), wbTip("Blau", r.qB ?? 0)]
        if kind == .fine, !r.ok, let s = still, Date().timeIntervalSince(s.since) > 60 {
            out.append(("Die Balken haben sich seit einer Minute nicht bewegt. Wenn du verstellt hast, ist es vielleicht der falsche Regler: Probier den eine Stufe darüber oder darunter, und wähle ihn dann unter „Der Regler, der dieses Grau bewegt“.", .limit))
        }
        return out
    }

    func wbTip(_ name: String, _ e: Double) -> (text: String, kind: TipList.TipKind) {
        if abs(e) <= 0.012 { return ("\(name) ist im Ziel", .ok) }
        let clicks = e.isFinite ? clamp(Int((abs(e) / 0.008).rounded()), 1, 10) : 1
        let control: String
        switch kind {
        case .gain: control = "\(name) \(brand.gainName)"
        case .offset: control = "\(name) \(brand.offsetName)"
        case .fine: control = suggestion.map { "\(name) am \($0)-%-Regler" } ?? "\(name) am Mehrpunkt-Regler"
        }
        return ("\(name) ist \(fmt(abs(e) * 100, 0)) % \(e > 0 ? "zu stark" : "zu schwach"): "
                + "\(control) um etwa \(clicks) Klick\(clicks > 1 ? "s" : "") \(e > 0 ? "senken" : "erhöhen") und den Balken beobachten.", .todo)
    }
}

/// The white-point target, as big as the screen allows: where the grey is now (the dot) against D65 (the
/// centre). The main thing to watch while adjusting.
fileprivate struct BigWhiteTarget: View {
    let reading: LiveReading

    var body: some View {
        // Beside its message, so the Red and Blue bars below still fit on screen.
        HStack(alignment: .center, spacing: 16) {
            WhiteTarget(uv: reading.uv, d65: reading.d65uv, ok: reading.ok)
                .frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 6) {
                Text(reading.steady ? "Im Ziel"
                     : reading.ok ? "Im Ring. Ruhig halten …" : "Bring den Punkt in den Ring")
                    .font(.bodyStrong)
                    .foregroundStyle(reading.ok ? Theme.green : Color.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("dE \(fmt(reading.de, 1)) von D65")
                    .font(.small)
                    .monospacedDigit()
                    .secondaryText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weißpunkt-Ziel")
        .accessibilityValue(reading.steady ? "Im Ziel" : "dE \(fmt(reading.de, 1)) von D65")
    }
}

// MARK: - 6. Colours, one at a time

/// One of the six colours: yellow ring when it's the one on screen, a check when done, a minus at the TV's limit.
fileprivate struct ColourChip: View {
    let id: String
    let selected: Bool
    let done: Bool
    let limit: Bool
    let action: () -> Void

    var body: some View {
        let c = Theme.swatch(id)
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(selected ? c.opacity(0.15) : Theme.card)
                    Circle().strokeBorder(selected ? Theme.accent : c, lineWidth: 1.5)
                    if done {
                        Image(systemName: limit ? "minus" : "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(c)
                    } else {
                        Circle().fill(c).frame(width: 5, height: 5)
                    }
                }
                .frame(width: 32, height: 32)
                Text(colourName(id))
                    .font(.micro)
                    .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(colourName(id) + (limit ? ", näher geht es bei diesem TV nicht" : done ? ", fertig" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ColoursStep: View {
    @ObservedObject var guided: GuidedController
    /// "Nächste Farbe" was tapped before this colour got on target: ask whether it's as close as it gets.
    @State private var unfinished: String?

    var current: String {
        guided.progress.colour ?? Patterns.colourIDs.first { !guided.progress.colours.contains($0) } ?? "RED"
    }
    var cms: ColourMenu { guided.tv.colourMenu }

    var body: some View {
        if !guided.tv.colourMenuKnown && !guided.tv.isDemo {
            MenuQuestionCard(tv: guided.tv, colours: true)
        } else {
            colours
        }
    }

    @ViewBuilder var colours: some View {
        let cur = current
        let name = colourName(cur)
        VStack(alignment: .leading, spacing: 12) {
            if guided.tv.isDemo { DemoNote() }
            Text("Bring \(name) auf seinen Ring")
                .stepTitleStyle()
            HStack(alignment: .top, spacing: 0) {
                ForEach(Patterns.colourIDs, id: \.self) { c in
                    ColourChip(id: c, selected: c == cur,
                               done: guided.progress.colours.contains(c),
                               limit: guided.progress.colours.contains(c) && guided.progress.limits.contains(c)) {
                        guided.setColour(c)
                        guided.showLive(c)
                    }
                }
            }
            if guided.latestBefore == nil {
                TipRow(tone: .limit, text: "Mach zuerst die Vorher-Messung, damit die Helligkeit am eigenen Weiß dieses TVs gemessen werden kann.")
            } else if !guided.tv.isDemo, let before = guided.lastSession?.before,
                      let note = GamutCheck.note(Analysis.analyse(before, hdr: guided.hdr), mode: guided.mode, brand: guided.tv.brand) {
                TipRow(tone: .limit, text: note)
            }
            if !guided.tv.isDemo, let f = guided.file(cur) { PlayFileCard(file: f, mode: guided.mode) }
            if !guided.tv.isDemo { DisplayCue(mode: guided.mode, key: cur) }
            liveView(cur)
            if guided.tv.isDemo && cms != .off {
                DemoRemote(guided: guided, controls: cms == .rgbSliders
                           ? [("\(name) Rot", "cms:\(cur):R"), ("\(name) Grün", "cms:\(cur):G"), ("\(name) Blau", "cms:\(cur):B")]
                           : [("\(name) \(guided.tv.brand.cmsNames.hue)", "hsl:\(cur):hue"),
                              ("\(name) \(guided.tv.brand.cmsNames.saturation)", "hsl:\(cur):sat"),
                              ("\(name) \(guided.tv.brand.cmsNames.brightness)", "hsl:\(cur):lum")])
            }
            Button("Näher geht nicht") {
                let c = current
                guided.markLimit(c)
                guided.finishColour(c, done: true)
                show()
            }
            .buttonStyle(LinkButtonStyle())
            VStack(alignment: .leading, spacing: 6) {
                if cms == .off {
                    Text("Für diesen TV sind keine Farbregler eingestellt: Prüfe nur die Farben, oder wähle sein Farbmenü in den Bildschirm-Einstellungen.")
                        .font(.small)
                        .secondaryText()
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("TV-Menü: \(guided.tv.brand.colourMenuPath) › \(name)")
                    .font(.small)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .pinnedAction(isLastColour(cur) ? "Farben abschließen" : "Nächste Farbe") {
            // Worked out at tap time: the pinned button can outlive this colour.
            let c = current
            let onTarget = (guided.live.reading?.id == c && (guided.live.reading?.steady ?? false)) || cms == .off
            if onTarget {
                guided.finishColour(c, done: true)
                show()
            } else {
                unfinished = c
            }
        }
        .confirmationDialog("\(colourName(unfinished ?? cur)) ist noch nicht im Ziel",
                            isPresented: Binding(get: { unfinished != nil }, set: { if !$0 { unfinished = nil } }),
                            titleVisibility: .visible) {
            Button("Weiter: näher geht es bei diesem TV nicht") {
                if let c = unfinished {
                    guided.markLimit(c)
                    guided.finishColour(c, done: true)
                    show()
                }
                unfinished = nil
            }
            Button("Weiter einstellen", role: .cancel) { unfinished = nil }
        } message: {
            Text("Wenn die Regler den Punkt nicht mehr näher an den Ring bringen, ist der TV bei dieser Farbe an seiner Grenze. Das ist normal, und die App vermerkt es im Ergebnis.")
        }
        .onAppear { show() }
    }

    func show() {
        if guided.progress.step == .colours { guided.showLive(current) }
    }

    /// Every other colour is already done.
    func isLastColour(_ c: String) -> Bool {
        Patterns.colourIDs.allSatisfy { $0 == c || guided.progress.colours.contains($0) }
    }

    @ViewBuilder func liveView(_ cur: String) -> some View {
        if let e = guided.live.error {
            TipRow(tone: .limit, text: e)
        }
        if let r = guided.live.reading, r.id == cur {
            if let m = r.mismatch {
                TipRow(tone: .limit, text: "\(m) Läuft das richtige Video, und zeigt die Kamera auf die Mitte?")
            } else {
                if let t = r.tuv {
                    VStack(spacing: 4) {
                        GamutChart(dots: [GamutChart.Dot(id: cur, uv: r.uv, target: t, de: r.de)], hdr: guided.hdr)
                            .frame(maxHeight: 220)
                        Text("Ring: Ziel · Punkt: jetzt · dE \(fmt(r.de, 1))")
                            .font(.small)
                            .monospacedDigit()
                            .secondaryText()
                    }
                    .frame(maxWidth: .infinity)
                }
                controlRows(r, cur)
                AverageLine(reading: r) { guided.live.restartAverage() }
                TipList(tips: tips(r, cur))
            }
        } else {
            WaitingForReading()
        }
    }

    @ViewBuilder func controlRows(_ r: LiveReading, _ cur: String) -> some View {
        let colour = Theme.swatch(cur)
        if cms == .rgbSliders {
            let h = r.rgbHint
            let stuck = r.outOfReach?.channels ?? []
            VStack(spacing: 14) {
                ForEach(Array(["Rot", "Grün", "Blau"].enumerated()), id: \.offset) { j, label in
                    // The hint says how far to move the slider (+ raise); drawn as the error (+ too much).
                    let v: Double? = (h == nil || stuck.contains(["R", "G", "B"][j])) ? nil : -h![j] * 100
                    ColourControlRow(label: label, value: v, colour: colour, fullScale: 20, tolerance: 3,
                                     caption: v.map { $0 > 0 ? "Zu viel: senken" : "Zu wenig: erhöhen" },
                                     chime: chimeKey(cur, label))
                }
                BalanceScale()
            }
            if r.rgbApprox {
                Text("Geschätzt: Die Vorher-Messung hat nicht alle drei Grundfarben erfasst.")
                    .font(.small)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            let n = guided.tv.brand.cmsNames
            VStack(spacing: 14) {
                ColourControlRow(label: n.hue, value: r.hue, colour: colour, fullScale: 10, tolerance: 2,
                                 caption: "Neigt zu \(r.toward.map(colourName) ?? "einer Nachbarfarbe"): \(n.hue) einen Klick verstellen und in die Richtung weitermachen, in der der Balken kleiner wird",
                                 chime: chimeKey(cur, "hue"))
                ColourControlRow(label: n.saturation, value: r.sat, colour: colour, fullScale: 15, tolerance: 3,
                                 caption: (r.sat ?? 0) > 0 ? "Zu kräftig: \(n.saturation) senken" : "Zu blass: \(n.saturation) erhöhen",
                                 chime: chimeKey(cur, "sat"))
                ColourControlRow(label: n.brightness, value: r.lum, colour: colour, fullScale: 25, tolerance: 5,
                                 caption: (r.lum ?? 0) > 0 ? "Zu hell: \(n.brightness) senken" : "Zu dunkel: \(n.brightness) erhöhen",
                                 chime: chimeKey(cur, "lum"))
                BalanceScale()
            }
        }
    }

    /// The success chime's name for one control of one colour: per TV, format, colour and control.
    func chimeKey(_ colour: String, _ control: String) -> String {
        "\(guided.tv.id)|\(guided.mode)|colour|\(colour)|\(control)"
    }

    func tips(_ d: LiveReading, _ cur: String) -> [(text: String, kind: TipList.TipKind)] {
        let name = colourName(cur)
        if d.steady { return [("\(name) ist im Ziel. Gut gemacht.", .done)] }
        var t: [(text: String, kind: TipList.TipKind)] = []
        switch cms {
        case .off:
            return [("An diesem TV gibt es nichts einzustellen; notier dir einfach die Werte.", .ok)]
        case .hsl:
            break                                   // each bar says what to do
        case .rgbSliders:
            guard let h = d.rgbHint else {
                return [("Mach zuerst die Vorher-Messung: Die Hinweise für Rot/Grün/Blau brauchen das Weiß dieses TVs als Bezug.", .todo)]
            }
            let names = ["Rot", "Grün", "Blau"]
            let stuck = (d.outOfReach?.channels ?? []).compactMap { ["R", "G", "B"].firstIndex(of: $0) }
            let order = [0, 1, 2].filter { !stuck.contains($0) }.sorted { abs(h[$0]) > abs(h[$1]) }
            _ = order                               // each bar says what to do
            if let o = d.outOfReach {
                let others = [0, 1, 2].filter { !stuck.contains($0) }.map { names[$0].lowercased() }.joined(separator: " und ")
                t.append(("**Nicht erreichbar:** Für einen exakten Treffer bräuchte \(name) \(stuck.map { names[$0] }.joined(separator: " und ")) unter null. \(name) liegt außerhalb dessen, was \(others) dieses TVs mischen können, deshalb hilft der Regler ab null nicht mehr. Besser als etwa **dE \(fmt(o.bestDE))** wird diese Farbe nicht. Wenn du dort bist, tippe auf **Näher geht nicht**.", .limit))
            }
        }
        if t.isEmpty && d.ok { t.append(("Nah genug – halte ruhig …", .ok)) }
        return t
    }
}

// MARK: - Fine-tune (multipoint) and the point finder

struct FineStep: View {
    @ObservedObject var guided: GuidedController
    /// Keeps the point finder on screen through its second measurement and its result page (where the
    /// user is told to put the controls back), even though the finder's map is ready by then.
    @State private var holdingFinder = false

    var body: some View {
        if !guided.tv.multipointKnown && !guided.tv.isDemo {
            MenuQuestionCard(tv: guided.tv, colours: false)
        } else if guided.tv.multipoint == .none {
            VStack(alignment: .leading, spacing: 10) {
                Text("Feinabstimmung").stepTitleStyle()
                Text("Dieser TV hat nur einen 2-Punkt-Weißabgleich (Bildschirm-Einstellungen), deshalb gibt es außer hellem und dunklem Ende nichts fein abzustimmen.")
                    .font(.bodyBrand)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .pinnedAction("Zurück zur Prüfung") { guided.go(.check) }
        } else if holdingFinder || (!guided.finderReady && !guided.finderSkipped) {
            PointFinderView(guided: guided, holding: $holdingFinder)
        } else {
            FineTuneView(guided: guided)
        }
    }
}

struct FineTuneView: View {
    @ObservedObject var guided: GuidedController

    var current: String { guided.progress.finePid ?? guided.plan.fine[0] }

    var body: some View {
        let cur = current
        let sugg = guided.suggestions
        VStack(alignment: .leading, spacing: 16) {
            WhiteBalanceStep(guided: guided, kind: .fine, pid: cur)
                .id(cur)
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Grautöne")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(guided.plan.fine, id: \.self) { pid in
                            let selected = pid == cur
                            Button {
                                guided.setFinePid(pid)
                                guided.showLive(pid)
                            } label: {
                                Text(shortName(Patterns.patch(hdr: guided.hdr, id: pid)?.name ?? pid)
                                     + (sugg[pid].map { " → TV \($0) %" } ?? "")
                                     + (guided.state.finder.overrides[pid] != nil ? " ✓" : ""))
                                    .font(.captionBrand)
                                    .foregroundStyle(selected ? Color.white : Theme.textSecondary)
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 12)
                                    .background(Capsule().fill(selected ? Theme.surface : Theme.card))
                                    .overlay(Capsule().stroke(selected ? Theme.accent : Theme.hairline,
                                                              lineWidth: selected ? 1.5 : 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
            Card(spacing: 8) {
                if !guided.finderSkipped {
                    HStack(spacing: 8) {
                        Text("Der Regler, der dieses Grau bewegt")
                            .font(.bodyStrong)
                            .foregroundStyle(.white)
                        Spacer(minLength: 4)
                        Picker("Der Regler, der dieses Grau bewegt", selection: Binding(
                            get: { guided.state.finder.overrides[cur] ?? 0 },
                            set: { guided.setOverride(cur, point: $0 == 0 ? nil : $0) })) {
                            Text(sugg[cur].map { "TV \($0) % (gemessen)" } ?? "Gemessen").tag(0)
                            ForEach(Array(stride(from: guided.grid, through: 100, by: guided.grid)), id: \.self) { v in
                                Text("TV \(v) %").tag(v)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.tealBright)
                        .font(.bodyBrand)
                    }
                    Text("Wenn du einen wählst, merkt sich die App das für diesen TV, und die Vorschläge für benachbarte Grautöne passen sich an.")
                        .font(.small)
                        .secondaryText()
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Punktsuche erneut starten") { guided.resetFinder() }
                        .buttonStyle(LinkButtonStyle(font: .captionStrong))
                } else {
                    Text("Wenn sich die Balken nicht bewegen, probier den Regler eine Stufe tiefer oder höher.")
                        .font(.small)
                        .secondaryText()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// One line of the point finder's progress: done (check), happening now (spinner) or still to come (clock).
fileprivate struct FinderStatusRow: View {
    enum Status { case done, active, waiting }
    let text: String
    let state: Status

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.bodyBrand)
                .foregroundStyle(state == .waiting ? Theme.textSecondary : Color.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                switch state {
                case .done:
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                case .active:
                    ProgressView().controlSize(.small).tint(Theme.tealBright)
                case .waiting:
                    Image(systemName: "clock").font(.system(size: 16))
                }
            }
            .foregroundStyle(Theme.tealBright)
            .frame(width: 20, height: 20)
        }
        .frame(minHeight: 48)
    }
}

struct PointFinderView: View {
    @ObservedObject var guided: GuidedController
    /// True from the second measurement until the result page is left: keeps this view on screen.
    @Binding var holding: Bool
    @State private var showingResult = false

    var haveBase: Bool { guided.state.finder.base != nil }

    /// 1: measure as it is, 2: nudge four controls, 3: measure again.
    var step: Int {
        if !haveBase { return 1 }
        return guided.runner.running ? 3 : 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showingResult {
                result
            } else {
                finding
            }
        }
        .pinnedAction(pinnedTitle) { pinnedTap() }
    }

    /// The main action for the state on screen; none while measuring (Cancel is in the page).
    var pinnedTitle: String? {
        if showingResult { return "Mit diesen Punkten fein abstimmen" }
        if guided.runner.running { return nil }
        return haveBase ? "Ich habe die vier Änderungen gemacht – messen" : "Messen (etwa 2½ Minuten)"
    }

    func pinnedTap() {
        if showingResult {
            showingResult = false
            holding = false
            guided.go(.fine)
        } else if guided.runner.running {
            return
        } else if haveBase {
            holding = true
            Task {
                await guided.measureFinder(nudged: true)
                if guided.finderMap.count >= 2 { showingResult = true } else { holding = false }
            }
        } else {
            Task { await guided.measureFinder(nudged: false) }
        }
    }

    @ViewBuilder var result: some View {
        Text("Das bewegt jeder Regler").stepTitleStyle()
        Text("TV-Regler → bewegt das Grau bei")
            .font(.bodyBrand)
            .secondaryText()
        Card(spacing: 4) {
            ForEach(Array(guided.finderMap.enumerated()), id: \.offset) { _, m in
                let shift = m.level - Double(m.point)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "\(m.channel == "R" ? "Rot" : m.channel == "B" ? "Blau" : "TV") \(m.point)")
                        .font(.brand(16, relativeTo: .body))
                        .foregroundStyle(.white)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(verbatim: "→ \(fmt(m.level, 0))%")
                            .font(.brand(17, relativeTo: .body))
                            .foregroundStyle(Theme.tealBright)
                        Text(verbatim: "Verschiebung \(signed(shift, 0))")
                            .font(.tiny)
                            .foregroundStyle(abs(shift) >= 5 ? Theme.limit : Theme.green)
                    }
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
        }
        TipRow(tone: .todo, text: "**Jetzt zurückstellen.** Stell die vier Regler vor der Feinabstimmung wieder auf ihren alten Wert (jeweils −10).")
    }

    var stepOneText: String {
        "Miss die Grautöne so, wie sie sind. Tippe auf Messen und spiel dann **\(guided.finderFile)** auf dem TV ab."
    }

    @ViewBuilder var finding: some View {
        Text(guided.runner.running ? "Suche die Punkte deines TVs" : "Regler deines TVs finden").stepTitleStyle()
        Card(hero: true) {
            Eyebrow(text: "Optional · etwa 6 Minuten")
            Text("Schritt \(step) von 3")
                .font(.cardTitle)
                .tracking(-0.6)
                .foregroundStyle(.white)
            switch step {
            case 1:
                Text(LocalizedStringKey(stepOneText))
                    .font(.bodyBrand)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            case 2:
                Text("Verstell vier Regler im Mehrpunkt-Menü genau wie aufgelistet:")
                    .font(.bodyBrand)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    ForEach(Array(PointFinder.nudges.enumerated()), id: \.offset) { _, n in
                        GridRow {
                            Text(verbatim: "TV-Regler \(n.point) %").foregroundStyle(.white)
                            Text(n.channel == "R" ? "Rot" : "Blau").foregroundStyle(Theme.channel(n.channel))
                            Text(verbatim: "+\(PointFinder.nudge)").foregroundStyle(.white)
                        }
                    }
                }
                .font(.bodyBrand)
                Text("Miss dann noch einmal mit demselben Video. Die App vergleicht beide Messungen und findet jeden Regler.")
                    .font(.captionBrand)
                    .secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            default:
                Text("Miss noch einmal mit demselben Video. Die App vergleicht beide Messungen und findet jeden Regler.")
                    .font(.bodyBrand)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 7) {
                ForEach(1...3, id: \.self) { i in
                    Capsule()
                        .fill(i <= step ? Theme.tealBright : Theme.hairline)
                        .frame(height: 6)
                }
            }
            .accessibilityHidden(true)
        }
        Text("Der „40 %“-Regler eines TVs bewegt oft ein anderes Grau. Das hier findet heraus, wo jeder Regler wirklich wirkt.")
            .font(.captionBrand)
            .secondaryText()
            .fixedSize(horizontal: false, vertical: true)
        if case .failed(let why) = guided.runner.phase {
            TipRow(tone: .limit, text: why)
        }
        if guided.runner.running {
            MeasuringCard(runner: guided.runner, file: guided.finderFile, mode: guided.mode)
        }
        Card(spacing: 0) {
            FinderStatusRow(text: "Grautöne messen, wie sie sind",
                            state: haveBase ? .done : guided.runner.running ? .active : .waiting)
            FinderStatusRow(text: "Vier Regler verstellen (jeweils +\(PointFinder.nudge))",
                            state: step == 3 ? .done : step == 2 ? .active : .waiting)
            FinderStatusRow(text: "Erneut messen und jeden Regler finden",
                            state: step == 3 ? .active : .waiting)
        }
        if guided.runner.running {
            Button("Abbrechen") { guided.runner.cancel() }
                .buttonStyle(SecondaryButtonStyle())
        } else {
            Button("Überspringen: ohne fein abstimmen") { guided.skipFinder() }
                .buttonStyle(LinkButtonStyle())
        }
    }
}

// MARK: - Demo remote

/// Demo TVs only: − / + buttons that stand in for the TV's menus.
struct DemoRemote: View {
    @ObservedObject var guided: GuidedController
    let controls: [(label: String, key: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(controls.enumerated()), id: \.offset) { _, c in
                HStack(spacing: 12) {
                    Text(c.label)
                        .font(.bodyBrand)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    key("\u{2212}", accessibility: "\(c.label) runter") { guided.demoPress([c.key: -1]) }
                    key("+", accessibility: "\(c.label) hoch") { guided.demoPress([c.key: 1]) }
                }
            }
        }
    }

    func key(_ symbol: String, accessibility: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.brand(24, relativeTo: .title2))
                .foregroundStyle(Theme.tealBright)
                .frame(width: 48, height: 44)
                .background(Capsule().fill(Theme.surface))
                .overlay(Capsule().stroke(Theme.tealBright, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
    }
}

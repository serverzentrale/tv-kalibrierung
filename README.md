# TV Kalibrierung

Fernseher mit dem iPhone kalibrieren, auf Deutsch und mit **Referenz-Abgleich**.

**Basiert auf [TV Calibrator by Slidebean](https://github.com/slidebean/tv-calibrator)**, lizenziert unter
[CC BY-NC 4.0](LICENSE). Dies ist eine veränderte, private und nicht kommerzielle Version. Name, Logo und App-Icon
von Slidebean sind nicht Teil der Lizenz und wurden ersetzt. Die ursprüngliche Beschreibung steht in
[README-Slidebean.md](README-Slidebean.md).

## Was geändert wurde

- **Referenz-Abgleich:** Ein Display, das genau auf D65 steht (am besten ein iPad Pro im Referenzmodus), wird
  einmal gemessen. Die Abweichung der iPhone-Kamera wird danach aus allen Messungen herausgerechnet
  (von-Kries-Abgleich im Sensorraum, siehe `CalibrationKit/Sources/CalibrationKit/ReferenceCorrection.swift`).
  So kalibriert man den Fernseher auf die Referenz statt auf ein ungenaues Kameraprofil.
- **Farb-Abgleich:** Zusätzlich die sechs 75-%-Farben am Referenzdisplay messen. Jede Farbe bekommt ihre eigene
  Korrektur (Farbort und Helligkeit); Messungen dazwischen werden nach dem Farbwinkel gemischt und mit der
  Sättigung skaliert, Grautöne bleiben unverändert.
- **Deutsche Oberfläche**, inklusive der Samsung-Menüpfade so, wie sie auf deutschen Samsung-TVs heißen.
- Eigener App-Name („TV Kalibrierung“), eigenes Icon, eigene Bundle-ID, keine Push-Berechtigung (damit sich
  die App mit einem normalen Apple-Account selbst signieren lässt).
- GitHub Actions baut bei jedem Push eine **unsignierte IPA** (Release „neueste“).

## TV-App, iPad-Zentrale und automatische Steuerung

- **`tv-app/`** – Samsung-TV-App (Tizen, `TV-Kalibrierung.wgt` im Release). Spielt die Testbilder in SDR, HDR10
  und HDR10+ als Videos in Dauerschleife (HDR geht in TV-Apps nur über Video). Sucht die iPad-Zentrale selbst im
  WLAN (Port 8787). Ohne iPad: ◀ ▶ Testbild, ▲ ▼ Format, Rot Schnellprüfung, Grün Punktsuche, Gelb andere
  Videoausgabe, Blau Schwarz, OK Übersicht (Verbindung, HDR-Fähigkeiten).
- **iPad** – dieselbe App. Unter „Zentrale & Referenzanzeige“ läuft der Server; TV und iPhone verbinden sich.
  Ziel TV / iPad / beide, Format, Testbild weiter/zurück. Die iPad-Anzeige zeigt dieselben Videos, HDR10 im
  Referenzmodus normgerecht.
- **iPhone** – findet die Zentrale über Bonjour. Die Kalibrierschritte, die Messabläufe (Schnellprüfung,
  Punktsuche) und der Referenz-Abgleich schalten die Testbilder selbst. Im Live-Messgerät eine Leiste zum
  Vergleichen iPad ↔ TV.
- **`tools/make_clips.py`** erzeugt alle Videos (`clips/`), exakt nach `Patterns.swift`; HDR10+ mit eigenen
  ST-2094-40-Metadaten (MaxSCL usw.) in jedem Bild.

### TV-App installieren
1. Am TV: Apps → im Apps-Bereich auf der Fernbedienung **1 2 3 4 5** → Entwicklermodus **an**, IP des PCs eintragen,
   TV neu starten.
2. `TV-Kalibrierung.wgt` aus dem Release laden und mit **Apps2Samsung** (oder Tizen Studio mit Samsung-Zertifikat)
   installieren.
3. App starten, OK drücken: Die Übersicht zeigt, ob das iPad gefunden wurde und was der TV an HDR kann.

## Testbild-Seite (iPad + AirPlay)

`web/index.html` zeigt die Testbilder der App dauerhaft an (ohne YouTube), mit Weiter/Zurück per Tippen und den
Abläufen „Schnellprüfung“ und „Punktsuche“ mit Sync-Blitzen wie in den Videos. Veröffentlicht über GitHub Pages:
https://serverzentrale.github.io/tv-kalibrierung/ (dafür einmal unter Settings → Pages die Quelle „GitHub Actions“
wählen).

## Installieren

1. Unter **Releases → neueste** die Datei `TV-Kalibrierung.ipa` laden.
2. Mit dem eigenen Werkzeug signieren und installieren (z. B. Sideloadly, AltStore oder eigenes Zertifikat).

## Referenz-Abgleich benutzen

1. iPad Pro: Einstellungen → Anzeige & Helligkeit → **Referenzmodus** an. (Andere Apple-Geräte: True Tone und
   Night Shift aus.)
2. Auf dem iPad eine weiße Fläche im Vollbild zeigen, z. B. das Video „SDR 01 – Weiß“.
3. In der App: Startseite → **Referenz-Abgleich** → „Referenz messen“, iPhone 15–30 cm davor.
4. Danach ganz normal den Fernseher kalibrieren. Zur Kontrolle die Referenz im Live-Messgerät messen: Sie
   sollte nahe dE 0 liegen.

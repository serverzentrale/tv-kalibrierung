#!/usr/bin/env python3
"""
Erzeugt die Testbild-Videos für die TV-App und die iPad-Referenzanzeige (Änderung gegenüber TV Calibrator
by Slidebean): für jedes Feld, das die App misst, ein Video in Dauerschleife, und die Abläufe mit
Sync-Blitzen (Schnellprüfung, Punktsuche). Alles exakt nach CalibrationKit/Patterns.swift:

  - Fenster mitten im Bild (31,67 % x 31,67 %, also 10 % der Fläche) auf Schwarz, 1920x1080, 24p.
  - SDR: H.264, BT.709, Videopegel (8 Bit).
  - HDR10: HEVC Main 10, BT.2020, PQ, Mastering P3 / 1000 Nits, MaxCLL 1000 / MaxFALL 400.
    Graustufen als PQ-Code, Farben als P3 mit 100 Nits pro Kanal.
  - HDR10+: wie HDR10, zusätzlich dynamische Metadaten (ST 2094-40, SEI in jedem Bild) mit den echten
    Werten des Bildes (MaxSCL, Durchschnitt, Verteilung), ohne Tone-Mapping-Kurve.

Jedes einzelne Bild wird nur einmal als 1-s-Stück kodiert; Schleifen und Abläufe werden daraus ohne neues
Kodieren zusammengesetzt (alle Stücke beginnen mit einem IDR-Bild und tragen ihre Parameter).

Aufruf (aus dem Repo-Ordner):  python3 tools/make_clips.py [--out clips] [--loop 60]
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np

W, H, FPS = 1920, 1080, 24
X0, Y0, WW, WH = 656, 368, 608, 342          # wie in den Labor-Clips von Slidebean

LEAD, SYNC, HOLD, HDR_COLOUR_HOLD, FINDER_HOLD, TAIL = 10, 6, 7, 12, 5, 4

COLOURS = [("RED", (1, 0, 0)), ("GREEN", (0, 1, 0)), ("BLUE", (0, 0, 1)),
           ("CYAN", (0, 1, 1)), ("MAGENTA", (1, 0, 1)), ("YELLOW", (1, 1, 0))]
DE = {"RED": "Rot", "GREEN": "Grün", "BLUE": "Blau", "CYAN": "Cyan", "MAGENTA": "Magenta", "YELLOW": "Gelb"}


# ---------------------------------------------------------------- Farbmathematik

def prim_matrix(prim, w=(0.3127, 0.3290)):
    P = np.array([[x / y, 1, (1 - x - y) / y] for x, y in prim]).T
    S = np.linalg.solve(P, np.array([w[0] / w[1], 1, (1 - w[0] - w[1]) / w[1]]))
    return P * S


MP3 = prim_matrix([(0.68, 0.32), (0.265, 0.69), (0.15, 0.06)])
M2020 = prim_matrix([(0.708, 0.292), (0.170, 0.797), (0.131, 0.046)])
M1, M2, C1, C2, C3 = 2610 / 16384, 2523 / 4096 * 128, 3424 / 4096, 2413 / 4096 * 32, 2392 / 4096 * 32


def pq_enc(nits):
    y = np.clip(np.asarray(nits, float) / 10000, 0, 1)
    p = y ** M1
    return ((C1 + C2 * p) / (1 + C3 * p)) ** M2


def pq_dec(e):
    p = np.asarray(e, float) ** (1 / M2)
    return 10000 * (np.maximum(p - C1, 0) / (C2 - C3 * p)) ** (1 / M1)


def ycbcr(rgbp, kr, kb, bits):
    r, g, b = rgbp
    y = kr * r + (1 - kr - kb) * g + kb * b
    cb = (b - y) / (2 * (1 - kb))
    cr = (r - y) / (2 * (1 - kr))
    s = 2 ** (bits - 8)
    return (int(round((16 + 219 * y) * s)), int(round((128 + 224 * cb) * s)), int(round((128 + 224 * cr) * s)))


def p3_to_2020(lin):
    return np.linalg.solve(M2020, MP3 @ np.asarray(lin, float))


# ---------------------------------------------------------------- Testbilder (wie Patterns.swift)

class Frame:
    """Ein Bild: Fensterfarbe als Videocode (oder None = schwarz) und die linearen 2020-Werte in Nits (für HDR10+)."""

    def __init__(self, code, lin2020=None):
        self.code = code
        self.lin = None if lin2020 is None else np.asarray(lin2020, float)

    def key(self):
        return "black" if self.code is None else "w%d_%d_%d" % self.code


def sdr_frame(sig):
    return Frame(ycbcr(sig, 0.2126, 0.0722, 8))


def hdr_grey_pq(pq):
    n = float(pq_dec(pq))
    return Frame(ycbcr((pq, pq, pq), 0.2627, 0.0593, 10), (n, n, n))


def hdr_grey_nits(n):
    return Frame(ycbcr(tuple(pq_enc([n, n, n])), 0.2627, 0.0593, 10), (n, n, n))


def hdr_colour(c):
    lin = np.maximum(p3_to_2020(np.array(c, float) * 100), 0)
    return Frame(ycbcr(tuple(pq_enc(lin)), 0.2627, 0.0593, 10), lin)


def catalog():
    """Alle Felder pro Format: (id, deutscher Name, Frame), dazu die Abläufe."""
    sdr, hdr = [], []
    sdr.append(("W0", "100 % Weiß", sdr_frame((1, 1, 1))))
    for p in range(5, 101, 5):
        l = p / 100
        sdr.append((f"G{p}", f"{p} % Grau", sdr_frame((l, l, l))))
    for n, c in COLOURS:
        sdr.append((n, f"{DE[n]} 75 %", sdr_frame(tuple(v * 0.75 for v in c))))
    hdr.append(("W0", "Weiß 100 Nits", hdr_grey_nits(100)))
    for p in range(25, 76, 5):
        n = float(pq_dec(p / 100))
        hdr.append((f"G{p}", f"PQ {p} % Grau ({n:.0f} Nits)", hdr_grey_pq(p / 100)))
    for n, c in COLOURS:
        hdr.append((n, f"{DE[n]} (P3, 100 Nits)", hdr_colour(c)))

    by_id_sdr = {i: f for i, _, f in sdr}
    by_id_hdr = {i: f for i, _, f in hdr}
    black8, black10 = Frame(None), Frame(None)

    def seq(frames_patches, sync_lo, sync_hi, black):
        t = [(black, LEAD), (sync_lo, SYNC), (sync_hi, SYNC), (sync_lo, SYNC)]
        t += frames_patches
        t += [(black, TAIL)]
        return t

    quick_sdr = ["W0", "G20", "G40", "G60", "G80", "G100"] + [n for n, _ in COLOURS]
    quick_hdr = ["W0", "G30", "G40", "G50", "G60", "G70"] + [n for n, _ in COLOURS]
    seqs = {
        "sdr": {
            "QUICK": seq([(by_id_sdr[i], HOLD) for i in quick_sdr], sdr_frame((.3, .3, .3)), sdr_frame((1, 1, 1)), black8),
            "FINDER": seq([(sdr_frame((1, 1, 1)), FINDER_HOLD)] +
                          [(sdr_frame((p / 100,) * 3), FINDER_HOLD) for p in range(10, 101, 5)],
                          sdr_frame((.3, .3, .3)), sdr_frame((1, 1, 1)), black8),
        },
        "hdr": {
            "QUICK": seq([(by_id_hdr[i], HDR_COLOUR_HOLD if i in DE else HOLD) for i in quick_hdr],
                         hdr_grey_nits(25), hdr_grey_nits(200), black10),
            "FINDER": seq([(hdr_grey_nits(100), FINDER_HOLD)] +
                          [(hdr_grey_pq((20 + 2.5 * i) / 100), FINDER_HOLD) for i in range(25)],
                          hdr_grey_nits(25), hdr_grey_nits(200), black10),
        },
    }
    return sdr, hdr, seqs


# ---------------------------------------------------------------- HDR10+ (ST 2094-40) als SEI

class Bits:
    def __init__(self):
        self.v, self.n = 0, 0

    def put(self, value, bits):
        self.v = (self.v << bits) | (int(value) & ((1 << bits) - 1))
        self.n += bits

    def bytes(self):
        pad = (-self.n) % 8
        v = self.v << pad
        return v.to_bytes((self.n + pad) // 8, "big")


def hdr10plus_payload(frame):
    """T.35-Nutzdaten für ein Bild: ein Fenster, MaxSCL/Durchschnitt/Verteilung aus dem Inhalt, keine Kurve."""
    lin = frame.lin if frame.lin is not None else np.zeros(3)
    area = (WW * WH) / (W * H)                     # Anteil der Fensterpixel (10 %)
    maxrgb = float(np.max(lin))
    to_u = lambda nits: max(0, min(100000, int(round(nits * 10))))   # Einheit 0,1 cd/m²
    pct = [1, 5, 10, 25, 50, 75, 90, 95, 99]
    vals = [to_u(maxrgb) if p / 100 > 1 - area else 0 for p in pct]
    b = Bits()
    b.put(0xB5, 8); b.put(0x003C, 16); b.put(0x0001, 16); b.put(4, 8); b.put(1, 8)
    b.put(1, 2)                                     # num_windows
    b.put(1000, 27)                                 # targeted_system_display_maximum_luminance
    b.put(0, 1)                                     # targeted_system_display_actual_peak_luminance_flag
    for c in range(3):
        b.put(to_u(lin[c]), 17)                     # maxscl
    b.put(to_u(maxrgb * area), 17)                  # average_maxrgb
    b.put(len(pct), 4)
    for p, v in zip(pct, vals):
        b.put(p, 7); b.put(v, 17)
    b.put(0, 10)                                    # fraction_bright_pixels
    b.put(0, 1)                                     # mastering_display_actual_peak_luminance_flag
    b.put(0, 1)                                     # tone_mapping_flag
    b.put(0, 1)                                     # color_saturation_mapping_flag
    return b.bytes()


def emulation_prevent(data):
    out, zeros = bytearray(), 0
    for byte in data:
        if zeros >= 2 and byte <= 3:
            out.append(3)
            zeros = 0
        out.append(byte)
        zeros = zeros + 1 if byte == 0 else 0
    return bytes(out)


def sei_nal(payload):
    msg = bytearray([4])                            # payloadType 4: user_data_registered_itu_t_t35
    size = len(payload)
    while size >= 255:
        msg.append(255); size -= 255
    msg.append(size)
    msg += payload
    msg.append(0x80)                                # rbsp_trailing_bits
    return b"\x00\x00\x00\x01" + bytes([0x4E, 0x01]) + emulation_prevent(bytes(msg))


def inject_hdr10plus(annexb, payload):
    """SEI vor jedes erste Slice eines Bildes setzen (Annex B, ein Slice pro Bild)."""
    sei = sei_nal(payload)
    out = bytearray()
    i, n = 0, len(annexb)
    starts = []
    while True:
        j = annexb.find(b"\x00\x00\x01", i)
        if j < 0:
            break
        s = j - 1 if j > 0 and annexb[j - 1] == 0 else j
        starts.append((s, j + 3))
        i = j + 3
    for k, (s, p) in enumerate(starts):
        end = starts[k + 1][0] if k + 1 < len(starts) else n
        nal_type = (annexb[p] >> 1) & 0x3F
        first_slice = nal_type < 32 and (annexb[p + 2] & 0x80)
        if first_slice:
            out += sei
        out += annexb[s:end]
    return bytes(out)


# ---------------------------------------------------------------- Kodieren

def raw_frame(frame, bits):
    dt = np.uint8 if bits == 8 else np.uint16
    black = (16, 128, 128) if bits == 8 else (64, 512, 512)
    y = np.full((H, W), black[0], dt)
    u = np.full((H // 2, W // 2), black[1], dt)
    v = np.full((H // 2, W // 2), black[2], dt)
    if frame.code is not None:
        cy, cu, cv = frame.code
        y[Y0:Y0 + WH, X0:X0 + WW] = cy
        u[Y0 // 2:(Y0 + WH) // 2, X0 // 2:(X0 + WW) // 2] = cu
        v[Y0 // 2:(Y0 + WH) // 2, X0 // 2:(X0 + WW) // 2] = cv
    if bits == 10:
        return y.astype("<u2").tobytes() + u.astype("<u2").tobytes() + v.astype("<u2").tobytes()
    return y.tobytes() + u.tobytes() + v.tobytes()


X265_HDR = ("hdr10=1:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:range=limited:"
            "master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,50):"
            "max-cll=1000,400:keyint=24:min-keyint=24:no-open-gop=1:bframes=0:scenecut=0:log-level=error")


def encode_second(frame, kind, path):
    """Ein Bild als 1-s-Stück (24 Bilder, beginnt mit IDR)."""
    bits = 8 if kind == "sdr" else 10
    data = raw_frame(frame, bits)
    pix = "yuv420p" if bits == 8 else "yuv420p10le"
    base = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", pix, "-s", f"{W}x{H}", "-r", str(FPS),
            "-i", "-"]
    if kind == "sdr":
        cmd = base + ["-c:v", "libx264", "-preset", "medium", "-crf", "12", "-g", "24", "-keyint_min", "24",
                      "-sc_threshold", "0", "-bf", "0", "-pix_fmt", "yuv420p", "-profile:v", "high",
                      "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                      "-color_range", "tv", "-tag:v", "avc1", "-movflags", "+faststart", path]
    else:
        cmd = base + ["-c:v", "libx265", "-preset", "medium", "-crf", "10", "-pix_fmt", "yuv420p10le",
                      "-x265-params", X265_HDR, "-color_primaries", "bt2020", "-color_trc", "smpte2084",
                      "-colorspace", "bt2020nc", "-color_range", "tv", "-tag:v", "hvc1", path]
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for _ in range(FPS):
        p.stdin.write(data)
    p.stdin.close()
    if p.wait() != 0:
        sys.exit("ffmpeg fehlgeschlagen: " + path)
    if kind == "hdr10p":
        es = path + ".hevc"
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-c:v", "copy", "-bsf:v", "hevc_mp4toannexb",
                        "-f", "hevc", es], check=True)
        with open(es, "rb") as f:
            stream = inject_hdr10plus(f.read(), hdr10plus_payload(frame))
        with open(es, "wb") as f:
            f.write(stream)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-r", str(FPS), "-f", "hevc", "-i", es, "-c:v", "copy",
                        "-tag:v", "hvc1", "-color_primaries", "bt2020", "-color_trc", "smpte2084",
                        "-colorspace", "bt2020nc", "-color_range", "tv", path], check=True)
        os.remove(es)


def concat(pieces, path):
    """Stücke ohne neues Kodieren aneinanderhängen. pieces: Liste von (Datei, Sekunden)."""
    lst = path + ".txt"
    with open(lst, "w") as f:
        for p, secs in pieces:
            for _ in range(secs):
                f.write(f"file '{os.path.abspath(p)}'\n")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy",
                    "-movflags", "+faststart", path], check=True)
    os.remove(lst)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="clips")
    ap.add_argument("--loop", type=int, default=60, help="Länge der Einzelbild-Videos in Sekunden")
    ap.add_argument("--only", choices=["sdr", "hdr10", "hdr10p"], action="append")
    a = ap.parse_args()
    sdr, hdr, seqs = catalog()
    kinds = a.only or ["sdr", "hdr10", "hdr10p"]
    cat = {"version": 1, "window": [X0 / W, Y0 / H, WW / W, WH / H], "modes": {}}
    work = tempfile.mkdtemp(prefix="tvk-clips-")
    try:
        for kind in kinds:
            pats = sdr if kind == "sdr" else hdr
            sq = seqs["sdr" if kind == "sdr" else "hdr"]
            outdir = os.path.join(a.out, kind)
            os.makedirs(outdir, exist_ok=True)
            pieces = {}

            def piece(fr):
                k = fr.key()
                if k not in pieces:
                    pth = os.path.join(work, f"{kind}_{k}.mp4")
                    encode_second(fr, kind, pth)
                    pieces[k] = pth
                return pieces[k]

            entries = []
            for pid, name, fr in pats:
                fn = f"{pid}.mp4"
                concat([(piece(fr), a.loop)], os.path.join(outdir, fn))
                entry = {"id": pid, "name": name, "file": f"{kind}/{fn}"}
                if kind == "sdr":
                    entry["ycbcr8"] = fr.code
                entries.append(entry)
                print(kind, pid, flush=True)
            seq_entries = []
            for sid, steps in sq.items():
                fn = f"{sid}.mp4"
                concat([(piece(fr), secs) for fr, secs in steps], os.path.join(outdir, fn))
                seq_entries.append({"id": sid, "file": f"{kind}/{fn}",
                                    "seconds": sum(s for _, s in steps)})
                print(kind, sid, flush=True)
            cat["modes"][kind] = {"patches": entries, "sequences": seq_entries}
        with open(os.path.join(a.out, "catalog.json"), "w") as f:
            json.dump(cat, f, ensure_ascii=False, indent=1)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()

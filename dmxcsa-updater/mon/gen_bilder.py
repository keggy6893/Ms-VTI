# Baut die Monitor-Grafiken (HD + FHD) und schreibt sie als base64 nach bilder.py
import base64, io, os, sys
from PIL import Image, ImageDraw, ImageFont

PLUG = "/home/claude/dmxup/pkg/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater"
sys.path.insert(0, PLUG)
import layout as L

F = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FB = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
RED = (225, 20, 35); DRED = (90, 6, 12); GRN = (70, 215, 120); AMB = (240, 180, 40)
WH = (245, 245, 245); GR = (150, 150, 155); DK = (18, 18, 20); OFF = (60, 60, 66)
KEYC = ((200, 25, 35), (40, 160, 70), (220, 170, 30), (40, 100, 210))


def png(im, pal=True):
    b = io.BytesIO()
    if pal:
        im = im.quantize(colors=128, method=Image.Quantize.FASTOCTREE)
    im.save(b, "PNG", optimize=True)
    return b.getvalue()


def hintergrund(k):
    S = 2 * k  # 2x zeichnen, dann verkleinern (Kantenglaettung)
    W, H = int(1280 * S), int(720 * S)
    P = lambda *v: [int(round(x * S)) for x in v]
    f = lambda s, b=False: ImageFont.truetype(FB if b else F, int(s * S))
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0)); o = ImageDraw.Draw(im)
    x0, y0, x1, y1 = L.PANEL
    o.rectangle(P(x0, y0, x1, y1), fill=(8, 8, 10, 235))
    o.polygon([(x0 * S, y0 * S), ((x0 + 30) * S, y0 * S), (x0 * S, (y0 + 70) * S)], fill=RED)
    o.rectangle(P(x0, y0, x1, y0 + 4), fill=RED); o.rectangle(P(x0, y1 - 4, x1, y1), fill=DRED)
    o.text(P(70, 58), "dmxcsa", font=f(34, True), fill=WH)
    tw = o.textlength("dmxcsa ", font=f(34, True)) / S
    o.text(P(70 + tw, 58), "MONITOR", font=f(34, True), fill=RED)
    o.text(P(72, 100), "Live-Entschlüsselung  ·  aktualisiert alle 2 s", font=f(15), fill=GR)
    # Ring: Skalenstriche + Beschriftung
    import math
    cx, cy = L.RING_C; r = L.RING_R
    for a in range(0, 360, 15):
        t = math.radians(a - 90); r1, r2 = r + 20, r + 27
        o.line([((cx + r1 * math.cos(t)) * S, (cy + r1 * math.sin(t)) * S), ((cx + r2 * math.cos(t)) * S, (cy + r2 * math.sin(t)) * S)], fill=(70, 70, 75), width=int(2 * S))
    o.text(P(cx, cy + 28), "% entschlüsselt", font=f(16), fill=GR, anchor="mm")
    # Kette
    for i in range(4):
        x = L.chain_x(i); y = L.CHAIN_Y; hot = (i == L.CHAIN_HOT)
        o.rounded_rectangle(P(x, y, x + L.CHAIN_W, y + L.CHAIN_H), int(10 * S), fill=(DRED if hot else DK), outline=(RED if hot else OFF), width=int(2 * S))
        o.text(P(x + L.CHAIN_W / 2.0, y + 50), L.CHAIN_SUB[i], font=f(13), fill=GR, anchor="mm")
        if i < 3:
            ax = x + L.CHAIN_W + 5; g = L.CHAIN_GAP
            o.line(P(ax, y + 35, ax + g - 14, y + 35), fill=RED, width=int(3 * S))
            o.polygon(P(ax + g - 14, y + 28, ax + g - 5, y + 35, ax + g - 14, y + 42), fill=RED)
    # Kennzahlen-Zeilen
    for i, t in enumerate(L.ROW_TITEL):
        x, y = L.row_xy(i)
        o.rectangle(P(x, y, x + 4, y + 42), fill=RED)
        o.text(P(x + 16, y + 2), t.upper(), font=f(12, True), fill=GR)
        o.line(P(x + 16, y + 48, x + 380, y + 48), fill=(38, 38, 42), width=max(1, int(S)))
    # Verlauf
    gy = L.HIST_Y
    o.text(P(70, gy), "LETZTE 60 SEKUNDEN", font=f(13, True), fill=GR)
    lx = 1220
    for txt, col in (("Störung", RED), ("Warnung", AMB), ("ok", GRN), ("keine Messung", OFF)):
        w = o.textlength(txt, font=f(13)) / S
        o.text(P(lx - w, gy), txt, font=f(13), fill=GR)
        o.rounded_rectangle(P(lx - w - 18, gy + 2, lx - w - 6, gy + 14), int(2 * S), fill=col)
        lx = lx - w - 34
    o.line(P(70, gy + 74, 1220, gy + 74), fill=(50, 50, 55), width=max(1, int(S)))
    # Tasten
    kx = 70
    for c, t in zip(KEYC, L.KEYS):
        o.rounded_rectangle(P(kx, L.KEYS_Y, kx + 14, L.KEYS_Y + 14), int(3 * S), fill=c)
        o.text(P(kx + 22, L.KEYS_Y + 7), t, font=f(16, True), fill=WH, anchor="lm")
        kx += 230
    return im.resize((int(1280 * k), int(720 * k)), Image.LANCZOS)


def punkt(k, col, d):
    n = int(round(d * k)); S = 8
    im = Image.new("RGBA", (n * S, n * S), (0, 0, 0, 0))
    ImageDraw.Draw(im).ellipse([S, S, n * S - S, n * S - S], fill=col)
    return im.resize((n, n), Image.LANCZOS)


def pille(k, col, rand):
    w, h = int(L.PILL[2] * k), int(L.PILL[3] * k); S = 4
    im = Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0)); o = ImageDraw.Draw(im)
    o.rounded_rectangle([0, 0, w * S - 1, h * S - 1], h * S // 2, fill=col, outline=rand, width=2 * S)
    o.ellipse([int(16 * k * S), int(12 * k * S), int(32 * k * S), int(28 * k * S)], fill=rand)
    return im.resize((w, h), Image.LANCZOS)


bilder = {}
FARBEN = {"g": GRN, "a": AMB, "r": RED, "d": (45, 45, 50)}
PILLEN = {"g": ((16, 60, 32), GRN), "a": ((70, 50, 8), AMB), "r": ((80, 8, 14), RED), "d": ((30, 30, 34), (120, 120, 125))}
for name, k in (("hd", 1.0), ("fhd", 1.5)):
    bilder["bg_%s.png" % name] = png(hintergrund(k))
    for c, col in FARBEN.items():
        bilder["dot_%s_%s.png" % (c, name)] = png(punkt(k, col, L.RING_DOT), False)
        bilder["led_%s_%s.png" % (c, name)] = png(punkt(k, col, 10), False)
    for c, (fill, rand) in PILLEN.items():
        bilder["pill_%s_%s.png" % (c, name)] = png(pille(k, fill, rand), False)

out = ["# -*- coding: utf-8 -*-", "# Grafiken des dmxcsa-Monitors (base64, automatisch erzeugt)", "BILDER = {"]
for n in sorted(bilder):
    b = base64.b64encode(bilder[n]).decode()
    out.append('    "%s": (' % n)
    for i in range(0, len(b), 100):
        out.append('        "%s"' % b[i:i + 100])
    out.append('    ),')
out.append("}")
open(os.path.join(PLUG, "bilder.py"), "w").write("\n".join(out) + "\n")
print("bilder.py:", sum(len(v) for v in bilder.values()) // 1024, "KB binaer,", len(bilder), "Dateien")
# Kontrollbild
bg = hintergrund(1.0); bg.save("/home/claude/dmxup/mon/bg_hd_check.png")

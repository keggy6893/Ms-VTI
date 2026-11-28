# -*- coding: utf-8 -*-
# dmxcsa-Monitor: liest /proc/dmxcsa alle 2 Sekunden und zeigt den Zustand an.
# Python 2 und 3, alle Images (VTI, OpenATV, OpenPLi, Egami, DreamOS).
from __future__ import absolute_import, division, print_function

import os
import re
import time
import base64
import subprocess

PROC = "/proc/dmxcsa"
STATE = "/etc/dmxcsa-updater/state"
UPDATER = "/usr/bin/dmxcsa-update"
UPDLOG = "/etc/dmxcsa-updater/update.log"
MONLOG = "/tmp/dmxcsa-monitor.log"
IMGDIR = "/tmp/dmxcsa-monitor-img"


# ---------------------------------------------------------------- Auslesen (ohne enigma2, testbar)

def _int(m, i=1):
    try:
        return int(m.group(i))
    except Exception:
        return 0


def lese_proc(text=None):
    """/proc/dmxcsa -> dict mit Zaehlern. None, wenn dmxcsa nicht geladen ist."""
    if text is None:
        try:
            with open(PROC) as f:
                text = f.read()
        except Exception:
            return None
    d = {"version": "", "enabled": False, "active": False, "pfad": "", "quelle": "", "ziel": "",
         "scrambled": 0, "descrambled": 0, "no_key": 0, "bytes": 0, "write_errors": 0,
         "pes_ok": 0, "pes_bad": 0, "dropped": 0, "line_kb": "", "delay": "", "delay_ms": "",
         "algo": "", "keys": ""}
    erste = text.split("\n", 1)[0]
    m = re.match(r"\s*dmxcsa\s+([^:]+):", erste)
    if m:
        d["version"] = re.sub(r"\s+", "-", m.group(1).strip())
    d["enabled"] = "enabled=1" in erste
    m = re.search(r"ACTIVE:\s*(.*)$", erste)
    if m:
        d["active"] = True
        d["pfad"] = m.group(1).strip()
        teile = [t.strip() for t in d["pfad"].split("->")]
        d["quelle"] = teile[0] if teile else ""
        d["ziel"] = teile[2] if len(teile) > 2 else ""
    for key in ("scrambled", "descrambled", "no_key", "bytes", "write_errors"):
        m = re.search(r"\b%s=(\d+)" % key, text)
        d[key] = _int(m)
    m = re.search(r"pes starts[^\n]*ok=(\d+)\s+bad=(\d+)", text)
    if m:
        d["pes_ok"], d["pes_bad"] = int(m.group(1)), int(m.group(2))
    m = re.search(r"decoder line:\s*(\d+)\s*KB of\s*(\d+)\s*KB,\s*(\d+)\s*dropped", text)
    if m:
        d["line_kb"] = "%s/%s KB" % (m.group(1), m.group(2))
        d["dropped"] = int(m.group(3))
    m = re.search(r"playback delay:\s*([^\n]+)", text)
    if m:
        d["delay"] = m.group(1).strip()
    m = re.search(r"\n\s*\w+:\s*(\d+)\s*ms\s*\(", text)
    if m:
        d["delay_ms"] = m.group(1)
    m = re.search(r"algo=\d+\s*\(([^)]+)\)", text)
    if m:
        d["algo"] = m.group(1)
    m = re.search(r"keys held:\s*([a-z ]*?)\s{2,}", text)
    if not m:
        m = re.search(r"keys held:\s*([a-z ]+)", text)
    if m:
        d["keys"] = m.group(1).strip()
    return d


PY2 = str is bytes


def txt(x):
    """Text fuer enigma2: Python 2 braucht UTF-8-Bytes (str), Python 3 str."""
    if x is None:
        return ""
    if PY2:
        if isinstance(x, unicode):  # noqa: F821 (nur Python 2)
            return x.encode("utf-8")
        return x if isinstance(x, str) else str(x)
    if isinstance(x, bytes):
        return x.decode("utf-8", "replace")
    return x if isinstance(x, str) else str(x)


def tausender(n):
    return "{:,}".format(int(n)).replace(",", ".")


def prozent(a, b):
    if b <= 0:
        return None
    return 100.0 * a / b


def pct_text(p):
    if p is None:
        return "–"
    if p >= 99.995:
        return "100,00"
    return ("%.2f" % min(p, 99.99)).replace(".", ",")


def groesse(b):
    for e, n in (("GB", 1 << 30), ("MB", 1 << 20), ("KB", 1 << 10)):
        if b >= n:
            return ("%.1f %s" % (b / float(n), e)).replace(".", ",")
    return "%d B" % b


class Auswertung(object):
    """Vergleicht zwei Messungen (2 s) und fuehrt den 60-s-Verlauf."""

    def __init__(self, n=30):
        self.n = n
        self.vorher = None
        self.verlauf = ["-"] * n          # g ok, a Warnung, r Stoerung, - keine Messung
        self.live = None
        self.delta = {}
        self.ereignisse = []

    def neu(self, d, jetzt=None):
        jetzt = jetzt or time.time()
        zust = "-"
        self.live = None
        self.delta = {}
        if d and self.vorher and d.get("version") == self.vorher.get("version"):
            for k in ("scrambled", "descrambled", "no_key", "pes_bad", "write_errors", "dropped", "bytes"):
                self.delta[k] = max(0, d[k] - self.vorher[k])
            if d["active"] and self.delta["scrambled"] > 0:
                self.live = prozent(self.delta["descrambled"], self.delta["scrambled"])
                if self.delta["write_errors"] or self.delta["dropped"]:
                    zust = "r"
                elif self.delta["no_key"] or self.delta["pes_bad"]:
                    zust = "a"
                else:
                    zust = "g"
                if self.live is not None and self.live < 95.0:
                    zust = "r"
            elif d["active"]:
                zust = "g"
            if zust in ("a", "r"):
                t = []
                for k, name in (("no_key", "ohne Schlüssel"), ("pes_bad", "PES fehlerhaft"),
                                ("write_errors", "Schreibfehler"), ("dropped", "Überlauf")):
                    if self.delta.get(k):
                        t.append("+%d %s" % (self.delta[k], name))
                self.ereignis(jetzt, ("STÖRUNG " if zust == "r" else "Warnung ") + ", ".join(t))
        self.vorher = d
        self.verlauf = (self.verlauf + [zust])[-self.n:]
        return zust

    def ereignis(self, jetzt, text):
        zeile = "%s  %s" % (time.strftime("%H:%M:%S", time.localtime(jetzt)), text)
        self.ereignisse = (self.ereignisse + [zeile])[-200:]
        try:
            with open(MONLOG, "a") as f:
                f.write(time.strftime("%Y-%m-%d ", time.localtime(jetzt)) + zeile + "\n")
            if os.path.getsize(MONLOG) > 100000:
                with open(MONLOG) as f:
                    rest = f.readlines()[-300:]
                with open(MONLOG, "w") as f:
                    f.writelines(rest)
        except Exception:
            pass

    def status(self, d):
        """-> (farbe g/a/r/d, text)"""
        if d is None:
            return "d", "NICHT GELADEN"
        if not d["enabled"]:
            return "d", "AUSGESCHALTET"
        if not d["active"]:
            return "d", "NICHT AKTIV"
        letzte = [z for z in self.verlauf[-5:] if z != "-"]
        if "r" in letzte:
            return "r", "STÖRUNG"
        if "a" in letzte:
            return "a", "WARNUNG"
        return "g", "FEHLERFREI"


def updater_info():
    st = {}
    try:
        with open(STATE) as f:
            for z in f:
                if "=" in z:
                    k, v = z.rstrip("\n").split("=", 1)
                    st[k] = v
    except Exception:
        pass
    ver = ""
    try:
        with open(UPDATER) as f:
            for z in f.readlines()[:3]:
                m = re.search(r"dmxcsa-Updater (\d[\d.]*)", z)
                if m:
                    ver = m.group(1)
                    break
    except Exception:
        pass
    return st, ver


def updater_zeile(st, aktiv_version):
    fest = st.get("FEST", "")
    neu = st.get("LATEST", "")
    if fest:
        t = "Auto-Update aus  ·  %s festgehalten" % fest
        if neu and neu != fest:
            t += "  ·  neueste: %s" % neu
        return "a", t
    t = "Auto-Update an"
    if st.get("CHECKED"):
        t += "  ·  zuletzt geprüft %s" % st["CHECKED"][11:16]
    inst = st.get("VERSION", "")
    if inst and aktiv_version and inst != aktiv_version:
        t += "  ·  %s installiert, aktiv nach Neustart" % inst
    return "g", t


def boxname():
    def lies(p):
        try:
            with open(p) as f:
                return f.readline().strip()
        except Exception:
            return ""
    vu = lies("/proc/stb/info/vumodel")
    if vu:
        namen = {"duo4kse": "Duo 4K SE", "duo4k": "Duo 4K", "uno4kse": "Uno 4K SE", "uno4k": "Uno 4K",
                 "ultimo4k": "Ultimo 4K", "solo4k": "Solo 4K", "zero4k": "Zero 4K", "duo2": "Duo²",
                 "solo2": "Solo²", "solose": "Solo SE", "zero": "Zero", "ultimo": "Ultimo", "uno": "Uno"}
        return "VU+ " + namen.get(vu, vu)
    m = lies("/proc/stb/info/model")
    if m in ("one", "two"):
        return "Dreambox " + m.capitalize()
    b = lies("/proc/stb/info/boxtype") or m
    return b or os.uname()[1]


def bilder_bereit():
    """Grafiken aus bilder.py nach /tmp schreiben (einmal pro Start)."""
    try:
        from . import bilder
    except Exception:
        import bilder
    try:
        os.makedirs(IMGDIR)
    except Exception:
        pass
    for n, teile in bilder.BILDER.items():
        p = os.path.join(IMGDIR, n)
        if not os.path.exists(p):
            daten = base64.b64decode("".join(teile) if isinstance(teile, tuple) else teile)
            with open(p + ".tmp", "wb") as f:
                f.write(daten)
            os.rename(p + ".tmp", p)


# ---------------------------------------------------------------- Bildschirm (enigma2)

try:
    from enigma import eTimer, getDesktop, gRGB
    from Screens.Screen import Screen
    from Components.ActionMap import ActionMap
    from Components.Label import Label
    from Components.Pixmap import Pixmap
    from Components.ScrollLabel import ScrollLabel
    E2 = True
except Exception:  # Test ausserhalb von enigma2
    E2 = False

try:
    from . import layout as L
except Exception:
    import layout as L

FARBE = {"g": 0x46d778, "a": 0xf0b428, "r": 0xe11423, "d": 0x2d2d32, "-": 0x2d2d32}
WEISS, GRAU = 0xf5f5f5, 0x96969b


def _k():
    try:
        w = getDesktop(0).size().width()
    except Exception:
        w = 1280
    return (1.5, "fhd") if w >= 1900 else (w / 1280.0, "hd")


def baue_skin():
    k, res = _k()
    s = lambda v: int(round(v * k))
    lbl = ('<widget name="%s" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00%06x" '
           'backgroundColor="#00080809" transparent="1" halign="%s" valign="center" noWrap="1" zPosition="%d" />\n')
    t = '<screen name="DmxcsaMonitor" position="0,0" size="%d,%d" flags="wfNoBorder" backgroundColor="#ff000000">\n' % (s(1280), s(720))
    t += '<ePixmap pixmap="%s/bg_%s.png" position="0,0" size="%d,%d" zPosition="0" alphatest="blend" />\n' % (IMGDIR, res, s(1280), s(720))
    x, y, w, h = L.PILL
    t += '<widget name="pill" position="%d,%d" size="%d,%d" zPosition="1" alphatest="blend" />\n' % (s(x), s(y), s(w), s(h))
    t += lbl % ("pilltext", s(x + 40), s(y), s(w - 50), s(h), s(20), WEISS, "left", 2)
    x, y, w, h = L.BOXINFO
    t += lbl % ("boxinfo", s(x), s(y), s(w), s(h), s(14), GRAU, "right", 2)
    for i in range(L.RING_N):
        px, py = L.ring_xy(i); d = L.RING_DOT
        t += '<widget name="r%d" position="%d,%d" size="%d,%d" zPosition="1" alphatest="blend" />\n' % (i, s(px - d / 2.0), s(py - d / 2.0), s(d), s(d))
    for n, (x, y, w, h), fs, col in (("pct", L.PCT, 44, WEISS), ("pkts", L.PKTS, 15, FARBE["g"]), ("live", L.LIVE, 17, WEISS)):
        t += lbl % (n, s(x), s(y), s(w), s(h), s(fs), col, "center", 2)
    for n, (x, y, w, h), fs, col in (("sender", L.SENDER, 27, WEISS), ("subline", L.SUBLINE, 16, GRAU), ("updline", L.UPDLINE, 15, FARBE["a"])):
        t += lbl % (n, s(x), s(y), s(w), s(h), s(fs), col, "left", 2)
    for i in range(4):
        x = L.chain_x(i)
        t += lbl % ("node%d" % i, s(x + 4), s(L.CHAIN_Y + 8), s(L.CHAIN_W - 8), s(36), s(19), WEISS, "center", 2)
        t += '<widget name="led%d" position="%d,%d" size="%d,%d" zPosition="2" alphatest="blend" />\n' % (i, s(x + L.CHAIN_W - 18), s(L.CHAIN_Y + 8), s(10), s(10))
    for i in range(6):
        x, y = L.row_xy(i)
        t += lbl % ("val%d" % i, s(x + 16), s(y + 16), s(250), s(30), s(23), WEISS, "left", 2)
        t += lbl % ("ext%d" % i, s(x + 200), s(y + 20), s(180), s(24), s(14), GRAU, "right", 2)
    for i in range(L.HIST_N):
        x, w = L.hist_x(i)
        t += ('<widget name="h%d" position="%d,%d" size="%d,%d" font="Regular;10" backgroundColor="#002d2d32" '
              'transparent="0" zPosition="1" />\n') % (i, s(x + 2), s(L.HIST_Y + 70 - L.HIST_H), max(2, s(w - 6)), s(L.HIST_H))
    t += '</screen>'
    return t


if E2:
    def _pix(w, pfad):
        try:
            w.instance.setPixmapFromFile(pfad)
        except Exception:
            try:
                from Tools.LoadPixmap import LoadPixmap
                w.instance.setPixmap(LoadPixmap(pfad))
            except Exception:
                pass

    def _vg(w, rgb):
        try:
            w.instance.setForegroundColor(gRGB(rgb))
            w.instance.invalidate()
        except Exception:
            pass

    def _hg(w, rgb):
        try:
            w.instance.setBackgroundColor(gRGB(rgb))
            w.instance.invalidate()
        except Exception:
            pass

    class DmxcsaText(Screen):
        """Einfaches Textfenster (Fehlerprotokoll / Updater-Status)."""

        def __init__(self, session, titel, text):
            k, res = _k()
            s = lambda v: int(round(v * k))
            self.skin = ('<screen name="DmxcsaText" position="%d,%d" size="%d,%d" flags="wfNoBorder" backgroundColor="#10080809">'
                         '<widget name="titel" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00e11423" backgroundColor="#10080809" transparent="1" />'
                         '<widget name="text" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00f5f5f5" backgroundColor="#10080809" transparent="1" />'
                         '<widget name="hilfe" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#0096969b" backgroundColor="#10080809" transparent="1" halign="right" />'
                         '</screen>') % (s(140), s(90), s(1000), s(540),
                                         s(30), s(20), s(900), s(40), s(28),
                                         s(30), s(75), s(940), s(415), s(17),
                                         s(30), s(500), s(940), s(28), s(15))
            Screen.__init__(self, session)
            self["titel"] = Label(txt(titel))
            self["text"] = ScrollLabel(txt(text))
            self["hilfe"] = Label("▲▼ blättern  ·  OK / EXIT schließen")
            self["actions"] = ActionMap(["OkCancelActions", "DirectionActions"], {
                "ok": self.close, "cancel": self.close,
                "up": self["text"].pageUp, "down": self["text"].pageDown,
                "left": self["text"].pageUp, "right": self["text"].pageDown}, -1)

    class DmxcsaMonitor(Screen):
        def __init__(self, session):
            bilder_bereit()
            self.k, self.res = _k()
            self.skin = baue_skin()
            Screen.__init__(self, session)
            self.aw = Auswertung(L.HIST_N)
            self.cache = {}
            for n in ("pill",) + tuple("r%d" % i for i in range(L.RING_N)) + tuple("led%d" % i for i in range(4)):
                self[n] = Pixmap()
            for n in ("pilltext", "boxinfo", "pct", "pkts", "live", "sender", "subline", "updline") + \
                    tuple("node%d" % i for i in range(4)) + tuple("val%d" % i for i in range(6)) + \
                    tuple("ext%d" % i for i in range(6)) + tuple("h%d" % i for i in range(L.HIST_N)):
                self[n] = Label("")
            self["actions"] = ActionMap(["OkCancelActions", "ColorActions"], {
                "ok": self.close, "cancel": self.close, "red": self.close,
                "green": lambda: self.sicher(self.version), "yellow": lambda: self.sicher(self.protokoll), "blue": lambda: self.sicher(self.updater)}, -1)
            self.timer = eTimer()
            try:
                self.timer.callback.append(self.tick_sicher)
            except AttributeError:
                self.timer_conn = self.timer.timeout.connect(self.tick_sicher)
            self.onLayoutFinish.append(self.start)
            self.onClose.append(self.timer.stop)

        def start(self):
            self.sicher(self.tick)
            self.timer.start(2000, False)

        def sicher(self, fn, *a):
            """Fehler im Monitor duerfen enigma2 nie abstuerzen lassen."""
            try:
                return fn(*a)
            except Exception:
                import traceback
                fehler = traceback.format_exc()
                try:
                    with open(MONLOG, "a") as f:
                        f.write("MONITOR-FEHLER %s\n%s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), fehler))
                except Exception:
                    pass
                try:
                    self["subline"].setText(txt("Anzeigefehler – Details: Gelb (Fehlerprotokoll)"))
                except Exception:
                    pass
                if not getattr(self, "gemeldet", False):
                    self.gemeldet = True
                    self.aw.ereignisse.append(txt("MONITOR-FEHLER: " + fehler.strip().splitlines()[-1]))

        def tick_sicher(self):
            self.sicher(self.tick)

        def img(self, w, name):
            if self.cache.get(w) != name:
                self.cache[w] = name
                _pix(self[w], "%s/%s_%s.png" % (IMGDIR, name, self.res))

        def setz(self, w, text):
            text = txt(text)
            if self.cache.get("t" + w) != text:
                self.cache["t" + w] = text
                self[w].setText(text)

        def farbe(self, w, rgb, hg=False):
            key = ("b" if hg else "f") + w
            if self.cache.get(key) != rgb:
                self.cache[key] = rgb
                (_hg if hg else _vg)(self[w], rgb)

        def sender(self):
            try:
                srv = self.session.nav.getCurrentService()
                n = txt(srv and srv.info() and srv.info().getName() or "")
                # Steuerzeichen der Sendernamen (Hervorhebung) entfernen
                for z in ("\xc2\x86", "\xc2\x87") if PY2 else (u"\x86", u"\x87"):
                    n = n.replace(z, "")
                return n.strip()
            except Exception:
                return ""

        def tick(self):
            d = lese_proc()
            self.aw.neu(d)
            fz, ftext = self.aw.status(d)
            st, uver = updater_info()
            self.img("pill", "pill_" + fz)
            self.setz("pilltext", ftext)
            self.farbe("pilltext", FARBE[fz] if fz != "d" else 0xb4b4b8)
            self.setz("boxinfo", "%s  ·  Updater %s" % (boxname(), uver or "?"))
            self.setz("sender", self.sender() or "–")
            if d is None:
                self.setz("subline", "dmxcsa ist nicht geladen  ·  Grün = installieren / Version wählen")
                for i in range(L.RING_N):
                    self.img("r%d" % i, "dot_d")
                self.setz("pct", "–"); self.setz("pkts", ""); self.setz("live", "")
                for i in range(6):
                    self.setz("val%d" % i, "–"); self.setz("ext%d" % i, "")
            else:
                keys = d["keys"].replace("even", "gerade ✔").replace("odd", "ungerade ✔") if d["keys"] else "–"
                self.setz("subline", "dmxcsa %s   ·   %s   ·   Schlüssel: %s" % (d["version"] or "?", d["algo"] or "–", keys))
                p = prozent(d["descrambled"], d["scrambled"])
                ringf = "g" if p is None or p >= 99.9 else ("a" if p >= 98.0 else "r")
                if fz in ("a", "r"):
                    ringf = fz
                an = 0 if p is None else int(round(L.RING_N * p / 100.0))
                if p is not None and p > 0 and an == 0:
                    an = 1
                for i in range(L.RING_N):
                    self.img("r%d" % i, "dot_" + (ringf if i < an else "d"))
                self.setz("pct", pct_text(p))
                self.setz("pkts", "%s / %s" % (tausender(d["descrambled"]), tausender(d["scrambled"])) if d["scrambled"] else "noch keine verschlüsselten Pakete")
                self.farbe("pkts", FARBE[ringf])
                self.setz("live", "LIVE 2 s:  %s %%" % pct_text(self.aw.live) if self.aw.live is not None else "LIVE 2 s:  –")
                dl = self.aw.delta
                werte = [
                    (tausender(d["no_key"]), "+%d" % dl.get("no_key", 0), "a" if d["no_key"] else "g"),
                    (tausender(d["pes_bad"]), "%s ok" % tausender(d["pes_ok"]), "a" if d["pes_bad"] else "g"),
                    (tausender(d["write_errors"]), "+%d" % dl.get("write_errors", 0), "r" if d["write_errors"] else "g"),
                    (tausender(d["dropped"]), d["line_kb"], "r" if d["dropped"] else "g"),
                    (groesse(d["bytes"]), "", None),
                    (("%s ms" % d["delay_ms"]) if d["delay_ms"] else (d["delay"] or "–"),
                     "automatisch" if "auto" in d["delay"] else ("" if not d["delay"] else d["delay"][:20]), None),
                ]
                for i, (v, e, c) in enumerate(werte):
                    self.setz("val%d" % i, v); self.setz("ext%d" % i, e)
                    self.farbe("val%d" % i, FARBE[c] if c else WEISS)
            # Kette
            aktiv = bool(d and d["active"])
            if aktiv:
                knoten = [d["quelle"] or "–", d["algo"] or "CSA", d["ziel"] or "–", "Decoder"]
            else:
                knoten = ["–", "aus" if d is None or not d["enabled"] else "bereit", "–", "Decoder"]
            for i in range(4):
                self.setz("node%d" % i, knoten[i])
                self.img("led%d" % i, "led_" + ((fz if fz != "d" else "g") if aktiv else "d"))
            # Verlauf
            for i, z in enumerate(self.aw.verlauf):
                self.farbe("h%d" % i, FARBE[z], hg=True)
            # Updater
            uf, ut = updater_zeile(st, d and d["version"])
            self.setz("updline", "⟳  " + ut)
            self.farbe("updline", FARBE[uf])

        def version(self):
            self.close()
            subprocess.Popen("(%s wahl) </dev/null >/dev/null 2>&1 &" % UPDATER, shell=True)

        def protokoll(self):
            zeilen = list(self.aw.ereignisse)
            if not zeilen:
                try:
                    with open(MONLOG) as f:
                        zeilen = [z.rstrip("\n") for z in f.readlines()[-60:]]
                except Exception:
                    pass
            text = "\n".join(reversed(zeilen)) if zeilen else \
                "Keine Fehler aufgezeichnet.\n\nDer Monitor schreibt jede Warnung und Störung hierher\n(gespeichert in %s)." % MONLOG
            self.session.open(DmxcsaText, "Fehlerprotokoll (neueste oben)", text)

        def updater(self):
            try:
                out = subprocess.Popen([UPDATER, "--status"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT).communicate()[0]
                if not isinstance(out, str):
                    out = out.decode("utf-8", "replace")
            except Exception as ex:
                out = "Updater nicht gefunden (%s)" % ex
            namen = {"AKTIV": "dmxcsa aktiv", "AKTIV_VERSION": "läuft", "FEST": "festgehalten", "VERSION": "installiert",
                     "LATEST": "neueste auf GitHub", "PREV": "vorher", "CHECKED": "zuletzt geprüft", "CRON": "Prüfung",
                     "SOURCE": "Quelle", "REBOOT": "Neustart nötig", "INSTALLED": "eingerichtet", "ASKED_FOR": "gefragt für",
                     "ANNOUNCED": "gemeldet"}
            z = []
            for zeile in out.splitlines():
                if "=" in zeile:
                    k, v = zeile.split("=", 1)
                    if k in ("AKTIV", "REBOOT"):
                        v = "ja" if v == "1" else ("nein" if v == "0" else v)
                    z.append("%-20s %s" % (namen.get(k, k) + ":", v or "–"))
                else:
                    z.append(zeile)
            try:
                with open(UPDLOG) as f:
                    log = [l.rstrip("\n") for l in f.readlines()[-12:]]
                z += ["", "Letzte Einträge im Protokoll:"] + log
            except Exception:
                pass
            self.session.open(DmxcsaText, "dmxcsa-Updater – Status", "\n".join(z))

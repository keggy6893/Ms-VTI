# -*- coding: utf-8 -*-
# Ms - OSCam + dmxcsa (VTI, OpenATV, OpenPLi, Egami)
# Oberflaeche im Stil des OSCam-Installationsassistenten (schwarz/rot)
# Python 2.7 / 3.x
from __future__ import absolute_import, print_function

import os
import re
import json
import threading
import subprocess

from enigma import eTimer, getDesktop, gRGB, eSize
from Screens.Screen import Screen
from Screens.MessageBox import MessageBox
from Components.ActionMap import ActionMap
from Components.Label import Label
from Components.Pixmap import Pixmap
from Components.ScrollLabel import ScrollLabel
from Plugins.Plugin import PluginDescriptor

from .core.base import VERSION, STATE_FILE, load_json, read

PLUGIN_PATH = os.path.dirname(os.path.abspath(__file__))
MS_PY = os.path.join(PLUGIN_PATH, "core", "ms.py")
PROGRESS = "/tmp/ms/progress.json"
DMX_STATE = "/etc/ms/dmxcsa.state"

try:
    DESKTOP_W = getDesktop(0).size().width()
except Exception:
    DESKTOP_W = 1280
FHD = DESKTOP_W >= 1900
SCALE = 1.0 if FHD else (DESKTOP_W / 1920.0)
IMG = os.path.join(PLUGIN_PATH, "images", "fhd" if FHD else "hd")

C_RED, C_GREEN, C_WHITE, C_GRAY, C_YELLOW = 0xe31b23, 0x2ecc40, 0xffffff, 0xb4b4b8, 0xf0b419
STATE_COLOR = {"ok": C_GREEN, "fail": C_RED, "pend": C_YELLOW, "warn": C_YELLOW}
STATE_ICON = {"ok": "ok_s.png", "fail": "fail_s.png", "pend": "pend_s.png", "warn": "pend_s.png"}

STEPS = [("ic_box.png", "Box & Netzwerk"), ("ic_db.png", "Sicherung"), ("ic_cloud.png", "OSCam laden"),
         ("ic_list.png", "Config"), ("ic_play.png", "Autostart"), ("ic_chip.png", "dmxcsa"),
         ("ic_done.png", "Neustart")]
SIDE_Y0, SIDE_DY = 160, 105
ROW_Y0, ROW_DY, ROWS = 478, 40, 7
BTN_X = [665, 1065, 1465]


def S(v):
    return int(round(v * SCALE))


def scale_skin(skin):
    if SCALE == 1.0:
        return skin

    def pair(m):
        return '%s="%d,%d"' % (m.group(1), S(int(m.group(2))), S(int(m.group(3))))
    skin = re.sub(r'(position|size)="(\d+),(\d+)"', pair, skin)
    return re.sub(r'font="([^;"]+);(\d+)"', lambda m: 'font="%s;%d"' % (m.group(1), max(12, S(int(m.group(2))))), skin)


def img(name):
    return os.path.join(IMG, name)


def set_pix(widget, name):
    try:
        widget.instance.setPixmapFromFile(img(name))
    except Exception:
        from Tools.LoadPixmap import LoadPixmap
        widget.instance.setPixmap(LoadPixmap(img(name)))
    widget.show()


def set_color(label, rgb):
    try:
        label.instance.setForegroundColor(gRGB(rgb))
    except Exception:
        pass


def build_skin():
    lbl = ('<widget name="%s" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00%s" '
           'backgroundColor="#%s" transparent="1" halign="%s" valign="%s" noWrap="1" zPosition="%d" />\n')
    t = '<screen name="MsScreen" position="0,0" size="1920,1080" flags="wfNoBorder" backgroundColor="#00000000">\n'
    t += '<ePixmap pixmap="%s" position="0,0" size="1920,1080" zPosition="0" />\n' % img("bg.png")
    t += lbl % ("title", 40, 22, 120, 72, 50, "ffffff", "00140808", "left", "center", 2)
    t += lbl % ("title2", 125, 22, 700, 72, 42, "e31b23", "00140808", "left", "center", 2)
    t += lbl % ("hdr1", 1000, 18, 880, 40, 24, "ffffff", "00400a0c", "right", "center", 2)
    t += lbl % ("hdr2", 1000, 58, 880, 40, 22, "b4b4b8", "00400a0c", "right", "center", 2)
    # Seitenleiste
    t += '<widget name="pill" position="35,%d" size="500,62" pixmap="%s" alphatest="blend" zPosition="1" />\n' % (SIDE_Y0 - 6, img("pill.png"))
    for i in range(len(STEPS)):
        y = SIDE_Y0 + i * SIDE_DY
        t += '<widget name="sideicon%d" position="50,%d" size="50,50" alphatest="blend" zPosition="2" />\n' % (i, y)
        t += lbl % ("sidelabel%d" % i, 120, y - 4, 350, 58, 34, "ffffff", "00100808", "left", "center", 3)
        t += '<widget name="sidestate%d" position="480,%d" size="30,30" alphatest="blend" zPosition="3" />\n' % (i, y + 12)
    # Hauptfeld
    t += '<ePixmap pixmap="%s" position="575,125" size="1310,935" alphatest="blend" zPosition="1" />\n' % img("panel.png")
    t += lbl % ("steptitle", 610, 138, 1240, 66, 46, "ffffff", "00180a0b", "left", "center", 3)
    t += '<widget name="box" position="605,215" size="1250,230" alphatest="blend" zPosition="2" />\n'
    t += '<widget name="bigicon" position="630,245" size="170,170" alphatest="blend" zPosition="3" />\n'
    t += lbl % ("head", 830, 228, 1000, 64, 40, "ffffff", "005a0a0e", "left", "center", 4)
    t += ('<widget name="text" position="830,292" size="1000,145" font="Regular;30" foregroundColor="#00ffffff" '
          'backgroundColor="#00400709" transparent="1" halign="left" valign="top" zPosition="4" />\n')
    # Tabelle
    t += '<ePixmap pixmap="%s" position="605,462" size="1250,310" alphatest="blend" zPosition="2" />\n' % img("table.png")
    for i in range(ROWS):
        y = ROW_Y0 + i * ROW_DY
        t += '<widget name="ricon%d" position="630,%d" size="38,38" alphatest="blend" zPosition="3" />\n' % (i, y + 1)
        t += lbl % ("rlabel%d" % i, 685, y - 1, 440, 40, 28, "ffffff", "00141416", "left", "center", 4)
        t += lbl % ("rvalue%d" % i, 1130, y - 1, 520, 40, 28, "ffffff", "00141416", "left", "center", 4)
        t += lbl % ("rstatus%d" % i, 1600, y - 1, 230, 40, 28, "2ecc40", "00141416", "right", "center", 4)
    # Fortschritt (nur waehrend der Installation)
    t += '<widget name="progbg" position="640,780" size="1080,26" pixmap="%s" alphatest="blend" zPosition="3" />\n' % img("prog_bg.png")
    t += '<widget name="progfill" position="640,780" size="1080,26" pixmap="%s" alphatest="blend" zPosition="4" />\n' % img("prog_fill.png")
    t += lbl % ("progpct", 1720, 772, 110, 42, 30, "ffffff", "00141416", "right", "center", 4)
    # Hinweis
    t += '<ePixmap pixmap="%s" position="605,822" size="1250,76" alphatest="blend" zPosition="2" />\n' % img("hint.png")
    t += '<ePixmap pixmap="%s" position="622,835" size="50,50" alphatest="blend" zPosition="3" />\n' % img("info.png")
    t += lbl % ("hint", 690, 824, 1150, 72, 26, "ffffff", "00262628", "left", "center", 4)
    # Tasten
    for i, x in enumerate(BTN_X):
        t += '<ePixmap pixmap="%s" position="%d,940" size="390,72" alphatest="blend" zPosition="2" />\n' % (
            img("btn_red.png" if i == 0 else "btn_dark.png"), x)
        t += lbl % ("btn%d" % i, x, 940, 390, 72, 32, "ffffff", "00aa1218", "center", "center", 3)
    t += '</screen>'
    return scale_skin(t)


# --------------------------------------------------------------------------
# Daten (leichtgewichtig, ohne Aenderungen am System)
# --------------------------------------------------------------------------
def _listening(port):
    hx = ":%04X" % int(port)
    for f in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            for l in open(f).read().splitlines()[1:]:
                p = l.split()
                if p[1].endswith(hx) and p[3] == "0A":
                    return True
        except Exception:
            pass
    return False


def _box_ip():
    try:
        out = subprocess.check_output("ip -4 addr show 2>/dev/null | awk '/inet / && $2 !~ /^127/ {print $2; exit}'",
                                      shell=True).decode("utf-8", "replace")
        return out.split("/")[0].strip()
    except Exception:
        return ""


def _dmx_state():
    d = {}
    for l in read(DMX_STATE).splitlines():
        if "=" in l:
            k, v = l.split("=", 1)
            d[k.strip()] = v.strip()
    return d


def collect():
    st = load_json(STATE_FILE, {})
    name = st.get("name", "oscam")
    pid = read("/var/run/oscam_sr/%s.pid" % name).strip()
    running = bool(pid.isdigit() and os.path.exists("/proc/" + pid))
    if not running:  # andere OSCam (z.B. von VTI gestartet)?
        try:
            out = subprocess.check_output("pidof %s" % name, shell=True).decode().split()
            pid, running = (out[0], True) if out else (pid, False)
        except Exception:
            pass
    proc = read("/proc/dmxcsa")
    first = proc.splitlines()[0] if proc else ""
    m = re.search(r"scrambled=(\d+)\s+descrambled=(\d+)", proc)
    ns = re.findall(r"^nameserver\s+(\S+)", read("/etc/resolv.conf"), re.M)
    return {"state": st, "running": running, "pid": pid, "webif": _listening(8888),
            "dmx_active": "enabled=1" in proc, "dmx_version": (first.split() + ["", ""])[1].rstrip(":"),
            "dmx_algo": "CSA-ALT" in proc, "scr": (int(m.group(1)), int(m.group(2))) if m else None,
            "dmx": _dmx_state(), "dns": " ".join(ns[:2]), "ip": _box_ip(),
            "progress": load_json(PROGRESS, {}) if os.path.exists(PROGRESS) else {}}


def header():
    try:
        from .core import system
        h = system.header_info()
        return ("%s · %s %s" % (h["box"], h["image"], h["image_version"]),
                "%s · Kernel %s" % (h["cpu"], os.uname()[2]))
    except Exception as ex:
        return ("Receiver", "Kernel %s (%s)" % (os.uname()[2], ex))


def detach(cmd):
    """Befehl vom Plugin loesen (laeuft weiter, auch wenn der Screen schliesst)."""
    subprocess.Popen("(%s) </dev/null >/dev/null 2>&1 &" % cmd, shell=True, close_fds=True)


def python_bin():
    for p in ("/usr/bin/python3", "/usr/bin/python"):
        if os.path.exists(p):
            return p
    return "python"


# --------------------------------------------------------------------------
class MsScreen(Screen):
    def __init__(self, session):
        self.skin = build_skin()
        Screen.__init__(self, session)
        self.setTitle("Ms")
        for n in ("title", "title2", "hdr1", "hdr2", "steptitle", "head", "text", "progpct", "hint"):
            self[n] = Label("")
        for n in ("pill", "box", "bigicon", "progbg", "progfill"):
            self[n] = Pixmap()
        for i in range(len(STEPS)):
            self["sideicon%d" % i] = Pixmap()
            self["sidestate%d" % i] = Pixmap()
            self["sidelabel%d" % i] = Label(STEPS[i][1])
        for i in range(ROWS):
            self["ricon%d" % i] = Pixmap()
            for k in ("rlabel", "rvalue", "rstatus"):
                self["%s%d" % (k, i)] = Label("")
        for i, t in enumerate(("Neu installieren", "dmxcsa-Update", "Protokoll")):
            self["btn%d" % i] = Label(t)
        self["title"].setText("Ms")
        self["title2"].setText("OSCam + dmxcsa")
        self["hdr1"].setText("Receiver wird erkannt ...")
        self["actions"] = ActionMap(["OkCancelActions", "ColorActions"], {
            "cancel": self.close, "ok": self.close,
            "red": self.key_red, "green": self.key_green, "yellow": self.key_yellow,
        }, -1)
        self.data = None
        self.timer = eTimer()
        try:
            self.timer.callback.append(self.refresh)
        except AttributeError:
            self.timer_conn = self.timer.timeout.connect(self.refresh)
        self.onLayoutFinish.append(self.layout_done)

    def layout_done(self):
        for i, (ic, _t) in enumerate(STEPS):
            set_pix(self["sideicon%d" % i], ic)
        threading.Thread(target=self._load_header).start()
        self.refresh()
        self.timer.start(2000, False)

    def _load_header(self):
        self.hdr = header()

    def _move_pill(self, i):
        try:
            from enigma import ePoint
            self["pill"].instance.move(ePoint(S(35), S(SIDE_Y0 - 6 + i * SIDE_DY)))
            self["pill"].show()
        except Exception:
            pass

    def _rows(self, rows):
        for i in range(ROWS):
            if i < len(rows):
                st, lab, val, stat = rows[i]
                set_pix(self["ricon%d" % i], STATE_ICON.get(st, "pend_s.png"))
                self["rlabel%d" % i].setText(lab)
                self["rvalue%d" % i].setText(val)
                self["rstatus%d" % i].setText(stat)
                set_color(self["rstatus%d" % i], STATE_COLOR.get(st, C_WHITE))
            else:
                self["ricon%d" % i].hide()
                for k in ("rlabel", "rvalue", "rstatus"):
                    self["%s%d" % (k, i)].setText("")

    def _box(self, kind, icon, head, text):
        set_pix(self["box"], {"ok": "box_green.png", "pend": "box_yellow.png", "fail": "box_red.png"}[kind])
        set_pix(self["bigicon"], icon)
        self["head"].setText(head)
        self["text"].setText(text)

    def refresh(self):
        if getattr(self, "hdr", None):
            self["hdr1"].setText(self.hdr[0])
            self["hdr2"].setText(self.hdr[1])
        d = self.data = collect()
        pr = d["progress"]
        if pr.get("running"):
            self.show_progress(pr)
        else:
            self.show_status(d)

    def show_progress(self, pr):
        step = pr.get("step", 0)
        done = dict((int(a), b) for a, b in pr.get("done", []))
        for i in range(len(STEPS)):
            st = done.get(i)
            if st:
                set_pix(self["sidestate%d" % i], STATE_ICON.get(st, "pend_s.png"))
            else:
                set_pix(self["sidestate%d" % i], "pend_s.png")
        self._move_pill(step)
        self["steptitle"].setText(STEPS[step][1] if step < len(STEPS) else "Installation")
        self._box("pend", STEPS[min(step, len(STEPS) - 1)][0], pr.get("text", "Installation läuft ..."),
                  "Die Installation läuft automatisch.\nBitte NICHTS drücken.\nDeine OSCam-Config bleibt erhalten.")
        self._rows(pr.get("rows", [])[-ROWS:])
        pct = int(pr.get("pct", 0))
        self["progbg"].show()
        try:
            self["progfill"].instance.resize(eSize(S(max(1, 1080 * pct // 100)), S(26)))
        except Exception:
            pass
        self["progfill"].show()
        self["progpct"].setText("%d %%" % pct)
        self["hint"].setText("Am Ende startet die Box ggf. von selbst neu (für dmxcsa).")

    def show_status(self, d):
        self["progbg"].hide()
        self["progfill"].hide()
        self["progpct"].setText("")
        st, dmx, pr = d["state"], d["dmx"], d["progress"]
        installed = bool(st.get("binary"))
        for i in range(len(STEPS)):
            set_pix(self["sidestate%d" % i], "ok_s.png" if installed else "pend_s.png")
        self._move_pill(len(STEPS) - 1)
        self["sidelabel%d" % (len(STEPS) - 1)].setText("Fertig" if installed else "Neustart")
        self["steptitle"].setText("Status")
        reboot = dmx.get("REBOOT") == "1"
        latest, have = dmx.get("LATEST", ""), d["dmx_version"] or dmx.get("VERSION", "")
        rows = []
        rows.append(("ok" if d["running"] else "fail", "OSCam",
                     "%s · PID %s" % (st.get("version", "?"), d["pid"] or "-"), "läuft" if d["running"] else "aus"))
        rows.append(("ok" if d["webif"] else "pend", "Webif", "http://%s:8888" % (d["ip"] or "Box-IP"),
                     "OK" if d["webif"] else "-"))
        rows.append(("ok" if d["dmx_active"] else ("pend" if reboot else "fail"), "dmxcsa",
                     "%s · enabled=%d" % (have or "-", 1 if d["dmx_active"] else 0),
                     "aktiv" if d["dmx_active"] else ("nach Neustart" if reboot else "aus")))
        if d["scr"] and d["scr"][0]:
            pc = 100.0 * d["scr"][1] / d["scr"][0]
            rows.append(("ok", "Entschlüsselt", "{:,} / {:,} ({:.0f} %)".format(d["scr"][1], d["scr"][0], pc).replace(",", "."), "OK"))
        else:
            rows.append(("pend", "Entschlüsselt", "noch kein CSA-ALT-Sender", "-"))
        if reboot:
            rows.append(("pend", "dmxcsa-Update", "%s installiert" % (dmx.get("VERSION") or latest), "Neustart"))
        elif latest and have and latest.lstrip("v") != have.lstrip("v"):
            rows.append(("pend", "dmxcsa-Update", "%s verfügbar" % latest, "kommt nachts"))
        else:
            rows.append(("ok", "dmxcsa-Update", "aktuell%s" % (" (%s)" % latest if latest else ""), "OK"))
        rows.append(("ok" if dmx.get("CRON") else "pend", "Auto-Update",
                     "täglich %s + beim Boot" % dmx["CRON"] if dmx.get("CRON") and dmx["CRON"] != "loop"
                     else "beim Boot + alle 24 h", "an"))
        rows.append(("ok" if d["dns"] else "fail", "Netzwerk/DNS", d["dns"] or "kein DNS", "OK" if d["dns"] else "Fehler"))
        self._rows(rows)
        warn = st.get("warnings") or []
        if pr.get("error"):
            self._box("fail", "ic_fail.png", "Installation nicht vollständig", pr["error"][:160])
        elif not installed:
            self._box("pend", "ic_warn.png", "Noch nicht installiert",
                      "Rote Taste: Ms jetzt installieren.\nDeine vorhandene Config bleibt erhalten.")
        elif d["running"] and (d["dmx_active"] or reboot):
            self._box("ok", "ic_done.png", "Alles läuft",
                      "OSCam ist aktive Cam und startet automatisch.\n"
                      + ("dmxcsa entschlüsselt CSA-ALT (Sky)" if d["dmx_active"] else "dmxcsa wird nach dem Neustart aktiv")
                      + "\nLetzte Update-Prüfung: %s" % (dmx.get("CHECKED") or "-"))
        else:
            self._box("pend", "ic_warn.png", "Bitte prüfen",
                      ("\n".join(warn[:3]) if warn else "OSCam oder dmxcsa läuft nicht.\nProtokoll: gelbe Taste."))
        self["hint"].setText("Update installiert – aktiv nach dem nächsten Neustart (nachts automatisch im Standby)."
                             if reboot else (warn[0] if warn else "Deine OSCam-Config bleibt bei jeder Installation erhalten."))

    # ------------------------------------------------------------ Tasten
    def key_red(self):
        self.session.openWithCallback(self._red_cb, MessageBox,
                                      "Ms jetzt (neu) installieren?\nDeine Config wird gesichert und bleibt erhalten.",
                                      MessageBox.TYPE_YESNO)

    def _red_cb(self, yes):
        if yes:
            detach("%s '%s' install" % (python_bin(), MS_PY))

    def key_green(self):
        detach("/usr/bin/ms-dmxcsa-update --now")
        self["hint"].setText("dmxcsa wird geprüft ... Ergebnis kommt als Meldung.")

    def key_yellow(self):
        self.session.open(MsLogScreen)

    def close(self, *a):
        self.timer.stop()
        Screen.close(self)


class MsLogScreen(Screen):
    skin = scale_skin('''<screen name="MsLogScreen" position="160,90" size="1600,900" flags="wfNoBorder" backgroundColor="#ff000000">
        <ePixmap pixmap="%s" position="0,0" size="1600,900" zPosition="0" />
        <widget name="title" position="150,15" size="850,80" font="Regular;42" foregroundColor="#00ffffff" backgroundColor="#00200a0c" transparent="1" valign="center" zPosition="2" />
        <widget name="keys" position="1000,15" size="560,80" font="Regular;24" foregroundColor="#00b4b4b8" backgroundColor="#00200a0c" transparent="1" halign="right" valign="center" zPosition="2" />
        <widget name="log" position="40,130" size="1520,740" font="Regular;24" foregroundColor="#00ffffff" backgroundColor="#00120a0b" transparent="1" zPosition="2" />
    </screen>''' % img("logbg.png"))

    def __init__(self, session):
        Screen.__init__(self, session)
        txt = []
        for f, n in (("/etc/ms/dmxcsa-update.log", 40), ("/tmp/ms.log", 120)):
            lines = read(f).splitlines()[-n:]
            if lines:
                txt.append("=== %s ===" % f)
                txt.extend(lines)
        self["title"] = Label("Ms Protokoll")
        self["keys"] = Label("Hoch/Runter blättern · OK/Exit schließen")
        self["log"] = ScrollLabel("\n".join(txt) or "Noch kein Protokoll.")
        self["actions"] = ActionMap(["OkCancelActions", "DirectionActions"], {
            "cancel": self.close, "ok": self.close,
            "up": self["log"].pageUp, "down": self["log"].pageDown,
            "left": self["log"].pageUp, "right": self["log"].pageDown,
        }, -1)
        self.onLayoutFinish.append(lambda: self["log"].lastPage())


def main(session, **kwargs):
    session.open(MsScreen)


def Plugins(**kwargs):
    d = "Ms %s: OSCam + dmxcsa (automatisch, mit Auto-Update)" % VERSION
    return [
        PluginDescriptor(name="Ms", description=d, where=PluginDescriptor.WHERE_PLUGINMENU, icon="plugin.png", fnc=main),
        PluginDescriptor(name="Ms", description=d, where=PluginDescriptor.WHERE_EXTENSIONSMENU, fnc=main),
    ]

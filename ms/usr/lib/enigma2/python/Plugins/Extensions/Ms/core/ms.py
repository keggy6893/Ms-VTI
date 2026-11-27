# -*- coding: utf-8 -*-
# Ms: komplette automatische Installation (OSCam + dmxcsa) fuer VTI, OpenATV, OpenPLi, Egami
#   python ms.py install   -> alles automatisch (laeuft nach der ipk-Installation im Hintergrund)
#   python ms.py status    -> JSON fuer die Oberflaeche
from __future__ import print_function, absolute_import

import os
import re
import sys
import json
import time

_here = os.path.dirname(os.path.abspath(__file__))
if os.path.dirname(_here) not in sys.path:
    sys.path.insert(0, os.path.dirname(_here))

from core import installer, system  # noqa: E402
from core.base import log, run, read, write, exists, load_json, save_json, STATE_DIR, STATE_FILE, VERSION  # noqa: E402

try:
    from urllib.request import urlopen  # novermin
    from urllib.parse import urlencode  # novermin
except ImportError:  # Python 2
    from urllib2 import urlopen  # noqa
    from urllib import urlencode  # noqa

PROGRESS = "/tmp/ms/progress.json"
STEPS = ["Box & Netzwerk", "Sicherung", "OSCam laden", "Config", "Autostart", "dmxcsa", "Neustart"]
DMX_MODULES = {  # Box -> Kernel im dmxcsa-Release (nur fuer Klartext-Hinweise)
    "vuduo": "3.9.6", "vusolo": "3.9.6", "vuuno": "3.9.6", "vuultimo": "3.9.6",
    "vuduo2": "3.13.5", "vusolo2": "3.13.5", "vusolose": "3.13.5", "vuzero": "3.13.5",
    "vusolo4k": "3.14.28-1.8", "vuuno4k": "3.14.28-1.12", "vuultimo4k": "3.14.28-1.12",
    "vuzero4k": "4.1.20-1.9", "vuuno4kse": "4.1.20-1.9", "vuduo4klite": "4.1.20-1.9",
    "vuduo4k": "4.1.45-1.17", "vuduo4kse": "4.1.45-1.17",
}


# ------------------------------------------------------------------ Fortschritt
class Progress(object):
    def __init__(self):
        self.d = {"running": True, "step": 0, "steps": STEPS, "done": [], "pct": 0, "text": "",
                  "rows": [], "error": None, "finished": False, "started": time.strftime("%H:%M:%S")}
        self.save()

    def save(self):
        try:
            if not os.path.isdir("/tmp/ms"):
                os.makedirs("/tmp/ms")
            tmp = PROGRESS + ".tmp"
            with open(tmp, "w") as f:
                json.dump(self.d, f)
            os.rename(tmp, PROGRESS)
        except Exception:
            pass

    def step(self, i, text):
        self.d["step"] = i
        self.d["text"] = text
        self.d["pct"] = int(i * 100 / len(STEPS))
        log("[Ms] Schritt %d: %s" % (i + 1, text))
        self.save()

    def ok(self, i, state="ok"):
        self.d["done"] = [x for x in self.d["done"] if x[0] != i] + [[i, state]]
        self.save()

    def row(self, state, label, value, status):
        self.d["rows"] = [r for r in self.d["rows"] if r[1] != label] + [[state, label, value, status]]
        self.save()

    def finish(self, error=None):
        self.d.update({"running": False, "finished": True, "error": error, "pct": 100})
        self.save()


def tv(text, typ=1, timeout=0):
    """Meldung am Fernseher ueber OpenWebif (ohne curl)."""
    for base in ("http://127.0.0.1", "http://127.0.0.1:80"):
        try:
            q = urlencode({"text": text, "type": typ, "timeout": timeout})
            r = urlopen("%s/web/message?%s" % (base, q), timeout=10).read()
            if b"rue" in r:
                return True
        except Exception:
            pass
    return False


def parse_vars(out):
    res = {}
    for l in out.splitlines():
        m = re.match(r"^([A-Z_]+)='(.*)'$", l.strip())
        if m:
            res[m.group(1)] = m.group(2)
    return res


def source_order(info):
    if info["family"] == "vti":
        return ["custom", "friendsforroland"]
    if info["family"] == "oea":
        return ["oea_master", "friendsforroland", "custom"]
    return ["friendsforroland", "custom"]


def softcsa_hinweis(info):
    """dmxcsa uebernimmt nicht, solange SoftCSA arbeitet (openATV 8.0.1 und aelter)."""
    if info.get("image_key") != "openatv" or not info.get("softcsa"):
        return None
    m = re.match(r"(\d+)\.(\d+)", info.get("image_version", ""))
    if m and (int(m.group(1)), int(m.group(2))) >= (8, 1):
        return None
    return "openATV %s nutzt SoftCSA: dmxcsa übernimmt erst ab openATV 8.1" % info.get("image_version", "?")


def vti_arm_vorbereiten(info):
    """Die GitHub-OSCam (ARM) braucht libusb-1.0 und libssl 1.0.0 (VTI hat 1.0.2)."""
    if info["family"] != "vti" or info["arch"] != "arm":
        return
    run("opkg update >/dev/null 2>&1; opkg install libusb-1.0-0", 300)
    for lib in ("libssl", "libcrypto"):
        if not os.path.exists("/usr/lib/%s.so.1.0.0" % lib) and os.path.exists("/usr/lib/%s.so.1.0.2" % lib):
            try:
                os.symlink("/usr/lib/%s.so.1.0.2" % lib, "/usr/lib/%s.so.1.0.0" % lib)
                log("%s.so.1.0.0 -> 1.0.2 angelegt" % lib)
            except Exception as ex:
                log("Link %s fehlgeschlagen: %s" % (lib, ex))


# ------------------------------------------------------------------ Installation
def install():
    p = Progress()
    inst = installer.Installer(cb=lambda ev: None)
    inst.mode = "dmxcsa"
    reboot = False
    try:
        # 1 Box & Netzwerk
        p.step(0, "Box und Netzwerk werden erkannt ...")
        info = system.analyse()
        inst.info = info
        hdr = system.header_info()
        kernel = os.uname()[2]
        p.d["header"] = ["%s · %s %s" % (hdr["box"], hdr["image"], hdr["image_version"]),
                         "%s · Kernel %s" % (hdr["cpu"], kernel)]
        rc, out = run("/usr/bin/ms-netcheck --vars", 120)
        net = parse_vars(out)
        net_ok = net.get("NETSTATUS", "").startswith(("ok", "repariert"))
        p.row("ok" if net_ok else "fail", "Netzwerk", "%s · Router %s" % (net.get("NETDEV", "?"), net.get("GATEWAY", "?")),
              "OK" if net_ok else "Fehler")
        p.row("ok" if net_ok else "fail", "DNS", net.get("DNS") or net.get("NETTEXT", "?"),
              {"ok": "OK", "repariert": "repariert", "repariert_dauerhaft": "eingetragen"}.get(net.get("NETSTATUS"), "Fehler"))
        if not info["suitable"]:
            raise installer.InstallError("; ".join(info["problems"]))
        p.ok(0, "ok" if net_ok else "warn")

        # 2 Sicherung (vorhandene Softcams/Config bleiben, werden nur gesichert)
        p.step(1, "Sicherung der vorhandenen OSCam-Config ...")
        ex = inst.step1_check()
        if ex["found"]:
            inst.step1_decide(False)
        else:
            inst.backup()
        p.row("ok", "Sicherung", os.path.basename(inst.backup_path or "-"), "OK")
        p.ok(1)

        # 3 OSCam laden (VTI: dein GitHub, OE-A: OE-Alliance-Feed, sonst friendsforroland)
        p.step(2, "Passende OSCam wird geladen ...")
        vti_arm_vorbereiten(info)
        inst.settings["source_order"] = source_order(info)
        if not net_ok:
            raise installer.InstallError("Kein Internet: %s" % net.get("NETTEXT", "?"))
        cand = inst.step3_install()
        p.row("ok", "OSCam", "%s · %s" % (inst.bin_version, installer.sources.SOURCE_TITLES.get(cand.source, cand.source)), "geladen")
        p.ok(2)

        # 4 Config
        p.step(3, "Config wird eingerichtet ...")
        inst.step4_files()
        inst.step5_library()
        p.row("ok", "dvbapiau", "au 1 · Gruppen 1-9", "OK")
        p.row("ok", "extended_cw_api", "1", "OK")
        p.ok(3)

        # 5 Autostart + Start
        p.step(4, "OSCam wird als aktive Cam gestartet ...")
        ok, st = inst.step7_start()
        inst.step8_finish()
        p.row("ok" if ok else "fail", "OSCam", "%s · %s" % (inst.bin_version, inst.bin_path), "läuft" if ok else "startet nach Neustart")
        p.ok(4, "ok" if ok else "warn")

        # 6 dmxcsa
        p.step(5, "dmxcsa wird installiert ...")
        hinweis = softcsa_hinweis(info)
        if hinweis:
            inst.warnings.append(hinweis)
        rc, out = run("/usr/bin/ms-dmxcsa-update --install", 900)
        run("/usr/bin/ms-dmxcsa-update --setup-cron", 60)
        dmx = parse_status()
        if rc == 0:
            reboot = True
            p.row("pend", "dmxcsa", dmx.get("VERSION") or dmx.get("LATEST") or "installiert", "nach Neustart")
            p.ok(5)
        elif rc == 2:
            p.row("ok", "dmxcsa", dmx.get("AKTIV_VERSION", "?"), "aktiv")
            p.ok(5)
        else:
            box = info.get("box_id", "")
            soll = DMX_MODULES.get("vu" + box) or DMX_MODULES.get(box)
            dlog = read("/etc/ms/dmxcsa-update.log") + out
            if re.search(r"Download fehlgeschlagen|Download ist leer|Could not resolve|HTTP 40", dlog):
                grund = "Download fehlgeschlagen (Internet/GitHub)"
            elif soll and soll != kernel:
                grund = "Modul gibt es nur für Kernel %s" % soll
            elif re.search(r"kein Modul für Kernel|nicht eindeutig", dlog):
                grund = "kein Modul für diese Box/Kernel %s" % kernel
            else:
                grund = "siehe Protokoll"
            p.row("fail", "dmxcsa", grund, "fehlt")
            p.ok(5, "fail")
            inst.warnings.append("dmxcsa nicht installiert: " + grund)
        p.row("ok", "Auto-Update", "Cron %s" % (dmx.get("CRON") or "?"), "an")

        # 7 Neustart / Abschluss
        p.step(6, "Fertig" if not reboot else "Neustart in 20 Sekunden ...")
        st = load_json(STATE_FILE, {})
        st.update({"ms_version": VERSION, "warnings": inst.warnings, "net": net, "installed_by": "Ms"})
        save_json(STATE_FILE, st)
        text = "Ms: FERTIG\n\nOSCam %s läuft als aktive Cam.\n%s" % (
            inst.bin_version, "\n".join(inst.warnings) if inst.warnings else "Deine Config wurde übernommen.")
        p.ok(6)
        p.finish()
        if reboot:
            tv(text + "\n\ndmxcsa: Die Box startet in 20 Sekunden neu.\nBitte NICHTS drücken.", 1, 20)
            time.sleep(22)
            run(". /usr/lib/dmxcsa-installer/tv.sh; neustart", 120)
        else:
            tv(text + "\n\nMit OK schließen.", 1, 0)
        return 0
    except Exception as ex:
        log("[Ms] FEHLER: %s" % ex)
        p.row("fail", "Fehler", str(ex)[:60], "!")
        p.finish(str(ex))
        tv("Ms: Installation nicht vollständig.\n%s\n\nDeine bisherige Config ist gesichert.\nMit OK schließen." % str(ex)[:200], 3, 0)
        return 2


def parse_status():
    rc, out = run("/usr/bin/ms-dmxcsa-update --status", 30)
    res = {}
    for l in out.splitlines():
        if "=" in l:
            k, v = l.split("=", 1)
            res[k.strip()] = v.strip()
    return res


def status():
    """Alles, was die Oberflaeche anzeigt."""
    st = load_json(STATE_FILE, {})
    hdr = system.header_info()
    inst = installer.Installer()
    inst.name = st.get("name", "oscam")
    svc = inst.service_status() if st.get("binary") else {"running": False, "pid": None, "webif": False}
    dmx = parse_status()
    m = re.search(r"scrambled=(\d+)\s+descrambled=(\d+)", read("/proc/dmxcsa"))
    return {"header": ["%s · %s %s" % (hdr["box"], hdr["image"], hdr["image_version"]),
                       "%s · Kernel %s" % (hdr["cpu"], os.uname()[2])],
            "state": st, "service": svc, "dmxcsa": dmx,
            "descrambled": [int(m.group(2)), int(m.group(1))] if m else None,
            "progress": load_json(PROGRESS, {}) if os.path.exists(PROGRESS) else None}


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "install":
        sys.exit(install())
    print(json.dumps(status(), indent=2, ensure_ascii=False, default=str))

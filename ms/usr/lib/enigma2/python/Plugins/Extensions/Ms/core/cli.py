# -*- coding: utf-8 -*-
# Kommandozeile fuer den OSCam-Installationsassistenten
#   python cli.py analyse|install [--auto] [--remove-existing]|update [--force]|status|restore [datei]|uninstall
from __future__ import print_function

import os
import sys
import json

_here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(_here))
os.environ.setdefault("OSCW_VERBOSE", "")

from core import installer, system  # noqa: E402
from core.base import log, load_json, STATE_FILE, R  # noqa: E402


def out(ev):
    t = ev.get("type")
    if t == "item":
        print(("  [OK] " if ev.get("ok") else "  [!!] ") + ev["text"])
    elif t == "progress" and ev.get("pct") in (0, 25, 50, 75, 100):
        print("  %3d%%  %s" % (ev["pct"], ev.get("text", "")))


def main(argv):
    if not argv:
        print(__doc__ or "analyse|install|update|status|restore|uninstall")
        return 1
    cmd = argv[0]
    inst = installer.Installer(cb=out)
    try:
        if cmd == "versions":
            inst.info = system.analyse()
            for o in inst.step3_options():
                print("%-18s %-34s %-6s %-9s %s%s" % (o["id"], o["title"], o["version"], o["ip"],
                      "OK " if o["available"] else "-- ", o["details"]) + ("  [empfohlen]" if o["recommended"] else ""))
        elif cmd == "analyse":
            print(json.dumps(system.analyse(), indent=2, ensure_ascii=False))
        elif cmd == "install":
            remove = "--remove-existing" in argv
            print("OSCam-Installationsassistent (StreamRelay) - Installation")
            mode = None
            for a in argv:
                if a.startswith("--mode="):
                    mode = a.split("=", 1)[1]
            for a in argv:
                if a.startswith("--source="):   # friendsforroland | oea_master | oea_master_ipv4 | custom
                    inst.settings["source_order"] = [a.split("=", 1)[1]]
            summary = inst.run_all(remove_existing=remove, skip_scripts="--skip-scripts" in argv, mode=mode)
            for text, ok in summary:
                print(("  [OK] " if ok else "  [--] ") + text)
            for w in inst.warnings:
                print("  Hinweis: " + w)
            print("Sicherung: %s" % inst.backup_path)
        elif cmd == "mode":
            if len(argv) < 2:
                print("Aktueller Modus: %s" % inst.mode)
            else:
                ok = inst.switch_mode(argv[1])
                print("Modus jetzt: %s (OSCam %s)" % (argv[1], "läuft" if ok else "startet nach Neustart"))
        elif cmd == "update":
            done, old, new = inst.update(force="--force" in argv)
            print("Update: %s (alt %s, neu %s)" % ("durchgefuehrt" if done else "nicht noetig", old, new))
        elif cmd == "status":
            st = load_json(STATE_FILE, {})
            inst.name = st.get("name", "oscam")
            st["service"] = inst.service_status()
            print(json.dumps(st, indent=2, ensure_ascii=False))
        elif cmd == "restore":
            inst.restore(argv[1] if len(argv) > 1 else None)
            print("Sicherung wiederhergestellt")
        elif cmd == "uninstall":
            uninstall(inst)
            print("OSCam StreamRelay entfernt")
        else:
            print("Unbekannter Befehl: %s" % cmd)
            return 1
    except installer.InstallError as ex:
        print("FEHLER: %s" % ex)
        log("FEHLER: %s" % ex)
        return 2
    return 0


def uninstall(inst):
    st = load_json(STATE_FILE, {})
    inst.name = st.get("name", "oscam")
    if os.path.exists(R(inst.ctl_path)):
        os.system("'%s' stop" % R(inst.ctl_path))
    for p in [st.get("binary"), "/etc/init.d/softcam." + inst.name, "/etc/init.d/oscam-sr",
              "/etc/systemd/system/oscam-sr.service", "/usr/script/oscam_installieren.sh",
              "/usr/script/oscam_autoupdate.sh", "/usr/script/%s_cam.sh" % inst.name.replace("-", "_"),
              inst.ctl_path]:
        if p and os.path.lexists(R(p)):
            os.remove(R(p))
            log("entfernt: %s" % p)
    link = R("/etc/init.d/softcam")
    if os.path.islink(link) and os.readlink(link) == "softcam." + inst.name:
        os.remove(link)
    for lvl in "0123456":
        for l in ("S90oscam-sr", "K90oscam-sr"):
            p = R("/etc/rc%s.d/%s" % (lvl, l))
            if os.path.lexists(p):
                os.remove(p)
    if os.path.exists(R("/etc/oscam_wizard/watchdog.enabled")):
        os.remove(R("/etc/oscam_wizard/watchdog.enabled"))
    # Konfiguration + Sicherungen bleiben bewusst erhalten


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

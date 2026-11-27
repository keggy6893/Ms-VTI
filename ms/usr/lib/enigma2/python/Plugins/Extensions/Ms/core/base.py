# -*- coding: utf-8 -*-
# Ms (OSCam + dmxcsa) - Basisfunktionen, Kern aus dem OSCam-Installationsassistenten
# Python 2.7 / 3.x kompatibel (VTI, DreamOS, OpenATV, OpenPLi, Egami)
from __future__ import print_function, absolute_import

import os
import sys
import time
import json
import subprocess

PY3 = sys.version_info[0] >= 3

# Fuer Tests kann ein Fake-Root gesetzt werden. Auf der Box ist ROOT leer.
ROOT = os.environ.get("OSCW_ROOT", "")

LOGFILE = "/tmp/ms.log"
STATE_DIR = "/etc/ms"
STATE_FILE = STATE_DIR + "/state.json"
SETTINGS_FILE = STATE_DIR + "/settings.json"

PLUGIN_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = "1.0.0"


def R(path):
    """Pfad relativ zum (Test-)Root aufloesen."""
    if not ROOT:
        return path
    if path.startswith(ROOT.rstrip("/") + "/"):
        return path  # bereits aufgeloest
    return os.path.join(ROOT, path.lstrip("/"))


def to_str(data):
    if data is None:
        return ""
    if PY3 and isinstance(data, bytes):
        return data.decode("utf-8", "replace")
    if not PY3 and isinstance(data, unicode):  # noqa: F821
        return data.encode("utf-8")
    return data


def log(msg):
    line = "%s  %s" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg)
    try:
        with open(R(LOGFILE), "a") as f:
            f.write(line + "\n")
    except Exception:
        pass
    if os.environ.get("OSCW_VERBOSE"):
        print(line)


def which(name):
    for d in ("/usr/bin", "/bin", "/usr/sbin", "/sbin", "/usr/local/bin"):
        p = os.path.join(R(d), name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return None


def run(cmd, timeout=300, env=None):
    """Shell-Befehl ausfuehren. Gibt (rc, output) zurueck. Nie Exception."""
    log("$ " + cmd)
    try:
        e = os.environ.copy()
        if ROOT:  # Tests: Fake-Tools (opkg, apt-get ...) des Test-Roots bevorzugen
            e["PATH"] = R("/usr/bin") + ":" + R("/usr/sbin") + ":" + e.get("PATH", "")
        if env:
            e.update(env)
        # Ausgabe in eine Datei statt Pipe: Hintergrundprozesse (Daemons) koennen
        # sonst die Pipe offen halten und Enigma2 blockieren.
        import tempfile
        fd, tmpname = tempfile.mkstemp(prefix="ms_", dir="/tmp")
        outf = os.fdopen(fd, "wb")
        p = subprocess.Popen(cmd, shell=True, stdout=outf, stderr=subprocess.STDOUT,
                             stdin=open(os.devnull, "rb"), env=e, close_fds=True)
        outf.close()
        start = time.time()
        out = []
        while p.poll() is None:
            if time.time() - start > timeout:
                try:
                    p.kill()
                except Exception:
                    pass
                log("   -> Timeout nach %ds" % timeout)
                os.remove(tmpname)
                return 124, ""
            time.sleep(0.05)
        with open(tmpname, "rb") as f:
            out.append(to_str(f.read()))
        os.remove(tmpname)
        txt = "".join(out)
        if txt.strip():
            for l in txt.strip().splitlines()[-15:]:
                log("   | " + l)
        log("   -> rc=%s" % p.returncode)
        return p.returncode, txt
    except Exception as ex:
        log("   -> Fehler: %s" % ex)
        return 1, str(ex)


def read(path, default=""):
    try:
        with open(R(path), "rb") as f:
            return to_str(f.read())
    except Exception:
        return default


def write(path, content, mode=None):
    p = R(path)
    d = os.path.dirname(p)
    if d and not os.path.isdir(d):
        os.makedirs(d)
    data = content
    if PY3 and isinstance(data, str):
        data = data.encode("utf-8")
    with open(p, "wb") as f:
        f.write(data)
    if mode is not None:
        os.chmod(p, mode)


def exists(path):
    return os.path.exists(R(path))


def load_json(path, default=None):
    try:
        return json.loads(read(path)) if exists(path) else (default if default is not None else {})
    except Exception:
        return default if default is not None else {}


def save_json(path, data):
    write(path, json.dumps(data, indent=2, sort_keys=True))


def load_settings():
    """Benutzer-Einstellungen. Wichtig: custom_manifest_url fuer eigenes GitHub."""
    s = {
        "source_order": ["custom", "friendsforroland", "oea_master"],
        "custom_manifest_url": "https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/release/manifest.json",
        "ffr_base": "https://friendsforroland.github.io/oscam/",
        "prefer_emu": False,
        "backup_dir": "",
        "webif_port": 8888,
        "streamrelay_port": 17999,
        # OE-Alliance Softcam-Feed (OSCam-Master wie bei OpenATV)
        "oea_feed": False,   # altes mynonpublic-Skript (ersetzt durch den Spiegel)
        "oea_mirror": "https://raw.githubusercontent.com/SusanOV/softcamfeed/main/oea/",
        "oea_feed_url": "http://updates.mynonpublic.com/oea/feed",
    }
    # 1. Vorgaben im Plugin (z.B. eigene GitHub-Manifest-URL fest eingebaut)
    try:
        with open(os.path.join(PLUGIN_DIR, "default_settings.json")) as f:
            s.update(json.loads(f.read()))
    except Exception:
        pass
    # 2. Box-spezifisch: /etc/oscam_wizard/settings.json (ueberschreibt)
    s.update(load_json(SETTINGS_FILE, {}))
    return s


def free_kb(path):
    try:
        st = os.statvfs(R(path))
        return int(st.f_bavail * st.f_frsize / 1024)
    except Exception:
        return 0

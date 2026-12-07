#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# dmxcsa-release: Ein-Befehl-Veroeffentlichung (gehaertet, ohne Cache-Tanz).
#
# Holt die install.sh von RAW mit Cache-Buster (?cb=<zeit>) - immer frisch, kein
# 5-Min-Cache - mit Wiederhol-Schleife (die Box macht an api.github.com oft
# SSL-Timeouts, RAW geht zuverlaessig). Prueft die erwartete SHA-256 und bricht
# ab, statt die falsche Datei zu signieren. Danach: signieren, selbst pruefen,
# sig + version.txt per API hoch (mit Upload-Wiederholung).
#
# Aufruf:
#   python3 dmxcsa-release.py 1.0.84                 (holt + signiert + veroeffentlicht)
#   python3 dmxcsa-release.py 1.0.84 8a0b2883        (signiert NUR, wenn sha256 so beginnt)
#
# Voraussetzungen auf der Box: python3, openssl, privater Schluessel + GitHub-Token.
import sys, os, json, base64, subprocess, hashlib, urllib.request, time

REPO = "keggy6893/Ms-VTI"
DIR  = "dmxcsa-updater"
KEYDIR = "/home/root/dmxcsa-key"
PRIV = KEYDIR + "/dmxcsa_priv.pem"
PUB  = KEYDIR + "/dmxcsa_pub.pem"
TOKEN_FILE = KEYDIR + "/github-token.txt"

API = "https://api.github.com/repos/%s/contents/%s" % (REPO, DIR)
RAW = "https://raw.githubusercontent.com/%s/main/%s" % (REPO, DIR)

def die(m):
    print("\n  FEHLER: %s\n" % m); sys.exit(1)

def hdr(raw=False):
    h = {"Authorization": "Bearer " + TOKEN, "User-Agent": "dmxcsa-release"}
    h["Accept"] = "application/vnd.github.raw" if raw else "application/vnd.github+json"
    return h

def http(url, data=None, method=None, raw=False):
    h = hdr(raw)
    if data is not None:
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, method=method, headers=h)
    return urllib.request.urlopen(req, timeout=40).read()

if len(sys.argv) < 2:
    die("Version angeben, z. B.:  python3 dmxcsa-release.py 1.0.84 [sha-prefix]")
VER = sys.argv[1].strip().lstrip("vV")
WANT_SHA = sys.argv[2].strip().lower() if len(sys.argv) > 2 else ""

for p in (PRIV, PUB, TOKEN_FILE):
    if not os.path.isfile(p):
        die("fehlt: %s" % p)
TOKEN = open(TOKEN_FILE).read().strip()
if not TOKEN:
    die("Token-Datei ist leer: %s" % TOKEN_FILE)

print("\n  dmxcsa-release  ->  Version %s" % VER)
print("  ----------------------------------")

# 1) install.sh holen - von RAW mit Cache-Buster (die Box erreicht RAW zuverlaessig;
#    api.github.com macht hier oft SSL-Handshake-Timeouts). ?cb=<zeit> -> immer frisch,
#    kein 5-Min-Cache. Mit Wiederhol-Schleife gegen fluechtige Timeouts.
sh = None
for versuch in (1, 2, 3, 4, 5):
    try:
        url = RAW + "/install.sh?cb=%d" % int(time.time())
        req = urllib.request.Request(url, headers={"User-Agent": "dmxcsa-release"})
        sh = urllib.request.urlopen(req, timeout=40).read()
        break
    except Exception as e:
        if versuch == 5:
            die("install.sh konnte nicht geladen werden (%s). Internet/DNS der Box pruefen." % e)
        print("  ... Laden Versuch %d fehlgeschlagen (%s), neuer Versuch" % (versuch, e))
        time.sleep(2)
have = hashlib.sha256(sh).hexdigest()
open("/tmp/rel_install.sh", "wb").write(sh)
print("  install.sh geladen (API): %d Bytes  sha256 %s..." % (len(sh), have[:12]))

# 1b) Sicherheitsnetz: nur signieren, wenn die erwartete sha passt
if WANT_SHA and not have.startswith(WANT_SHA):
    die("sha passt NICHT (erwartet %s..., bekommen %s...).\n"
        "  -> Die neue install.sh ist auf GitHub noch nicht da. Erst hochladen, dann erneut starten."
        % (WANT_SHA, have[:len(WANT_SHA)]))

# 2) signieren + selbst pruefen
if subprocess.call(["openssl", "dgst", "-sha256", "-sign", PRIV, "-out", "/tmp/rel.sig", "/tmp/rel_install.sh"]) != 0:
    die("Signieren fehlgeschlagen (openssl)")
if subprocess.call(["openssl", "dgst", "-sha256", "-verify", PUB, "-signature", "/tmp/rel.sig", "/tmp/rel_install.sh"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) != 0:
    die("Signatur-Selbsttest fehlgeschlagen")
sig = open("/tmp/rel.sig", "rb").read()
print("  signiert und geprueft: Signatur gueltig (%d Bytes)" % len(sig))

# 3) per GitHub-API hochladen (install.sh.sig + version.txt) mit kleiner Wiederhol-Logik
def put(path, content_bytes, msg):
    url = API + "/" + path
    for versuch in (1, 2, 3):
        sha = None
        try:
            cur = json.loads(http(url + "?ref=main"))
            sha = cur.get("sha")
        except Exception:
            pass
        body = {"message": msg, "content": base64.b64encode(content_bytes).decode(), "branch": "main"}
        if sha:
            body["sha"] = sha
        try:
            http(url, data=json.dumps(body).encode(), method="PUT")
            print("  hochgeladen: %s" % path)
            return
        except Exception as e:
            if versuch == 3:
                die("Upload von %s nach 3 Versuchen fehlgeschlagen: %s" % (path, e))
            print("  ... %s Versuch %d fehlgeschlagen (%s), neuer Versuch" % (path, versuch, e))

put("install.sh.sig", sig, "Release %s: Signatur (dmxcsa-release)" % VER)
put("version.txt", (VER + "\n").encode(), "Release %s (dmxcsa-release)" % VER)

print("\n  FERTIG  ->  %s ist signiert veroeffentlicht.\n" % VER)

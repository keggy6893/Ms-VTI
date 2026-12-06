#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# dmxcsa-release: Ein-Befehl-Veroeffentlichung.
# Holt die aktuelle install.sh von GitHub, signiert sie mit dem privaten Schluessel
# auf der Box und laedt install.sh.sig + version.txt per GitHub-API hoch.
# Aufruf:  python3 dmxcsa-release.py 1.0.81
#
# Voraussetzungen auf der Box: python3, openssl, der private Schluessel und ein
# GitHub-Token (fine-grained oder classic mit repo/contents-write).
import sys, os, json, base64, subprocess, hashlib, urllib.request

REPO = "keggy6893/Ms-VTI"
DIR  = "dmxcsa-updater"
KEYDIR = "/home/root/dmxcsa-key"
PRIV = KEYDIR + "/dmxcsa_priv.pem"
PUB  = KEYDIR + "/dmxcsa_pub.pem"
TOKEN_FILE = KEYDIR + "/github-token.txt"

RAW = "https://raw.githubusercontent.com/%s/main/%s" % (REPO, DIR)
API = "https://api.github.com/repos/%s/contents/%s" % (REPO, DIR)

def die(m):
    print("\n  FEHLER: %s\n" % m); sys.exit(1)

def hdr():
    return {"Authorization": "Bearer " + TOKEN, "User-Agent": "dmxcsa-release",
            "Accept": "application/vnd.github+json"}

def http(url, data=None, method=None, auth=False):
    h = hdr() if auth else {"User-Agent": "dmxcsa-release"}
    if data is not None:
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, method=method, headers=h)
    return urllib.request.urlopen(req, timeout=40).read()

if len(sys.argv) < 2:
    die("Version angeben, z. B.:  python3 dmxcsa-release.py 1.0.81")
VER = sys.argv[1].strip().lstrip("vV")

for p in (PRIV, PUB, TOKEN_FILE):
    if not os.path.isfile(p):
        die("fehlt: %s" % p)
TOKEN = open(TOKEN_FILE).read().strip()
if not TOKEN:
    die("Token-Datei ist leer: %s" % TOKEN_FILE)

print("\n  dmxcsa-release  ->  Version %s" % VER)
print("  ----------------------------------")

# 1) aktuelle install.sh von GitHub holen (byte-genau)
try:
    sh = http(RAW + "/install.sh")
except Exception as e:
    die("install.sh konnte nicht von GitHub geladen werden (%s). Erst install.sh hochladen!" % e)
open("/tmp/rel_install.sh", "wb").write(sh)
print("  install.sh geladen: %d Bytes  sha256 %s..." % (len(sh), hashlib.sha256(sh).hexdigest()[:12]))

# 2) signieren + selbst pruefen
if subprocess.call(["openssl", "dgst", "-sha256", "-sign", PRIV, "-out", "/tmp/rel.sig", "/tmp/rel_install.sh"]) != 0:
    die("Signieren fehlgeschlagen (openssl)")
if subprocess.call(["openssl", "dgst", "-sha256", "-verify", PUB, "-signature", "/tmp/rel.sig", "/tmp/rel_install.sh"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) != 0:
    die("Signatur-Selbsttest fehlgeschlagen")
sig = open("/tmp/rel.sig", "rb").read()
print("  signiert und geprueft: Signatur gueltig (%d Bytes)" % len(sig))

# 3) per GitHub-API hochladen (install.sh.sig + version.txt)
def put(path, content_bytes, msg):
    url = API + "/" + path
    sha = None
    try:
        cur = json.loads(http(url + "?ref=main", auth=True))
        sha = cur.get("sha")
    except Exception:
        pass
    body = {"message": msg, "content": base64.b64encode(content_bytes).decode(), "branch": "main"}
    if sha:
        body["sha"] = sha
    try:
        http(url, data=json.dumps(body).encode(), method="PUT", auth=True)
    except Exception as e:
        die("Upload von %s fehlgeschlagen: %s" % (path, e))
    print("  hochgeladen: %s" % path)

put("install.sh.sig", sig, "Release %s: Signatur (dmxcsa-release)" % VER)
put("version.txt", (VER + "\n").encode(), "Release %s (dmxcsa-release)" % VER)

print("\n  FERTIG  ->  %s ist signiert veroeffentlicht.\n" % VER)

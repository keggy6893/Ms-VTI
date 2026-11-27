# -*- coding: utf-8 -*-
# OSCam-Quellen:
#   custom           -> eigenes Manifest (z.B. GitHub Pages/Releases), mit SHA256
#   feed             -> OSCam-Paket aus dem Image-Feed (opkg download / apt-get download)
#                       = genau die OSCam-Master, die z.B. OpenATV selbst baut
#   friendsforroland -> https://friendsforroland.github.io/oscam/ (fertige Binaries)
from __future__ import print_function, absolute_import

import os
import re
import io
import json
import shutil
import tarfile
import hashlib

from .base import R, run, log, which, PY3, to_str

try:
    from urllib.request import urlopen, Request  # novermin
except ImportError:  # Python 2
    from urllib2 import urlopen, Request  # noqa novermin

try:
    import ssl
except ImportError:
    ssl = None

TMP = "/tmp/oscam_wizard"
UA = "Mozilla/5.0 (Enigma2; OSCamWizard)"

FFR_ARCH = {
    # arch      : (standard,          emu)
    "arm": (["open_arm", "open-arm"], ["open-arm", "open_arm"]),
    "mipsel": (["mipsel"], ["mipsel"]),
    "aarch64": (["dream_aarch64"], ["dream_aarch64"]),
}

FEED_PACKAGES = ["enigma2-plugin-softcams-oscam", "enigma2-plugin-softcams-oscam-streamrelay",
                 "enigma2-plugin-softcams-oscam-master", "oscam"]
FEED_PACKAGES_EMU = ["enigma2-plugin-softcams-oscam-emu", "enigma2-plugin-softcams-oscam-emu-master"]


class SourceError(Exception):
    pass


# ----------------------------------------------------------------------------
# HTTP
# ----------------------------------------------------------------------------
_ca_tried = [False]


def _open(url, timeout=30, verify=True):
    req = Request(url, headers={"User-Agent": UA})
    if url.startswith("https") and ssl is not None and not verify:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        return urlopen(req, timeout=timeout, context=ctx)  # novermin
    return urlopen(req, timeout=timeout)  # novermin


def fetch_text(url, timeout=30):
    return to_str(_fetch_bytes(url, timeout))


def _fetch_bytes(url, timeout=30):
    try:
        return _open(url, timeout).read()
    except Exception as ex:
        if "CERTIFICATE" not in str(ex).upper() and "SSL" not in str(ex).upper():
            raise
        log("SSL-Fehler (%s) - versuche ca-certificates zu installieren" % ex)
        _install_ca()
        try:
            return _open(url, timeout).read()
        except Exception:
            log("WARNUNG: Zertifikat nicht pruefbar, lade ohne TLS-Pruefung: %s" % url)
            return _open(url, timeout, verify=False).read()


def _install_ca():
    if _ca_tried[0]:
        return
    _ca_tried[0] = True
    if which("opkg"):
        run("opkg update >/dev/null 2>&1; opkg install ca-certificates", 180)
    elif which("apt-get"):
        run("apt-get install -y ca-certificates", 180)


def download(url, dest, progress=None, timeout=60, min_size=1024):
    """Datei laden, progress(prozent) wird laufend aufgerufen."""
    log("Download %s -> %s" % (url, dest))
    if url.startswith("file://"):
        shutil.copy(url[7:], dest)
        if progress:
            progress(100)
        return dest
    try:
        resp = _open(url, timeout)
    except Exception as ex:
        if "CERTIFICATE" in str(ex).upper() or "SSL" in str(ex).upper():
            _install_ca()
            try:
                resp = _open(url, timeout)
            except Exception:
                log("WARNUNG: lade ohne TLS-Pruefung")
                resp = _open(url, timeout, verify=False)
        else:
            raise SourceError("Download fehlgeschlagen: %s (%s)" % (url, ex))
    total = 0
    try:
        total = int(resp.headers.get("Content-Length") or 0)
    except Exception:
        total = 0
    done = 0
    with open(dest, "wb") as f:
        while True:
            chunk = resp.read(32768)
            if not chunk:
                break
            f.write(chunk)
            done += len(chunk)
            if progress and total:
                progress(int(done * 100 / total))
    if progress:
        progress(100)
    if done < min_size:
        raise SourceError("Download zu klein (%d Bytes): %s" % (done, url))
    log("   %d Bytes geladen" % done)
    return dest


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(65536), b""):
            h.update(b)
    return h.hexdigest()


# ----------------------------------------------------------------------------
# ipk / deb entpacken (beides sind ar-Archive)
# ----------------------------------------------------------------------------
def ar_members(path):
    res = {}
    with open(path, "rb") as f:
        if f.read(8) != b"!<arch>\n":
            # alte ipk-Variante: tar.gz statt ar
            f.seek(0)
            data = f.read()
            tf = tarfile.open(fileobj=io.BytesIO(data))
            for m in tf.getmembers():
                res[m.name.lstrip("./")] = tf.extractfile(m).read()
            return res
        while True:
            hdr = f.read(60)
            if len(hdr) < 60:
                break
            name = to_str(hdr[:16]).strip().rstrip("/")
            size = int(to_str(hdr[48:58]).strip())
            res[name] = f.read(size)
            if size % 2:
                f.read(1)
    return res


def zstd_decompress(blob):
    """zstd entpacken ohne zstd-Programm:
    1. Python-Modul zstandard  2. libzstd.so.1 (bringt opkg mit) per ctypes  3. None"""
    if not os.environ.get("OSCW_NO_PYZSTD"):
        try:
            import zstandard
            return zstandard.ZstdDecompressor().stream_reader(io.BytesIO(blob)).read()
        except Exception:
            pass
    try:
        import ctypes
        import ctypes.util
        names = [ctypes.util.find_library("zstd"), "libzstd.so.1", "/usr/lib/libzstd.so.1", "/lib/libzstd.so.1"]
        lib = None
        for n in names:
            if not n:
                continue
            try:
                lib = ctypes.CDLL(n)
                break
            except OSError:
                continue
        if lib is None:
            return None
        lib.ZSTD_getFrameContentSize.argtypes = [ctypes.c_void_p, ctypes.c_size_t]
        lib.ZSTD_getFrameContentSize.restype = ctypes.c_ulonglong
        lib.ZSTD_decompress.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_size_t]
        lib.ZSTD_decompress.restype = ctypes.c_size_t
        lib.ZSTD_isError.argtypes = [ctypes.c_size_t]
        lib.ZSTD_isError.restype = ctypes.c_uint
        src = ctypes.create_string_buffer(blob, len(blob))
        size = lib.ZSTD_getFrameContentSize(src, len(blob))
        if size >= (1 << 63):   # unbekannte Groesse / Fehler -> grosszuegig schaetzen
            size = len(blob) * 20
        dst = ctypes.create_string_buffer(int(size))
        n = lib.ZSTD_decompress(dst, int(size), src, len(blob))
        if lib.ZSTD_isError(n):
            log("libzstd: Fehler beim Entpacken")
            return None
        log("zstd via libzstd entpackt (%d Bytes)" % n)
        return dst.raw[:n]
    except Exception as ex:
        log("libzstd nicht nutzbar: %s" % ex)
        return None


def extract_data(pkg, outdir):
    """data.tar.* eines ipk/deb nach outdir entpacken (gz, xz, bz2, zst)."""
    members = ar_members(pkg)
    data_name = [n for n in members if n.startswith("data.tar")]
    if not data_name:
        raise SourceError("Kein data.tar im Paket gefunden")
    name = data_name[0]
    blob = members[name]
    if not os.path.isdir(outdir):
        os.makedirs(outdir)
    if name.endswith((".zst", ".zstd")):
        raw = zstd_decompress(blob)
        if raw is not None:
            tarfile.open(fileobj=io.BytesIO(raw)).extractall(outdir)
            return outdir
    try:
        tf = tarfile.open(fileobj=io.BytesIO(blob))
        tf.extractall(outdir)
        return outdir
    except Exception as ex:
        log("tarfile kann %s nicht (%s) - nutze Shell" % (name, ex))
    tmpf = os.path.join(outdir, name)
    with open(tmpf, "wb") as f:
        f.write(blob)
    dec = {"xz": "xz -dc", "gz": "gzip -dc", "bz2": "bzip2 -dc", "zst": "zstd -dc"}.get(name.rsplit(".", 1)[-1], "cat")
    rc, out = run("cd '%s' && %s '%s' | tar -x" % (outdir, dec, name), 120)
    os.remove(tmpf)
    if rc != 0:
        raise SourceError("Entpacken von %s fehlgeschlagen" % name)
    return outdir


def find_oscam_binary(root):
    best = None
    for d, _dirs, files in os.walk(root):
        for fn in files:
            if not fn.lower().startswith("oscam"):
                continue
            p = os.path.join(d, fn)
            try:
                with open(p, "rb") as f:
                    if f.read(4) == b"\x7fELF":
                        if best is None or os.path.getsize(p) > os.path.getsize(best):
                            best = p
            except Exception:
                pass
    return best


# ----------------------------------------------------------------------------
# Quellen
# ----------------------------------------------------------------------------
class Candidate(object):
    def __init__(self, source, version, url=None, sha=None, package=None, note="", md5=None, depends=None):
        self.source, self.version, self.url = source, version, url
        self.sha, self.package, self.note = sha, package, note
        self.md5, self.depends = md5, depends or []

    def __repr__(self):
        return "<%s %s %s>" % (self.source, self.version, self.url or self.package)


def custom_candidate(settings, arch):
    url = settings.get("custom_manifest_url")
    if not url:
        return None
    try:
        man = json.loads(fetch_text(url))
    except Exception as ex:
        log("Custom-Manifest nicht ladbar: %s" % ex)
        return None
    key = arch + ("-emu" if settings.get("prefer_emu") else "")
    b = man.get("builds", {}).get(key) or man.get("builds", {}).get(arch)
    if not b:
        log("Custom-Manifest hat keinen Build fuer %s" % arch)
        return None
    return Candidate("custom", b.get("version", man.get("version", "?")), b["url"], b.get("sha256"))


def ensure_oea_feed(settings, family):
    """OE-Alliance Softcam-Feed einmalig einbinden (wie:
    wget -O - -q http://updates.mynonpublic.com/oea/feed | bash).
    Das Skript wird gespeichert und mit SHA256 + Inhalt protokolliert."""
    if family != "oea" or not settings.get("oea_feed", True):
        return False
    from .base import exists as _ex, write as _wr, STATE_DIR
    marker = STATE_DIR + "/oea_feed.installed"
    if _ex(marker):
        return True
    url = settings.get("oea_feed_url", "http://updates.mynonpublic.com/oea/feed")
    dest = R("/tmp/oea_feed.sh")
    try:
        download(url, dest, min_size=20)
    except Exception as ex:
        log("OE-A Softcam-Feed nicht ladbar: %s" % ex)
        return False
    log("OE-A Feed-Skript SHA256: %s" % sha256(dest))
    try:
        for l in to_str(open(dest, "rb").read()).splitlines()[:200]:
            log("   feed.sh | " + l)
    except Exception:
        pass
    sh = "bash" if which("bash") else "sh"
    rc, out = run("%s '%s'" % (sh, dest), 300)
    if rc == 0:
        _wr(marker, url + "\n")
        return True
    log("OE-A Feed-Skript rc=%s" % rc)
    return False


def feed_candidate(settings, pm, family="oea", state_cache={}):
    if pm == "opkg" and not state_cache.get("oea"):
        state_cache["oea"] = True
        if ensure_oea_feed(settings, family):
            state_cache["updated"] = False  # Feedliste neu laden
    pkgs = (FEED_PACKAGES_EMU + FEED_PACKAGES) if settings.get("prefer_emu") else (FEED_PACKAGES + FEED_PACKAGES_EMU)
    if pm == "opkg":
        if not state_cache.get("updated"):
            run("opkg update", 240)
            state_cache["updated"] = True
        for p in pkgs:
            rc, out = run("opkg info %s" % p, 60)
            m = re.search(r"^Version:\s*(\S+)", out, re.M)
            if rc == 0 and m:
                return Candidate("feed", m.group(1), package=p)
        # Fallback: Feedliste nach softcams-oscam* durchsuchen
        rc, out = run("opkg list | grep -i 'softcams-oscam'", 120)
        best = None
        for l in out.splitlines():
            parts = [x.strip() for x in l.split(" - ")]
            if len(parts) < 2:
                continue
            name, ver = parts[0], parts[1]
            low = name.lower()
            if "ncam" in low or (("emu" in low) != bool(settings.get("prefer_emu"))):
                continue
            score = (2 if "master" in low else 0) + (2 if "relay" in low else 0) - len(low) / 100.0
            if best is None or score > best[0]:
                best = (score, name, ver)
        if best:
            return Candidate("feed", best[2], package=best[1])
    elif pm == "apt":
        if not state_cache.get("updated"):
            run("apt-get update", 300)
            state_cache["updated"] = True
        for p in pkgs:
            rc, out = run("apt-cache show %s 2>/dev/null | head -n 30" % p, 60)
            m = re.search(r"^Version:\s*(\S+)", out, re.M)
            if rc == 0 and m:
                return Candidate("feed", m.group(1), package=p)
    return None


def ffr_candidate(settings, arch):
    """friendsforroland: Version aus version.txt (wie Rolands eigenes Autoupdate-Skript),
    Datei = oscams/oscam-<arch>-<version>[-emu]. HTML-Seite nur als Notloesung."""
    if arch not in FFR_ARCH:
        return None
    base = settings.get("ffr_base", "https://friendsforroland.github.io/oscam/").rstrip("/") + "/"
    emu = bool(settings.get("prefer_emu"))
    ver = None
    try:
        m = re.search(r"version\s*=\s*(\d{5})", fetch_text(base + "version.txt"))
        ver = m.group(1) if m else None
    except Exception as ex:
        log("friendsforroland version.txt nicht ladbar: %s" % ex)
    if not ver:
        try:
            html = fetch_text(settings.get("ffr_index") or base)
            vers = [int(v) for v in re.findall(r"oscam-[A-Za-z0-9_\-]+?-(\d{5})(?:-emu)?", html)]
            ver = str(max(vers)) if vers else None
        except Exception as ex:
            log("friendsforroland nicht erreichbar: %s" % ex)
    if not ver:
        return None
    name = FFR_ARCH[arch][1 if emu else 0][0]
    fn = "oscam-%s-%s%s" % (name, ver, "-emu" if emu else "")
    return Candidate("friendsforroland", ver, base + "oscams/" + fn,
                     note="Build für Dreambox aarch64" if arch == "aarch64" else "")


def master_candidate(settings, info, which):
    from . import feedmirror
    p, why = feedmirror.find(settings, info, which, _fetch_bytes)
    if not p:
        log("OSCam-Master (%s): %s" % (which, why))
        return None
    return Candidate(which, p["version"], p["url"], sha=p.get("sha256"), package=p["package"],
                     note="OE %s / %s" % (p["oe"], p["arch"]), md5=p.get("md5"), depends=p["depends"])


SOURCE_TITLES = {
    "friendsforroland": "OSCam (friendsforroland)",
    "oea_master": "OSCam-Master (OE-Alliance-Feed)",
    "oea_master_ipv4": "OSCam-Master (OE-Alliance-Feed)",
    "custom": "Eigene OSCam (GitHub)",
}


def list_options(settings, info):
    """Fuer die Auswahl in Schritt 3: alle Quellen mit Live-Version und Verfuegbarkeit."""
    opts = []
    if settings.get("custom_manifest_url"):
        c = custom_candidate(settings, info["arch"])
        opts.append({"id": "custom", "title": SOURCE_TITLES["custom"], "version": c.version if c else "?",
                     "ip": "–", "available": bool(c), "candidate": c,
                     "details": "aus deinem Manifest (mit SHA256)" if c else "Manifest nicht erreichbar"})
    c = ffr_candidate(settings, info["arch"])
    opts.append({"id": "friendsforroland", "title": SOURCE_TITLES["friendsforroland"],
                 "version": c.version if c else "?", "ip": "IPv6", "available": bool(c), "candidate": c,
                 "details": "libdvbcsa eingebaut · keine Zusatzpakete · aktuellster Build" if c
                 else "Quelle nicht erreichbar oder keine Version für %s" % info["arch"]})
    from . import feedmirror
    for which, ip in (("oea_master", "IPv6"), ("oea_master_ipv4", "nur IPv4")):
        p, why = feedmirror.find(settings, info, which, _fetch_bytes)
        cand = None
        if p:
            cand = Candidate(which, p["version"], p["url"], sha=p.get("sha256"), package=p["package"],
                             note="OE %s / %s" % (p["oe"], p["arch"]), md5=p.get("md5"), depends=p["depends"])
        if p:
            det = ("passend zu OE-A %s · installiert %s mit" % (p["oe"], ", ".join(p["depends"][:3]))
                   if which == "oea_master" else "für Netzwerke mit IPv6-Problemen · sonst wie oben")
        else:
            det = "nicht verfügbar in %s (kein OE-Alliance-Image)" % info.get("image", "?") if info.get("family") != "oea" \
                else "nicht verfügbar (%s)" % why
        vnum = re.match(r"(\d{5})", p["version"]) if p else None
        opts.append({"id": which, "title": SOURCE_TITLES[which], "version": vnum.group(1) if vnum else (p["version"] if p else "–"),
                     "ip": ip, "available": bool(p), "candidate": cand, "details": det})
    avail = [o for o in opts if o["available"]]
    rec = next((o for o in avail if o["id"] == "friendsforroland"), avail[0] if avail else None)
    for o in opts:
        o["recommended"] = o is rec
    return opts


def candidates(settings, info):
    """Generator: Quellen werden erst abgefragt, wenn sie gebraucht werden."""
    for src in settings.get("source_order", ["custom", "friendsforroland", "oea_master"]):
        try:
            if src == "custom":
                c = custom_candidate(settings, info["arch"])
            elif src == "feed":
                c = feed_candidate(settings, info["pm"], info.get("family", "oea")) if info["pm"] in ("opkg", "apt") else None
            elif src == "friendsforroland":
                c = ffr_candidate(settings, info["arch"])
            elif src in ("oea_master", "oea_master_ipv4"):
                c = master_candidate(settings, info, src)
            else:
                c = None
        except Exception as ex:
            log("Quelle %s Fehler: %s" % (src, ex))
            c = None
        if c:
            log("Kandidat: %r" % c)
            yield c


def fetch_candidate(cand, pm, progress=None):
    """Binary eines Kandidaten nach TMP holen. Gibt Pfad zum ELF zurueck."""
    tmp = R(TMP)
    if os.path.isdir(tmp):
        shutil.rmtree(tmp, ignore_errors=True)
    os.makedirs(tmp)
    if cand.source in ("oea_master", "oea_master_ipv4"):
        from . import feedmirror
        pkg = os.path.join(tmp, os.path.basename(cand.url))
        download(cand.url, pkg, (lambda pc: progress(int(pc * 0.6))) if progress else None)
        if cand.md5:
            got = hashlib.md5(open(pkg, "rb").read()).hexdigest()
            if got.lower() != cand.md5.lower():
                raise SourceError("MD5 stimmt nicht (Paket beschädigt)")
            log("MD5 OK (%s)" % got)
        if progress:
            progress(65)
        extract_data(pkg, os.path.join(tmp, "x"))
        b = find_oscam_binary(os.path.join(tmp, "x"))
        if not b:
            raise SourceError("Kein OSCam-Binary im Paket")
        if progress:
            progress(75)
        log("Abhängigkeiten: %s" % ", ".join(cand.depends))
        feedmirror.install_depends(cand.depends)
        if progress:
            progress(100)
        return b
    if cand.source == "feed":
        if progress:
            progress(10)
        if pm == "opkg":
            rc, out = run("cd '%s' && opkg download %s" % (tmp, cand.package), 300)
        else:
            rc, out = run("cd '%s' && apt-get download %s" % (tmp, cand.package), 300)
        pk = [f for f in os.listdir(tmp) if f.endswith((".ipk", ".deb"))]
        if not pk:
            raise SourceError("Paket %s konnte nicht geladen werden" % cand.package)
        if progress:
            progress(60)
        extract_data(os.path.join(tmp, pk[0]), os.path.join(tmp, "x"))
        b = find_oscam_binary(os.path.join(tmp, "x"))
        if not b:
            raise SourceError("Kein OSCam-Binary im Paket %s" % cand.package)
        if progress:
            progress(100)
        return b
    dest = os.path.join(tmp, "oscam.new")
    data_url = cand.url
    download(data_url, dest, progress)
    if cand.sha:  # Pruefsumme immer auf die geladene Datei
        got = sha256(dest)
        if got.lower() != cand.sha.lower():
            raise SourceError("SHA256 stimmt nicht! erwartet %s, erhalten %s" % (cand.sha, got))
        log("SHA256 OK")
    # Archive (tar.gz / ipk) erkennen
    with open(dest, "rb") as f:
        head = f.read(8)
    if head.startswith(b"!<arch>") or head[:2] == b"\x1f\x8b":
        extract_data(dest, os.path.join(tmp, "x")) if head.startswith(b"!<arch>") else \
            tarfile.open(dest).extractall(os.path.join(tmp, "x"))
        b = find_oscam_binary(os.path.join(tmp, "x"))
        if not b:
            raise SourceError("Kein OSCam-Binary im Archiv")
        dest = b
    return dest

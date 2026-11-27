# -*- coding: utf-8 -*-
# OSCam-Master aus dem OE-Alliance-Softcam-Feed (GitHub-Spiegel)
#   https://raw.githubusercontent.com/SusanOV/softcamfeed/main/oea/<OE-Version>/<Arch>/Packages.gz
# Pakete: enigma2-plugin-softcams-oscam-master (IPv6/IPv4) und ...-oscam-master-ipv4only
from __future__ import print_function, absolute_import

import re
import glob
import gzip
import io

from .base import R, run, log, read, exists

MIRROR = "https://raw.githubusercontent.com/SusanOV/softcamfeed/main/oea/"
PKG = {"oea_master": "enigma2-plugin-softcams-oscam-master",
       "oea_master_ipv4": "enigma2-plugin-softcams-oscam-master-ipv4only"}

# OpenSSL-Version des Images -> passende OE-Alliance-Versionen (neueste zuerst)
SSL_TO_OE = [
    ("libssl.so.4", ["6.0"]),
    ("libssl.so.3", ["5.6", "5.5.1", "5.5", "5.4", "5.3", "5.2", "5.1", "5.0"]),
    ("libssl.so.1.1", ["4.5", "4.4", "4.3", "4.2", "4.1", "4.0"]),
]

# Fallback CPU -> Feed-Architektur (falls opkg nichts Passendes liefert)
CPU_TO_ARCH = {"0xc0f": "cortexa15hf-neon-vfpv4", "0xc09": "cortexa9hf-neon", "0xc07": "cortexa7hf-vfp",
               "0xd03": "cortexa7hf-vfp", "0xd04": "cortexa7hf-vfp", "0xd05": "cortexa7hf-vfp"}

_cache = {}


def oe_versions():
    """OE-Alliance-Version(en) des Images, beste zuerst."""
    vers = []
    # 1. vom Image selbst (nur innerhalb Enigma2)
    if not R(""):
        for getter in (_oe_boxinfo, _oe_boxbranding):
            v = getter()
            if v:
                vers.append(v)
                break
    # 2. /etc/image-version (manche Images schreiben oe=)
    m = re.search(r"^oe\s*=\s*.*?(\d+\.\d+(?:\.\d+)?)", read("/etc/image-version"), re.M | re.I)
    if m and m.group(1) not in vers:
        vers.append(m.group(1))
    # 3. aus der OpenSSL-Version ableiten
    for lib, oes in SSL_TO_OE:
        if glob.glob(R("/usr/lib/%s*" % lib)) or glob.glob(R("/lib/%s*" % lib)):
            for v in oes:
                if v not in vers:
                    vers.append(v)
            break
    return vers


def _oe_boxinfo():
    try:
        from Components.SystemInfo import BoxInfo
        for k in ("oe", "oeversion", "oe-version"):
            v = BoxInfo.getItem(k)
            m = re.search(r"(\d+\.\d+(?:\.\d+)?)", str(v or ""))
            if m:
                return m.group(1)
    except Exception:
        pass
    return None


def _oe_boxbranding():
    try:
        from boxbranding import getOEVersion
        m = re.search(r"(\d+\.\d+(?:\.\d+)?)", str(getOEVersion()))
        return m.group(1) if m else None
    except Exception:
        return None


def feed_archs():
    """Paket-Architekturen der Box (hoechste Prioritaet zuerst) + CPU-Fallback."""
    archs = []
    rc, out = run("opkg print-architecture", 20)
    pairs = []
    for line in out.splitlines():
        p = line.split()
        if len(p) == 3 and p[0] == "arch" and p[1] not in ("all", "any", "noarch"):
            try:
                pairs.append((int(p[2]), p[1]))
            except ValueError:
                pass
    for _prio, a in sorted(pairs, reverse=True):
        if a not in archs:
            archs.append(a)
    cpu = read("/proc/cpuinfo")
    m = re.search(r"CPU part\s*:\s*(0x[0-9a-f]+)", cpu, re.I)
    if m and CPU_TO_ARCH.get(m.group(1).lower()) and CPU_TO_ARCH[m.group(1).lower()] not in archs:
        archs.append(CPU_TO_ARCH[m.group(1).lower()])
    if "mips" in cpu.lower() and "mips32el" not in archs:
        archs.append("mips32el")
    return archs


def parse_packages(text):
    pkgs = {}
    for block in re.split(r"\n\s*\n", text):
        d = {}
        key = None
        for line in block.splitlines():
            if line.startswith((" ", "\t")) and key:
                d[key] += "\n" + line.strip()
                continue
            if ":" in line:
                key, val = line.split(":", 1)
                d[key.strip()] = val.strip()
        if "Package" in d:
            pkgs[d["Package"]] = d
    return pkgs


def _packages(base, oe, arch, fetch_bytes):
    key = (base, oe, arch)
    if key in _cache:
        return _cache[key]
    url = "%s%s/%s/Packages.gz" % (base, oe, arch)
    try:
        raw = fetch_bytes(url)
        txt = gzip.GzipFile(fileobj=io.BytesIO(raw)).read().decode("utf-8", "replace")
        res = parse_packages(txt)
    except Exception as ex:
        log("Spiegel: %s nicht verfuegbar (%s)" % (url, str(ex)[:80]))
        res = None
    _cache[key] = res
    return res


def find(settings, info, which, fetch_bytes):
    """Sucht das passende Master-Paket. Rueckgabe dict oder None (+ Grund)."""
    if info.get("family") != "oea" or info.get("pm") != "opkg":
        return None, "nur auf OE-Alliance-Images (ATV, PLi, Egami)"
    base = settings.get("oea_mirror", MIRROR).rstrip("/") + "/"
    name = PKG[which]
    oes = oe_versions()
    archs = feed_archs()
    log("Spiegel-Suche: OE %s, Arch %s" % (oes, archs))
    if not oes:
        return None, "OE-Alliance-Version nicht erkannt"
    for oe in oes:
        for arch in archs:
            pk = _packages(base, oe, arch, fetch_bytes)
            if pk and name in pk:
                p = pk[name]
                ver = p.get("Version", "?")
                return {"url": "%s%s/%s/%s" % (base, oe, arch, p["Filename"]), "version": ver,
                        "md5": p.get("MD5Sum"), "sha256": p.get("SHA256sum"),
                        "depends": [d.strip().split(" ")[0] for d in p.get("Depends", "").split(",") if d.strip()],
                        "oe": oe, "arch": arch, "package": name}, None
    return None, "kein passendes Paket für OE %s / %s" % ("/".join(oes[:2]), (archs or ["?"])[0])


def install_depends(deps):
    """Abhaengigkeiten aus dem Image-Feed nachinstallieren (libdvbcsa, pcsc-lite, libusb1 ...)."""
    if not deps:
        return True
    run("opkg update", 240)
    rc, out = run("opkg install %s" % " ".join(deps), 600)
    if rc != 0:
        # einzeln versuchen, damit ein fehlendes Paket nicht alles blockiert
        for d in deps:
            run("opkg install %s" % d, 300)
    return True

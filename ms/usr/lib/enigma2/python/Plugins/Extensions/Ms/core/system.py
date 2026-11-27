# -*- coding: utf-8 -*-
# Erkennung: Image, Receiver, CPU, Architektur, vorhandene Softcams
from __future__ import print_function, absolute_import

import os
import re
import glob
import struct

from .base import R, read, exists, run, which, log, load_json, STATE_FILE, free_kb

# ----------------------------------------------------------------------------
# Image-Familien
#   oea     = OE-Alliance Images (OpenATV, OpenPLi, Egami, ...) -> opkg, softcam.* Skripte
#   vti     = VTI (VU+)                                         -> opkg, /usr/script/*_cam.sh
#   dreamos = DreamOS (DM One/Two/920/900 mit OE 2.5/2.6)        -> apt/dpkg, systemd/init.d
# ----------------------------------------------------------------------------
IMAGES = {
    "openatv": ("OpenATV", "oea"),
    "openpli": ("OpenPLi", "oea"),
    "egami": ("Egami", "oea"),
    "vti": ("VTI", "vti"),
    "dreamos": ("DreamOS", "dreamos"),
    "oea": ("OE-A Image", "oea"),
}

BOX_NAMES = {
    # Vu+
    "duo4kse": "Vu+ Duo 4K SE", "duo4k": "Vu+ Duo 4K", "uno4kse": "Vu+ Uno 4K SE",
    "uno4k": "Vu+ Uno 4K", "ultimo4k": "Vu+ Ultimo 4K", "solo4k": "Vu+ Solo 4K",
    "zero4k": "Vu+ Zero 4K", "duo2": "Vu+ Duo2", "solo2": "Vu+ Solo2",
    "solose": "Vu+ Solo SE", "zero": "Vu+ Zero", "uno": "Vu+ Uno", "ultimo": "Vu+ Ultimo",
    "duo": "Vu+ Duo", "solo": "Vu+ Solo",
    # Dreambox
    "dreamone": "Dreambox One", "dreamtwo": "Dreambox Two", "one": "Dreambox One",
    "two": "Dreambox Two", "dm920": "Dreambox DM920", "dm900": "Dreambox DM900",
    "dm7080": "Dreambox DM7080", "dm820": "Dreambox DM820", "dm520": "Dreambox DM520",
    "dm525": "Dreambox DM525", "dm800se": "Dreambox DM800 SE", "dm8000": "Dreambox DM8000",
    # Octagon
    "sf8008": "Octagon SF8008", "sf8008m": "Octagon SF8008 Mini", "sf8008s": "Octagon SF8008 Supreme",
    "sf4008": "Octagon SF4008", "sf5008": "Octagon SF5008", "sx88v2": "Octagon SX88 V2",
    "sx988": "Octagon SX988", "sf8": "Octagon SF8",
    # Gigablue
    "gbquad4k": "Gigablue UHD Quad 4K", "gbue4k": "Gigablue UHD UE 4K",
    "gbtrio4k": "Gigablue UHD Trio 4K", "gbtrio4kpro": "Gigablue UHD Trio 4K Pro",
    "gbip4k": "Gigablue UHD IP 4K", "gbx34k": "Gigablue X3 4K", "gbquadplus": "Gigablue Quad Plus",
    "gbquad": "Gigablue Quad", "gbx2": "Gigablue X2", "gbx3": "Gigablue X3",
    # Zgemma
    "h7": "Zgemma H7", "h9": "Zgemma H9", "h9combo": "Zgemma H9 Combo", "h9se": "Zgemma H9 SE",
    "h10": "Zgemma H10", "h11": "Zgemma H11", "i55plus": "Zgemma i55 Plus",
    # Edision
    "osmio4k": "Edision OS mio 4K", "osmio4kplus": "Edision OS mio+ 4K", "osmini4k": "Edision OS mini 4K",
    "osmega": "Edision OS mega", "osnino": "Edision OS nino", "osninoplus": "Edision OS nino+",
    # AX / Mut@nt / Maxytec / Formuler / Dinobot
    "hd51": "AX/Mut@nt HD51", "hd60": "AX/Mut@nt HD60", "hd61": "AX/Mut@nt HD61",
    "multibox": "Maxytec Multibox", "multiboxse": "Maxytec Multibox SE", "multiboxpro": "Maxytec Multibox Pro",
    "formuler1": "Formuler F1", "formuler3": "Formuler F3", "formuler4": "Formuler F4",
    "formuler4turbo": "Formuler F4 Turbo", "dinobot4k": "Dinobot 4K",
    "pulse4k": "Uclan Pulse 4K", "pulse4kmini": "Uclan Pulse 4K Mini", "ustym4kpro": "Uclan Ustym 4K Pro",
}

# ELF e_machine
EM_MIPS, EM_ARM, EM_AARCH64, EM_X86_64 = 8, 40, 183, 62

ARCH_LABEL = {
    "arm": "armhf (32 Bit)",
    "aarch64": "aarch64 (64 Bit)",
    "mipsel": "mipsel (32 Bit)",
    "x86_64": "x86_64 (64 Bit)",
}

# CPU-Part-IDs aus /proc/cpuinfo
ARM_PARTS = {
    "0xc07": "cortexa7", "0xc09": "cortexa9", "0xc0f": "cortexa15",
    "0xd03": "cortexa53", "0xd04": "cortexa35", "0xd05": "cortexa55",
    "0xd08": "cortexa72",
}


def elf_info(path):
    """(klasse 32/64, e_machine, little_endian) oder None."""
    try:
        with open(R(path), "rb") as f:
            hdr = f.read(20)
        if hdr[:4] != b"\x7fELF":
            return None
        cls = 64 if bytearray(hdr)[4] == 2 else 32
        little = bytearray(hdr)[5] == 1
        machine = struct.unpack("<H" if little else ">H", hdr[18:20])[0]
        return cls, machine, little
    except Exception:
        return None


def elf_arch(path):
    info = elf_info(path)
    if not info:
        return None
    cls, machine, little = info
    if machine == EM_ARM:
        return "arm"
    if machine == EM_AARCH64:
        return "aarch64"
    if machine == EM_MIPS and little:
        return "mipsel"
    if machine == EM_X86_64:
        return "x86_64"
    return "unknown(%d)" % machine


def _resolve(path):
    """Symlinks innerhalb des (Test-)Roots aufloesen, max. 10 Ebenen."""
    p = R(path)
    try:
        for _ in range(10):
            if not os.path.islink(p):
                break
            t = os.readlink(p)
            p = R(t) if os.path.isabs(t) else os.path.join(os.path.dirname(p), t)
    except Exception:
        pass
    return p


def userland_arch():
    """Architektur des Userlands (nicht des Kernels!).
    Viele 64-Bit-SoCs (z.B. Hisilicon) laufen mit 32-Bit armhf Userland."""
    for cand in ("/bin/busybox", "/bin/busybox.nosuid", "/bin/sh", "/usr/bin/enigma2", "/bin/ls"):
        if not exists(cand):
            continue
        real = _resolve(cand)
        try:
            with open(real, "rb") as f:
                if f.read(4) != b"\x7fELF":
                    continue
        except Exception:
            continue
        try:
            with open(real, "rb") as f:
                hdr = f.read(20)
            little = bytearray(hdr)[5] == 1
            machine = struct.unpack("<H" if little else ">H", hdr[18:20])[0]
            if machine == EM_ARM:
                return "arm"
            if machine == EM_AARCH64:
                return "aarch64"
            if machine == EM_MIPS and little:
                return "mipsel"
            if machine == EM_X86_64:
                return "x86_64"
        except Exception:
            continue
    # Fallback: uname
    rc, out = run("uname -m", 10)
    m = out.strip()
    if m.startswith("armv7") or m.startswith("arm"):
        return "arm"
    if m == "aarch64":
        return "aarch64"
    if m.startswith("mips"):
        return "mipsel"
    return m or "unknown"


def detect_image():
    issue = read("/etc/issue").lower()
    iv = read("/etc/image-version").lower()
    osr = read("/etc/os-release").lower()
    if exists("/etc/vtiversion.info") or "vti" in issue or exists("/usr/lib/enigma2/python/Plugins/SystemPlugins/VTIPanel"):
        key = "vti"
    elif exists("/var/lib/dpkg/status") and not which_root("opkg") and \
            ("dream" in osr or "dream" in issue or which_root("apt-get")):
        key = "dreamos"
    elif "distro=openatv" in iv or "openatv" in issue:
        key = "openatv"
    elif "distro=openpli" in iv or "openpli" in issue:
        key = "openpli"
    elif "distro=egami" in iv or "egami" in issue:
        key = "egami"
    else:
        key = "oea"
    name, family = IMAGES[key]
    return key, name, family, image_version(key, issue, iv, osr)


def which_root(name):
    for d in ("/usr/bin", "/bin", "/usr/sbin", "/sbin"):
        if exists(d + "/" + name):
            return d + "/" + name
    return None


def image_version(key, issue, iv, osr):
    if key == "vti":
        m = re.search(r"(\d+\.\d+(?:\.\d+)?)", read("/etc/vtiversion.info"))
        if m:
            return m.group(1)
    for pat in (r"imageversion=([\d.]+)", r"^version=([\d.]+)"):
        m = re.search(pat, iv, re.M)
        if m:
            return m.group(1)
    m = re.search(r"^[a-z0-9\- ]+?\s(\d+\.\d+(?:\.\d+)?)", issue, re.M)
    if m:
        return m.group(1)
    m = re.search(r'version_id="?([\w.]+)', osr)
    if m:
        return m.group(1)
    return "?"


def _box_from_image():
    """Anzeigename direkt vom Image (nur innerhalb von Enigma2 verfuegbar).
    OpenATV 7+/OpenPLi 9+: BoxInfo, aeltere OE-A: boxbranding."""
    if R(""):
        return None  # Testumgebung: nur Dateien auswerten
    try:
        from Components.SystemInfo import BoxInfo
        brand = BoxInfo.getItem("displaybrand") or BoxInfo.getItem("brand")
        model = BoxInfo.getItem("displaymodel") or BoxInfo.getItem("model")
        if brand and model:
            return "%s %s" % (brand, model) if not str(model).startswith(str(brand)) else str(model)
    except Exception:
        pass
    try:
        from boxbranding import getMachineBrand, getMachineName
        b, m = getMachineBrand(), getMachineName()
        if b and m:
            return "%s %s" % (b, m)
    except Exception:
        pass
    return None


def detect_box():
    vu = read("/proc/stb/info/vumodel").strip().lower()
    img = _box_from_image()
    if vu:
        return vu, img or BOX_NAMES.get(vu, "Vu+ " + vu.capitalize())
    for f in ("/proc/stb/info/model", "/proc/stb/info/boxtype", "/proc/stb/info/gbmodel",
              "/proc/stb/info/hwmodel", "/etc/hostname"):
        v = read(f).strip().lower()
        if not v:
            continue
        if v.startswith("vu") and v[2:] in BOX_NAMES:   # z.B. Hostname "vuduo4kse"
            v = v[2:]
        return v, img or BOX_NAMES.get(v, v)
    return "unknown", img or "Unbekannter Receiver"


def header_info():
    """Schnelle Erkennung fuer die Kopfzeile (ohne Speicher-/Enigma2-Pruefung)."""
    key, name, family, ver = detect_image()
    arch = userland_arch()
    box_id, box = detect_box()
    return {"box": box, "image": name, "image_version": ver, "cpu": detect_cpu(arch)}


def detect_cpu(arch):
    """Anzeige wie 'ARM (cortexa15hf-neon)'."""
    # 1. opkg-Architekturliste (genau das, wofuer Pakete gebaut sind)
    if which_root("opkg"):
        rc, out = run("opkg print-architecture", 20)
        best, prio = None, -1
        for line in out.splitlines():
            parts = line.split()
            if len(parts) == 3 and parts[0] == "arch" and parts[1] not in ("all", "any", "noarch"):
                try:
                    p = int(parts[2])
                except ValueError:
                    p = 0
                if p > prio and not parts[1].startswith(("dm", "vu", "gb", "sf")) and "_" not in parts[1] and len(parts[1]) > 4:
                    best, prio = parts[1], p
        if best:
            return ("MIPS (%s)" % best) if "mips" in best else ("ARM (%s)" % best)
    if which_root("dpkg"):
        rc, out = run("dpkg --print-architecture", 20)
        if rc == 0 and out.strip():
            return "ARM (%s)" % out.strip()
    cpu = read("/proc/cpuinfo")
    if arch == "mipsel":
        m = re.search(r"cpu model\s*:\s*(.+)", cpu)
        return "MIPS (%s)" % (m.group(1).strip() if m else "mipsel")
    m = re.search(r"CPU part\s*:\s*(0x[0-9a-f]+)", cpu, re.I)
    core = ARM_PARTS.get(m.group(1).lower(), "arm") if m else "arm"
    if arch == "arm":
        neon = "neon" in cpu.lower()
        return "ARM (%shf%s)" % (core, "-neon" if neon else "")
    return "ARM (%s, 64 Bit)" % core


def package_manager(family):
    if family == "dreamos" or (which_root("apt-get") and not which_root("opkg")):
        return "apt"
    if which_root("opkg"):
        return "opkg"
    return "none"


def softcsa_support():
    """SoftCSA = Software-Entschluesselung in Enigma2 (OpenATV 8: eDVBCSAEngine).
    1. Innerhalb von Enigma2: BoxInfo 'HasSoftCSA' (vom Image selbst ermittelt)
    2. Sonst: enigma2-Binary / Python-Dateien nach eDVBCSAEngine bzw. HasSoftCSA durchsuchen"""
    if not R(""):
        try:
            from Components.SystemInfo import BoxInfo
            v = BoxInfo.getItem("HasSoftCSA")
            if v is not None:
                return bool(v)
        except Exception:
            pass
    needles = (b"eDVBCSAEngine", b"HasSoftCSA")
    cands = [R("/usr/bin/enigma2"), R("/usr/lib/enigma2/python/enigma.py")]
    cands += glob.glob(R("/usr/lib/enigma2/python/Components") + "/SystemInfo.py*")
    for p in cands:
        try:
            with open(p, "rb") as f:
                data = f.read()
            if any(n in data for n in needles):
                return True
        except Exception:
            continue
    return False


def enigma2_streamrelay_support():
    """Prueft, ob Enigma2 die StreamRelay-Whitelist kennt."""
    needle = b"whitelist_streamrelay"
    cands = [R("/usr/bin/enigma2")]   # echte Pfade (bereits mit Root)
    for d in ("/usr/lib/enigma2/python/Components", "/usr/lib/enigma2/python/Screens",
              "/usr/lib/enigma2/python"):
        cands += glob.glob(R(d) + "/*.py") + glob.glob(R(d) + "/*.pyc")
    for p in cands:
        try:
            with open(p, "rb") as f:
                if needle in f.read():
                    return True
        except Exception:
            continue
    return exists("/etc/enigma2/whitelist_streamrelay")


SOFTCAM_PATTERNS = [
    "/usr/bin/oscam*", "/usr/bin/ncam*", "/usr/bin/cccam*", "/usr/bin/CCcam*",
    "/usr/softcams/*", "/usr/camd/*", "/usr/emu/*", "/var/bin/oscam*", "/var/emu/*",
]
PROC_NAMES = ("oscam", "ncam", "cccam", "gbox", "mgcamd", "wicardd")


def running_softcams():
    found = []
    for comm in glob.glob(R("/proc") + "/[0-9]*/comm"):
        try:
            name = open(comm).read().strip()
        except Exception:
            continue
        low = name.lower()
        if any(low.startswith(p) for p in PROC_NAMES):
            found.append((name, int(comm.split("/")[-2])))
    return found


def installed_softcam_packages(pm):
    pk = []
    if pm == "opkg":
        rc, out = run("opkg list-installed", 60)
        for l in out.splitlines():
            n = l.split(" - ")[0].strip()
            if re.search(r"oscam|ncam|softcams?-|cccam", n, re.I) and "oscam-wizard" not in n and "oscamwizard" not in n:
                pk.append(n)
    elif pm == "apt":
        rc, out = run("dpkg-query -W -f='${Package} ${Status}\\n'", 60)
        for l in out.splitlines():
            n = l.split(" ")[0]
            if "installed" in l and re.search(r"oscam|ncam|softcams?-|cccam", n, re.I) and "oscamwizard" not in n:
                pk.append(n)
    return pk


def binary_version(path, real=False):
    if os.environ.get("MS_TEST_FAKE_V"):   # nur fuer Tests auf dem PC (fremde CPU)
        out = "Version: %s\nStream Relay: yes" % os.environ["MS_TEST_FAKE_V"]
        return os.environ["MS_TEST_FAKE_V"], True, out
    rc, out = run("'%s' -V 2>&1 | head -n 40" % (path if real else R(path)), 15)
    m = re.search(r"Version:\s*(\S+)", out)
    ver = m.group(1) if m else None
    sr = bool(re.search(r"stream[ _]?relay[^\n]*?:\s*(yes|ja|on)", out, re.I))
    return ver, sr, out


def find_existing():
    state = load_json(STATE_FILE, {})
    bins = []
    for pat in SOFTCAM_PATTERNS:
        for p in glob.glob(R(pat)):
            if os.path.isfile(p) and not p.endswith((".conf", ".txt", ".sh", ".log")):
                rel = "/" + os.path.relpath(p, R("/")) if R("") else p
                bins.append(rel)
    return {
        "binaries": sorted(set(bins)),
        "running": running_softcams(),
        "ours": state.get("binary"),
        "config_dirs": find_config_dirs(),
    }


CONFIG_DIRS = ["/etc/tuxbox/config/oscam", "/etc/tuxbox/config", "/var/tuxbox/config/oscam",
               "/var/tuxbox/config", "/usr/keys", "/etc/oscam", "/var/etc/oscam", "/var/keys"]


def find_config_dirs():
    res = []
    for d in CONFIG_DIRS:   # erst Ordner mit oscam.conf, dann mit oscam.user/.server
        if exists(d + "/oscam.conf"):
            res.append(d)
    for d in CONFIG_DIRS:
        if d not in res and (exists(d + "/oscam.user") or exists(d + "/oscam.server")):
            res.append(d)
    return res


def analyse():
    key, name, family, ver = detect_image()
    arch = userland_arch()
    pm = package_manager(family)
    box_id, box_name = detect_box()
    info = {
        "image_key": key, "image": name, "image_version": ver, "family": family,
        "arch": arch, "arch_label": ARCH_LABEL.get(arch, arch),
        "cpu": detect_cpu(arch), "box_id": box_id, "box": box_name, "pm": pm,
        "e2_streamrelay": enigma2_streamrelay_support(),
        "softcsa": softcsa_support() if family != "vti" else False,
        "free_usr_kb": free_kb("/usr"), "free_tmp_kb": free_kb("/tmp"),
    }
    problems, warnings = [], []
    if arch not in ("arm", "aarch64", "mipsel") and not os.environ.get("OSCW_ALLOW_ANY_ARCH"):
        problems.append("Architektur %s wird nicht unterstützt" % arch)
    if info["free_usr_kb"] and info["free_usr_kb"] < 8 * 1024:
        problems.append("Zu wenig Flash-Speicher (%d KB frei, min. 8 MB)" % info["free_usr_kb"])
    if not info["e2_streamrelay"]:
        warnings.append("Enigma2 dieses Images hat keine eingebaute StreamRelay-Unterstützung "
                        "(whitelist_streamrelay). OSCam läuft, Relay-Sender evtl. nur mit Zusatz-Plugin.")
    info["problems"] = problems
    info["warnings"] = warnings
    info["suitable"] = not problems
    log("Analyse: %s" % info)
    return info

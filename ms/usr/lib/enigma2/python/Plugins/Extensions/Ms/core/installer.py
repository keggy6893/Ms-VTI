# -*- coding: utf-8 -*-
# Ms (OSCam + dmxcsa) - Installations-Engine
# Kern aus dem OSCam-Installationsassistenten (StreamRelay), erweitert um den Modus "dmxcsa"
# Unterstuetzt: OpenATV, OpenPLi, Egami (OE-A), VTI, DreamOS (One/Two/920/900)
from __future__ import print_function, absolute_import

import os
import re
import glob
import time
import shutil
import tarfile

from . import system, sources, templates
from .base import (R, run, log, read, write, exists, which, load_json, save_json,
                   load_settings, STATE_DIR, STATE_FILE, LOGFILE, PLUGIN_DIR, VERSION, free_kb)

RUN_DIR = "/var/run/oscam_sr"
BACKUP_CANDIDATES = ["/media/hdd", "/media/usb", "/media/mmc", "/home/root", "/tmp"]

STEP_TITLES = [
    "Systemprüfung", "Systemanalyse", "OSCam installieren", "Dateien einrichten",
    "Benötigte Bibliothek", "Skriptverwaltung", "OSCam starten", "Abschluss",
]


class InstallError(Exception):
    pass


class Installer(object):
    """Alle Schritte sind einzeln aufrufbar (GUI) oder per run_all() (CLI).
    cb(event) erhaelt dicts: {"type": "progress"|"item"|"text", ...}"""

    def __init__(self, cb=None, settings=None):
        self.cb = cb or (lambda ev: None)
        self.settings = settings or load_settings()
        self.state = load_json(STATE_FILE, {})
        self.info = None
        self.existing = None
        self.keep_existing = False
        self.backup_path = None
        self.staged_binary = None
        self.candidate = None
        self.bin_version = None
        self.bin_streamrelay = False
        self.lib_status = None
        self.scripts_installed = []
        self.started = False
        self.warnings = []
        self.items_done = []
        self.name = "oscam"
        # "streamrelay" oder "softcsa" (SoftCSA nur, wenn das Image es kann)
        self.mode = self.state.get("mode") or self.settings.get("mode") or "streamrelay"

    # ------------------------------------------------------------------ utils
    def emit(self, **ev):
        try:
            self.cb(ev)
        except Exception as ex:
            log("UI-Callback-Fehler: %s" % ex)

    def item(self, key, text, ok=True):
        log(("[OK]  " if ok else "[!!]  ") + text)
        self.items_done.append((key, text, ok))
        self.emit(type="item", key=key, text=text, ok=ok)

    def progress(self, pct, text=""):
        self.emit(type="progress", pct=int(pct), text=text)

    @property
    def bin_path(self):
        return "/usr/bin/" + self.name

    @property
    def conf_dir(self):
        return self.state.get("conf_dir") or "/etc/tuxbox/config/oscam"

    @property
    def ctl_path(self):
        return STATE_DIR + "/oscam_ctl.sh"

    # =================================================================== 1
    def step1_check(self):
        """Vorhandene Softcam/OSCam suchen."""
        log("===== Schritt 1: Systempruefung =====")
        if self.info is None:
            self.info = system.analyse()
        ex = system.find_existing()
        ex["packages"] = system.installed_softcam_packages(self.info["pm"])
        ours = ex.get("ours")
        foreign_bins = [b for b in ex["binaries"] if b != ours]
        ex["found"] = bool(foreign_bins or ex["packages"] or ex["running"] or ours)
        label = None
        if foreign_bins or ex["packages"]:
            b = foreign_bins[0] if foreign_bins else None
            ver = None
            if b and system.elf_arch(b) == self.info["arch"]:
                ver, _sr, _o = system.binary_version(b)  # b ist Root-relativ
            nm = os.path.basename(b) if b else ex["packages"][0]
            kind = "OSCam" if "oscam" in nm.lower() else "Softcam"
            label = "%s (%s)" % (kind, ver or "alte Version")
            if kind == "Softcam":
                label = "%s (%s)" % (nm, ver or "installiert")
        elif ours:
            label = "OSCam StreamRelay (vom Assistenten, %s)" % self.state.get("version", "?")
        ex["label"] = label
        self.existing = ex
        log("Vorhanden: %s" % ex)
        return ex

    def backup(self):
        """Sicherung aller Softcam-relevanten Dateien (immer vor Aenderungen)."""
        ex = self.existing or self.step1_check()
        tgt = None
        if self.settings.get("backup_dir"):
            tgt = self.settings["backup_dir"]
        else:
            for c in BACKUP_CANDIDATES:
                if os.path.isdir(R(c)) and os.access(R(c), os.W_OK) and \
                        (c in ("/tmp", "/home/root") or os.path.ismount(R(c)) or os.environ.get("OSCW_ROOT")):
                    if free_kb(c) > 20 * 1024 or c == "/tmp":
                        tgt = c + "/oscam_backup"
                        break
        tgt = tgt or "/tmp/oscam_backup"
        if not os.path.isdir(R(tgt)):
            os.makedirs(R(tgt))
        files = list(ex.get("binaries", []))
        for d in ex.get("config_dirs", []):
            files.append(d)
        files += ["/etc/init.d/softcam", "/etc/init.d/current_cam.sh", STATE_DIR, "/etc/enigma2/whitelist_streamrelay",
                  "/etc/systemd/system/oscam-sr.service", "/etc/init.d/oscam-sr"]
        files += [p.replace(R(""), "", 1) if R("") else p for p in
                  glob.glob(R("/etc/init.d/softcam.*")) + glob.glob(R("/usr/script/*_cam.sh"))]
        name = "oscam_backup_%s.tar.gz" % time.strftime("%Y%m%d_%H%M%S")
        path = tgt + "/" + name
        n = 0
        tf = tarfile.open(R(path), "w:gz")
        try:
            for f in sorted(set(files)):
                rp = R(f)
                if os.path.lexists(rp):
                    # Konfig-Ordner nur die Dateien direkt darin (nicht ganze /etc/tuxbox/config Baeume)
                    if os.path.isdir(rp) and not os.path.islink(rp) and f in ex.get("config_dirs", []):
                        for x in os.listdir(rp):
                            xp = os.path.join(rp, x)
                            if os.path.isfile(xp) and (x.startswith("oscam") or x in ("SoftCam.Key", "constant.cw")):
                                tf.add(xp, arcname=(f + "/" + x).lstrip("/"))
                                n += 1
                    else:
                        tf.add(rp, arcname=f.lstrip("/"))
                        n += 1
        finally:
            tf.close()
        self.backup_path = path
        self.state.setdefault("backups", []).append(path)
        log("Sicherung erstellt: %s (%d Eintraege)" % (path, n))
        return path

    def remove_existing(self):
        ex = self.existing or self.step1_check()
        self.stop_running_softcams()
        pm = self.info["pm"]
        for p in ex.get("packages", []):
            if pm == "opkg":
                run("opkg remove --force-depends %s" % p, 180)
            elif pm == "apt":
                run("apt-get remove -y %s" % p, 300)
        for b in ex.get("binaries", []):
            if os.path.isfile(R(b)):
                try:
                    os.remove(R(b))
                    log("geloescht: %s" % b)
                except Exception as e:
                    log("Loeschen fehlgeschlagen %s: %s" % (b, e))
        self.keep_existing = False

    def stop_running_softcams(self):
        # Erst sauber ueber Skripte, dann hart
        if exists("/etc/init.d/softcam"):
            run("%s stop" % R("/etc/init.d/softcam"), 30)
        if exists("/etc/init.d/current_cam.sh"):
            run("%s stop" % R("/etc/init.d/current_cam.sh"), 30)
        self.pause_foreign_watchdogs()
        if exists(self.ctl_path):
            run("%s stop" % R(self.ctl_path), 30)
        for name, pid in system.running_softcams():
            try:
                os.kill(pid, 15)
                log("Prozess %s (%d) beendet" % (name, pid))
            except Exception:
                pass
        time.sleep(1)
        for name, pid in system.running_softcams():
            try:
                os.kill(pid, 9)
            except Exception:
                pass

    FOREIGN_WD = ["oscam-watchdog"]

    def pause_foreign_watchdogs(self):
        """Fremde OSCam-Watchdogs pausieren (nicht loeschen), sonst laufen zwei OSCams.
        Rueckgaengig: update-rc.d <name> defaults; /etc/init.d/<name> start"""
        for wd in self.FOREIGN_WD:
            if not exists("/etc/init.d/" + wd):
                continue
            run("%s stop" % R("/etc/init.d/" + wd), 30)
            if which("systemctl") and exists("/run/systemd/system"):
                run("systemctl disable %s.service" % wd, 30)
            elif which("update-rc.d"):
                run("update-rc.d -f %s remove" % wd, 30)
            else:
                for l in glob.glob(R("/etc/rc*.d/[SK]*" + wd)):
                    os.remove(l)
            self.state.setdefault("paused_watchdogs", [])
            if wd not in self.state["paused_watchdogs"]:
                self.state["paused_watchdogs"].append(wd)
            log("Fremder Watchdog pausiert: %s" % wd)
            self.warnings.append("%s pausiert (zwei OSCams vermeiden)" % wd)

    def step1_decide(self, remove):
        """Nutzerentscheidung: True = entfernen, False = behalten. Backup immer."""
        if self.existing and self.existing.get("found"):
            if not self.backup_path:  # GUI sichert schon direkt nach der Erkennung
                self.backup()
            if remove:
                self.remove_existing()
            else:
                self.keep_existing = True
                ours = self.existing.get("ours")
                foreign = [b for b in self.existing["binaries"] if b != ours]
                if "/usr/bin/oscam" in foreign:
                    self.name = "oscam-sr"   # nicht ueberschreiben
        return True

    # =================================================================== 2
    def step2_analyse(self):
        log("===== Schritt 2: Systemanalyse =====")
        self.info = system.analyse()
        return self.info

    # =================================================================== 3
    def _verify(self, path):
        arch = system.elf_arch(path)
        if arch is None:
            raise InstallError("Datei ist kein Linux-Programm (ELF)")
        if arch != self.info["arch"] and not os.environ.get("OSCW_SKIP_ARCHCHECK"):
            raise InstallError("Falsche Architektur: %s statt %s" % (arch, self.info["arch"]))
        os.chmod(path, 0o755)
        ver, sr, out = system.binary_version(path, real=True)
        if not ver:
            # z.B. fehlende libdvbcsa -> wird in Schritt 5 nachinstalliert
            if "libdvbcsa" in out:
                log("Binary braucht libdvbcsa (wird in Schritt 5 installiert)")
                return "?", True
            raise InstallError("OSCam startet nicht (-V): %s" % out.strip()[:200])
        return ver, sr

    def step3_options(self):
        """Fuer die GUI: verfuegbare OSCam-Versionen (live)."""
        log("===== Schritt 3: verfuegbare OSCam-Versionen =====")
        if self.info is None:
            self.info = system.analyse()
        return sources.list_options(self.settings, self.info)

    def step3_install(self, choice=None, candidate=None):
        """choice = Quelle aus der GUI-Auswahl (nur diese wird versucht).
        Ohne choice: Quellen in der Reihenfolge aus den Einstellungen (CLI/Update)."""
        log("===== Schritt 3: OSCam installieren (%s) =====" % (choice or "automatisch"))
        self.progress(2, "Suche passende OSCam-Version ...")
        fallback = None
        errors = []
        tried = 0
        if candidate is not None:
            cands = [candidate]
        elif choice:
            cands = sources.candidates(dict(self.settings, source_order=[choice]), self.info)
        else:
            cands = sources.candidates(self.settings, self.info)
        for i, c in enumerate(cands):
            tried += 1
            base = 5 + i * 5
            self.progress(base, "Lade %s (%s) ..." % (c.source, c.version))
            try:
                p = sources.fetch_candidate(c, self.info["pm"],
                                            lambda pc, b=base: self.progress(b + pc * 0.8, "Download und Installation ..."))
                ver, sr = self._verify(p)
            except Exception as ex:
                log("Kandidat %r verworfen: %s" % (c, ex))
                errors.append("%s: %s" % (c.source, ex))
                continue
            if sr:
                self.staged_binary, self.candidate, self.bin_version, self.bin_streamrelay = p, c, ver, True
                break
            if fallback is None:
                keep = p + ".fallback"
                shutil.copy(p, keep)
                fallback = (keep, c, ver)
            log("%r hat kein StreamRelay - suche weiter" % c)
        if not self.staged_binary and fallback:
            self.staged_binary, self.candidate, self.bin_version = fallback
            self.bin_streamrelay = False
            self.warnings.append("Keine OSCam mit StreamRelay gefunden – installiert: %s %s"
                                 % (fallback[1].source, fallback[2]))
        if not tried:
            if choice:
                raise InstallError("Die gewählte OSCam (%s) ist für dieses Image/diese Box nicht verfügbar "
                                   "oder die Quelle ist nicht erreichbar." % sources.SOURCE_TITLES.get(choice, choice))
            raise InstallError("Keine OSCam-Quelle für %s erreichbar. Internetverbindung prüfen." % self.info["arch"])
        if not self.staged_binary:
            raise InstallError("Keine passende OSCam gefunden:\n" + "\n".join(errors))
        if self.candidate.version and self.bin_version == "?":
            self.bin_version = self.candidate.version
        self.progress(100, "OSCam %s bereit (%s)" % (self.bin_version, self.candidate.source))
        log("Gewaehlt: %r Version %s StreamRelay=%s" % (self.candidate, self.bin_version, self.bin_streamrelay))
        return self.candidate

    # =================================================================== 4
    def step4_files(self):
        log("===== Schritt 4: Dateien einrichten =====")
        s = self.settings
        # 1 Cloud-Dateien laden (Konfig-Vorlagen evtl. aus eigenem Manifest)
        self.item("cloud", "Cloud-Dateien laden ...")
        # 2 Binary kopieren
        if not os.path.isdir(R("/usr/bin")):
            os.makedirs(R("/usr/bin"))
        tmpbin = R(self.bin_path + ".new")
        shutil.copy(self.staged_binary, tmpbin)
        self.item("bin", "OSCam-Binärdatei kopieren ...")
        # 3 Startskript
        conf = self._choose_conf_dir()
        ctl = templates.fill(templates.CTL, bin=self.bin_path, conf=conf, name=self.name,
                             run=RUN_DIR, statedir=STATE_DIR,
                             wdint=os.environ.get("OSCW_WDINT", "30"))
        if R(""):
            ctl = ctl.replace('BIN="%s"' % self.bin_path, 'BIN="%s"' % R(self.bin_path)) \
                     .replace('CONF="%s"' % conf, 'CONF="%s"' % R(conf)) \
                     .replace('RUN="%s"' % RUN_DIR, 'RUN="%s"' % R(RUN_DIR)) \
                     .replace('WDFLAG="%s' % STATE_DIR, 'WDFLAG="%s' % R(STATE_DIR)) \
                     .replace("LOG=/tmp/oscam_wizard.log", "LOG=%s" % R("/tmp/oscam_wizard.log"))
        write(self.ctl_path, ctl, 0o755)
        self.item("ctl", "Startskript kopieren ...")
        # 4 Konfiguration
        self._write_configs(conf)
        self.item("conf", "Konfigurationsdateien kopieren ...")
        # 5 Whitelist (wird in apply_mode passend zum Modus gesetzt)
        self.item("whitelist", "Whitelist für SoftCSA geleert (gesichert) ..." if self.mode == "softcsa"
                  else "oscam.whitelist für StreamRelay kopieren ...")
        # 6 Umbenennen
        os.rename(tmpbin, R(self.bin_path))
        self.item("rename", "Dateien umbenennen (falls nötig) ...")
        # 7 Rechte
        for p in (self.bin_path, self.ctl_path):
            os.chmod(R(p), 0o755)
        self.item("chmod", "Berechtigungen auf 755 setzen ...")
        # 8 Zeilenumbrueche
        fixed = self._fix_line_endings([self.ctl_path] + [conf + "/" + f for f in
                                       ("oscam.conf", "oscam.server", "oscam.user", "oscam.dvbapi",
                                        "oscam.srvid", "oscam.services")])
        self.item("eol", "Zeilenumbrüche / Zeichentabelle anpassen ...")
        log("Zeilenumbrueche korrigiert in %d Dateien" % fixed)
        self.state.update({"binary": self.bin_path, "conf_dir": conf, "name": self.name})
        return True

    def _choose_conf_dir(self):
        found = (self.existing or {}).get("config_dirs") or system.find_config_dirs()
        default = "/etc/tuxbox/config/oscam"
        if self.info["family"] == "vti" and not found:
            default = "/etc/tuxbox/config/oscam"
        conf = found[0] if found else default
        if not os.path.isdir(R(conf)):
            os.makedirs(R(conf))
        log("Konfig-Ordner: %s" % conf)
        return conf

    def _write_configs(self, conf):
        s = self.settings
        kw = dict(srport=s.get("streamrelay_port", 17999), webport=s.get("webif_port", 8888))
        files = {"oscam.conf": templates.OSCAM_CONF, "oscam.user": templates.OSCAM_USER,
                 "oscam.server": templates.OSCAM_SERVER, "oscam.dvbapi": templates.OSCAM_DVBAPI}
        for fn, tpl in files.items():
            p = conf + "/" + fn
            if not exists(p):
                write(p, templates.fill(tpl, **kw), 0o644)
                log("neu: %s" % p)
            else:
                log("beibehalten: %s" % p)
        self.enforce_dvbapiau(conf)
        self.apply_mode(conf)

    def enforce_dvbapiau(self, conf):
        """dvbapiau: au = 1, group = 1-9. Andere Accounts bleiben unangetastet."""
        p = conf + "/oscam.user"
        old = read(p)
        out, block, found = [], None, False

        def flush(b):
            if b is None:
                return
            is_dv = any(re.match(r"\s*user\s*=\s*dvbapiau\s*$", l, re.I) for l in b[1:])
            if is_dv:
                vals = dict((m.group(1).lower(), re.sub(r"\s+", "", m.group(2)))
                            for m in (re.match(r"\s*(au|group)\s*=\s*(.*?)\s*$", l, re.I) for l in b[1:]) if m)
                if vals.get("au") == "1" and vals.get("group") == "1,2,3,4,5,6,7,8,9":
                    out.extend(b)       # schon richtig: Datei bleibt Zeichen fuer Zeichen gleich
                    return True
                b = [l for l in b if not re.match(r"\s*(au|group)\s*=", l, re.I)]
                # vor evtl. Leerzeilen am Blockende einfuegen
                k = len(b)
                while k > 1 and not b[k - 1].strip():
                    k -= 1
                b[k:k] = ["%-30s= 1" % "au", "%-30s= 1,2,3,4,5,6,7,8,9" % "group"]
            out.extend(b)
            return is_dv
        for l in old.replace("\r\n", "\n").split("\n"):
            if l.strip().startswith("["):
                if flush(block):
                    found = True
                block = [l]
            elif block is None:
                out.append(l)
            else:
                block.append(l)
        if flush(block):
            found = True
        txt = "\n".join(out).rstrip("\n") + "\n"
        if not found:
            txt += "\n[account]\n%-30s= dvbapiau\n%-30s= 1\n%-30s= 1,2,3,4,5,6,7,8,9\n" % ("user", "au", "group")
        if txt != old:
            write(p, txt)
            log("oscam.user: dvbapiau (au 1, Gruppen 1-9) gesetzt")

    # ------------------------------------------------------------ Modus
    WL = "/etc/enigma2/whitelist_streamrelay"
    WL_BACKUP = "/etc/enigma2/whitelist_streamrelay.oscw_backup"

    @staticmethod
    def _ini_set(txt, section, key, value):
        """key = value in [section] setzen (Abschnitt wird bei Bedarf angelegt)."""
        lines = txt.split("\n")
        start = None
        for i, l in enumerate(lines):
            if l.strip().lower() == "[%s]" % section:
                start = i
                break
        if start is None:
            body = txt.rstrip("\n")
            return body + "\n\n[%s]\n%-30s= %s\n" % (section, key, value), None
        end = len(lines)
        for j in range(start + 1, len(lines)):
            if lines[j].strip().startswith("["):
                end = j
                break
        for j in range(start + 1, end):
            m = re.match(r"\s*%s\s*=\s*(.*)$" % re.escape(key), lines[j], re.I)
            if m:
                old = m.group(1).strip()
                lines[j] = "%-30s= %s" % (key, value)
                return "\n".join(lines), old
        lines.insert(start + 1, "%-30s= %s" % (key, value))
        return "\n".join(lines), None

    @staticmethod
    def _ini_get(txt, section, key):
        sec = None
        for l in txt.split("\n"):
            st = l.strip()
            if st.startswith("["):
                sec = st.lower()
                continue
            if sec == "[%s]" % section:
                m = re.match(r"\s*%s\s*=\s*(.*)$" % re.escape(key), l, re.I)
                if m:
                    return m.group(1).strip()
        return None

    def apply_mode(self, conf=None):
        """oscam.conf + Enigma2-Whitelist passend zum Modus einstellen."""
        conf = conf or self.state.get("conf_dir") or self.conf_dir
        s = self.settings
        p = conf + "/oscam.conf"
        txt = read(p)
        if self.mode == "dmxcsa":
            # dmxcsa: kein StreamRelay, Steuerwoerter ueber die CA-ioctls (extended_cw_api = 1)
            if self._ini_get(txt, "streamrelay", "stream_relay_enabled") is not None:
                txt, _ = self._ini_set(txt, "streamrelay", "stream_relay_enabled", "0")
            txt, _ = self._ini_set(txt, "dvbapi", "extended_cw_api", "1")
            log("Modus dmxcsa: extended_cw_api = 1, stream_relay_enabled = 0")
        elif self.mode == "softcsa":
            txt, _ = self._ini_set(txt, "streamrelay", "stream_relay_enabled", "0")
            old = self._ini_get(txt, "dvbapi", "pmt_mode")
            if old != "6" and "pmt_mode_before" not in self.state:
                self.state["pmt_mode_before"] = old if old is not None else ""
            txt, _ = self._ini_set(txt, "dvbapi", "pmt_mode", "6")
            log("Modus SoftCSA: stream_relay_enabled = 0, pmt_mode = 6")
        else:
            if self._ini_get(txt, "streamrelay", "stream_relay_port") is None:
                txt, _ = self._ini_set(txt, "streamrelay", "stream_relay_port", s.get("streamrelay_port", 17999))
            txt, _ = self._ini_set(txt, "streamrelay", "stream_relay_enabled", "1")
            if "pmt_mode_before" in self.state:   # nur zuruecksetzen, was wir selbst geaendert haben
                before = self.state.pop("pmt_mode_before")
                txt, _ = self._ini_set(txt, "dvbapi", "pmt_mode", before or "0")
                log("pmt_mode zurueck auf %s" % (before or "0"))
            log("Modus StreamRelay: stream_relay_enabled = 1")
        write(p, txt if txt.endswith("\n") else txt + "\n")
        # Whitelist (dmxcsa: wie SoftCSA keine Relay-Liste)
        if self.mode in ("softcsa", "dmxcsa"):
            cur = read(self.WL)
            if cur.strip():
                write(self.WL_BACKUP, cur)
                write(self.WL, "")
                log("Whitelist gesichert nach %s und geleert" % self.WL_BACKUP)
            elif not exists(self.WL):
                write(self.WL, "")
        else:
            if exists(self.WL_BACKUP) and not read(self.WL).strip():
                write(self.WL, read(self.WL_BACKUP))
                os.remove(R(self.WL_BACKUP))
                log("Whitelist aus Sicherung wiederhergestellt")
            elif not exists(self.WL):
                write(self.WL, "")
                log("Whitelist angelegt: %s" % self.WL)
        self.state["mode"] = self.mode

    def switch_mode(self, mode):
        """Spaeter umschalten (CLI/GUI): Sicherung, Konfig anpassen, OSCam neu starten."""
        if mode not in ("streamrelay", "softcsa", "dmxcsa"):
            raise InstallError("Unbekannter Modus: %s" % mode)
        if not self.state.get("binary"):
            raise InstallError("Keine Installation des Assistenten gefunden")
        self.info = system.analyse()
        if mode == "softcsa" and not self.info.get("softcsa"):
            raise InstallError("Dieses Image unterstützt kein SoftCSA")
        self.name = self.state.get("name", "oscam")
        self.existing = system.find_existing()
        self.backup()
        self.mode = mode
        self.apply_mode()
        save_json(STATE_FILE, self.state)
        ctl = R(self.ctl_path) if R("") else self.ctl_path
        run("%s restart" % ctl, 60)
        return self._wait_running(15)

    def _fix_line_endings(self, paths):
        n = 0
        for p in paths:
            if not exists(p):
                continue
            with open(R(p), "rb") as f:
                data = f.read()
            new = data
            if new.startswith(b"\xef\xbb\xbf"):
                new = new[3:]
            new = new.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
            try:
                new.decode("utf-8")
            except UnicodeDecodeError:
                new = new.decode("latin-1").encode("utf-8")
            if new != data:
                with open(R(p), "wb") as f:
                    f.write(new)
                n += 1
        return n

    # =================================================================== 5
    LIB_GLOBS = ["/usr/lib/libdvbcsa.so*", "/lib/libdvbcsa.so*", "/usr/local/lib/libdvbcsa.so*",
                 "/usr/lib/*/libdvbcsa.so*"]

    def has_libdvbcsa(self):
        for g in self.LIB_GLOBS:
            if glob.glob(R(g)):
                return True
        return False

    def step5_library(self):
        log("===== Schritt 5: libdvbcsa =====")
        self.progress(5, "Prüfe libdvbcsa1 ...")
        if self.has_libdvbcsa():
            self.lib_status = "vorhanden"
            self.item("lib", "libdvbcsa1 bereits vorhanden")
        else:
            pm = self.info["pm"]
            self.progress(30, "Installiere libdvbcsa1 ...")
            for pkg in ("libdvbcsa1", "libdvbcsa"):
                if pm == "opkg":
                    run("opkg install %s" % pkg, 300)
                elif pm == "apt":
                    run("apt-get install -y %s" % pkg, 300)
                if self.has_libdvbcsa():
                    break
            if not self.has_libdvbcsa():
                self._lib_from_manifest()
            if self.has_libdvbcsa():
                self.lib_status = "installiert"
                self.item("lib", "libdvbcsa1 wird installiert ...")
            else:
                self.lib_status = "fehlt"
                self.item("lib", "libdvbcsa1 nicht verfügbar", ok=False)
                self.warnings.append("libdvbcsa1 konnte nicht installiert werden "
                                     "(nur kritisch, wenn die OSCam sie dynamisch braucht)")
        self.progress(80, "Zeilenumbrüche / Zeichentabelle werden angepasst ...")
        self._fix_line_endings([self.state.get("conf_dir", self.conf_dir) + "/oscam.conf"])
        self.item("eol2", "Zeilenumbrüche / Zeichentabelle werden angepasst ...")
        # Binary muss jetzt starten
        ver, sr, out = system.binary_version(self.bin_path)
        if not ver and not os.environ.get("OSCW_SKIP_ARCHCHECK"):
            raise InstallError("OSCam startet nicht: %s" % out.strip()[:300])
        if ver:
            self.bin_version, self.bin_streamrelay = ver, sr or self.bin_streamrelay
        self.progress(100, "Installiere libdvbcsa1 ...")
        return self.lib_status

    def _lib_from_manifest(self):
        url = self.settings.get("custom_manifest_url")
        if not url:
            return
        try:
            import json
            man = json.loads(sources.fetch_text(url))
            e = man.get("libdvbcsa", {}).get(self.info["arch"])
            if not e:
                return
            dest = R("/tmp/libdvbcsa.pkg")
            sources.download(e["url"], dest)
            if e.get("sha256") and sources.sha256(dest) != e["sha256"]:
                log("libdvbcsa SHA256 falsch")
                return
            if dest.endswith(".pkg"):
                with open(dest, "rb") as f:
                    head = f.read(8)
                if head.startswith(b"!<arch>"):
                    sources.extract_data(dest, R("/"))
                else:
                    shutil.copy(dest, R("/usr/lib/libdvbcsa.so.1"))
                    os.chmod(R("/usr/lib/libdvbcsa.so.1"), 0o755)
            run("ldconfig 2>/dev/null", 30)
        except Exception as ex:
            log("libdvbcsa aus Manifest fehlgeschlagen: %s" % ex)

    # =================================================================== 6
    def step6_scripts(self):
        log("===== Schritt 6: Skriptverwaltung =====")
        d = "/usr/script"
        plugin = PLUGIN_DIR
        for fn, tpl in (("oscam_installieren.sh", templates.SCRIPT_INSTALL),
                        ("oscam_autoupdate.sh", templates.SCRIPT_UPDATE)):
            write(d + "/" + fn, templates.fill(tpl, plugin=plugin), 0o755)
            self.scripts_installed.append(d + "/" + fn)
            self.item(fn, fn)
        return self.scripts_installed

    # =================================================================== 7
    def step7_start(self):
        log("===== Schritt 7: OSCam starten =====")
        fam = self.info["family"]
        ctl = R(self.ctl_path) if R("") else self.ctl_path
        # Andere laufende Softcams stoppen (Ports/dvbapi wuerden kollidieren)
        self.stop_running_softcams()
        autostart = self._setup_autostart(fam, ctl)
        self.item("autostart", "Startskript (autostart) ist konfiguriert ...")
        # Watchdog-Flag
        write(STATE_DIR + "/watchdog.enabled", "1\n")
        rc, out = run("%s start" % ctl, 60)
        ok = self._wait_running(15)
        self.item("start", "OSCam wird jetzt gestartet ...", ok=ok)
        st = self.service_status()
        self.item("status", "Dienststatus wird geprüft ...", ok=st["running"])
        rc2, out2 = run("%s status" % ctl, 20)
        wd = "Watchdog aktiv" in out2
        self.item("watchdog", "Watchdog (Supervisor) wird aktiviert ...", ok=wd)
        self.started = ok
        self.state.update({"autostart": autostart, "watchdog": wd})
        if not ok:
            self.warnings.append("OSCam startet nach einem Receiver-Neustart automatisch.")
        return ok, st

    def _setup_autostart(self, fam, ctl):
        name = self.name
        if fam == "oea":
            sc = "/etc/init.d/softcam." + name
            write(sc, templates.fill(templates.SOFTCAM_OEA, ctl=ctl, name=name), 0o755)
            link = R("/etc/init.d/softcam")
            if os.path.lexists(link):
                os.remove(link)
            os.symlink("softcam." + name, link)
            if not glob.glob(R("/etc/rc*.d/S*softcam")) and which("update-rc.d"):
                run("update-rc.d softcam defaults 50", 30)
            return sc + " (+ Link /etc/init.d/softcam)"
        if fam == "vti":
            cam = "/usr/script/%s_cam.sh" % name.replace("-", "_")
            write(cam, templates.fill(templates.VTI_CAM, ctl=ctl), 0o755)
            # aktive Cam fuer den VTI CamManager (S98CamManager startet current_cam.sh beim Boot)
            cur = R("/etc/init.d/current_cam.sh")
            if os.path.lexists(cur):
                os.remove(cur)
            os.symlink(cam, cur)
            log("VTI: /etc/init.d/current_cam.sh -> %s" % cam)
            init = "/etc/init.d/oscam-sr"
            write(init, templates.fill(templates.INIT_GENERIC, ctl=ctl, name="oscam-sr"), 0o755)
            self._rc_links("oscam-sr", 90)
            return "%s + %s" % (cam, init)
        # dreamos
        if which("systemctl") or exists("/bin/systemctl"):
            unit = "/etc/systemd/system/oscam-sr.service"
            write(unit, templates.fill(templates.SYSTEMD_UNIT, ctl=ctl), 0o644)
            run("systemctl daemon-reload", 30)
            run("systemctl enable oscam-sr.service", 30)
            return unit
        init = "/etc/init.d/oscam-sr"
        write(init, templates.fill(templates.INIT_GENERIC, ctl=ctl, name="oscam-sr"), 0o755)
        self._rc_links("oscam-sr", 90)
        return init

    def _rc_links(self, name, prio):
        if which("update-rc.d"):
            run("update-rc.d %s defaults %d" % (name, prio), 30)
            return
        for lvl in ("2", "3", "4", "5"):
            d = R("/etc/rc%s.d" % lvl)
            if os.path.isdir(d):
                l = os.path.join(d, "S%d%s" % (prio, name))
                if not os.path.lexists(l):
                    os.symlink("../init.d/" + name, l)

    def _pid(self):
        p = read(RUN_DIR + "/%s.pid" % self.name).strip()
        return int(p) if p.isdigit() else None

    def _wait_running(self, sec):
        end = time.time() + sec
        while time.time() < end:
            pid = self._pid()
            if pid and os.path.exists("/proc/%d" % pid):
                return True
            time.sleep(0.5)
        return False

    @staticmethod
    def _listening(port):
        hx = ":%04X" % int(port)
        for f in ("/proc/net/tcp", "/proc/net/tcp6"):
            try:
                for l in open(f).read().splitlines()[1:]:
                    parts = l.split()
                    if parts[1].endswith(hx) and parts[3] == "0A":
                        return True
            except Exception:
                pass
        return False

    def service_status(self):
        pid = self._pid()
        running = bool(pid and os.path.exists("/proc/%d" % pid))
        s = self.settings
        return {"running": running, "pid": pid,
                "webif": self._listening(s.get("webif_port", 8888)),
                "streamrelay_port": self._listening(s.get("streamrelay_port", 17999))}

    # =================================================================== 8
    def step8_finish(self):
        log("===== Schritt 8: Abschluss =====")
        self.state.update({
            "wizard_version": VERSION, "version": self.bin_version,
            "source": self.candidate.source if self.candidate else self.state.get("source"),
            "source_version": self.candidate.version if self.candidate else self.state.get("source_version"),
            "streamrelay": self.bin_streamrelay, "arch": self.info["arch"],
            "image": "%s %s" % (self.info["image"], self.info["image_version"]),
            "family": self.info["family"], "installed": time.strftime("%Y-%m-%d %H:%M:%S"),
            "last_backup": self.backup_path, "libdvbcsa": self.lib_status,
            "scripts": self.scripts_installed, "mode": self.mode,
        })
        save_json(STATE_FILE, self.state)
        st = self.service_status()
        summary = [
            (("SoftCSA eingerichtet (StreamRelay aus, pmt_mode 6)", self.info.get("softcsa", False))
             if self.mode == "softcsa" else
             ("StreamRelay eingerichtet (OSCam für StreamRelay)", self.bin_streamrelay)),
            ("libdvbcsa1 installiert", self.lib_status in ("vorhanden", "installiert")),
            (("StreamRelay-Whitelist geleert (Sicherung vorhanden)", not read(self.WL).strip())
             if self.mode == "softcsa" else
             ("oscam.whitelist vorhanden (für StreamRelay)", exists(self.WL))),
            ("Skriptverwaltung eingerichtet (%d Skripte)" % len(self.scripts_installed), bool(self.scripts_installed)),
            ("Watchdog aktiv (Supervisor / Auto-Restart)", bool(self.state.get("watchdog"))),
            ("Dienst läuft (OSCam ist aktiv)", st["running"]),
        ]
        return summary

    # ============================================================ komplett
    def run_all(self, remove_existing=False, skip_scripts=False, mode=None):
        ex = self.step1_check()
        if ex["found"]:
            self.step1_decide(remove_existing)
        self.step2_analyse()
        if not self.info["suitable"]:
            raise InstallError("; ".join(self.info["problems"]))
        if mode:
            if mode == "softcsa" and not self.info.get("softcsa"):
                raise InstallError("Dieses Image unterstützt kein SoftCSA")
            self.mode = mode
        self.step3_install()
        self.step4_files()
        self.step5_library()
        if not skip_scripts:
            self.step6_scripts()
        self.step7_start()
        return self.step8_finish()

    # ============================================================ Update
    def update(self, force=False):
        log("===== Auto-Update =====")
        if not self.state.get("binary"):
            raise InstallError("Keine Installation des Assistenten gefunden")
        self.name = self.state.get("name", "oscam")
        self.info = system.analyse()
        old = self.state.get("version")
        old_src = self.state.get("source_version") or old
        order = list(self.settings.get("source_order", []))
        src = self.state.get("source")
        if src in order:  # zuerst die Quelle der Installation
            order.remove(src)
            order.insert(0, src)
        s2 = dict(self.settings, source_order=order)
        c = next(iter(sources.candidates(s2, self.info)), None)
        if c is None:
            raise InstallError("Keine Quelle erreichbar")
        if not force and c.version and old_src and _vnum(c.version) <= _vnum(old_src):
            log("Kein Update noetig (installiert %s, verfuegbar %s)" % (old, c.version))
            return False, old, c.version
        self.existing = system.find_existing()
        self.backup()
        p = sources.fetch_candidate(c, self.info["pm"])
        ver, sr = self._verify(p)
        ctl = R(self.ctl_path) if R("") else self.ctl_path
        run("%s stop" % ctl, 30)
        shutil.copy(p, R(self.bin_path) + ".new")
        os.chmod(R(self.bin_path) + ".new", 0o755)
        os.rename(R(self.bin_path) + ".new", R(self.bin_path))
        run("%s start" % ctl, 60)
        ok = self._wait_running(15)
        if not ok:
            log("Neue Version startet nicht -> Rollback")
            self.restore(self.backup_path)
            raise InstallError("Update fehlgeschlagen, alte Version wiederhergestellt")
        self.state.update({"version": ver if ver != "?" else c.version, "streamrelay": sr,
                           "source": c.source, "source_version": c.version,
                           "last_backup": self.backup_path, "updated": time.strftime("%Y-%m-%d %H:%M:%S")})
        save_json(STATE_FILE, self.state)
        return True, old, self.state["version"]

    # ============================================================ Restore
    def restore(self, path=None):
        path = path or self.state.get("last_backup")
        if not path or not exists(path):
            raise InstallError("Sicherung nicht gefunden: %s" % path)
        log("Stelle Sicherung wieder her: %s" % path)
        if exists(self.ctl_path):
            run("%s stop" % R(self.ctl_path), 30)
        tf = tarfile.open(R(path), "r:gz")
        for m in tf.getmembers():
            if m.name.startswith("/") or ".." in m.name.split("/"):
                continue
            tgt = R("/" + m.name)
            if os.path.lexists(tgt) and not os.path.isdir(tgt):
                os.remove(tgt)
            tf.extract(m, R("/") if R("") else "/")
        tf.close()
        if exists("/etc/init.d/softcam"):
            run("%s start" % R("/etc/init.d/softcam"), 60)
        return True


def _vnum(v):
    m = re.search(r"(\d{4,6})", str(v))
    return int(m.group(1)) if m else 0

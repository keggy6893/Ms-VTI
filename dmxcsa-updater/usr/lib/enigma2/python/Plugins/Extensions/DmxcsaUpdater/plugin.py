# -*- coding: utf-8 -*-
# dmxcsa-Updater: zeigt die Versionsauswahl am Fernseher (Skin der Box, ChoiceBox).
# Der Updater (Shell) schreibt /tmp/dmxcsa-wahl.json, dieses Plugin zeigt die Liste
# und schreibt die Antwort nach /tmp/dmxcsa-wahl.antwort. Python 2 und 3.
from __future__ import absolute_import, print_function

import os
import json
import subprocess

from enigma import eTimer
from Plugins.Plugin import PluginDescriptor
from Screens.ChoiceBox import ChoiceBox

ANFRAGE = "/tmp/dmxcsa-wahl.json"
GEZEIGT = "/tmp/dmxcsa-wahl.gezeigt"
ANTWORT = "/tmp/dmxcsa-wahl.antwort"
LEBT = "/tmp/dmxcsa-wahl.lebt"


def _s(x):
    """Python 2: Unicode -> UTF-8-Bytes (enigma2 erwartet str), Python 3: unveraendert."""
    if str is bytes and not isinstance(x, str):
        return x.encode("utf-8")
    return x


def _schreibe(pfad, text):
    try:
        tmp = pfad + ".tmp"
        with open(tmp, "w") as f:
            f.write(text)
        os.rename(tmp, pfad)
    except Exception as ex:
        print("[dmxcsa-Updater] Schreiben %s: %s" % (pfad, ex))


class Waechter(object):
    """Prueft alle 3 Sekunden, ob der Updater eine Auswahl anzeigen moechte."""

    def __init__(self, session):
        self.session = session
        self.dialog = None
        self.zu_timer = eTimer()
        self.timer = eTimer()
        try:
            self.timer.callback.append(self.pruefen)
            self.zu_timer.callback.append(self.zeit_um)
        except AttributeError:  # DreamOS / neuere enigma2
            self.timer_conn = self.timer.timeout.connect(self.pruefen)
            self.zu_conn = self.zu_timer.timeout.connect(self.zeit_um)
        self.timer.start(3000, False)
        self.pruefen()

    def pruefen(self):
        _schreibe(LEBT, "1")  # zeigt dem Updater: Plugin laeuft
        if self.dialog is not None or not os.path.exists(ANFRAGE):
            return
        try:
            with open(ANFRAGE) as f:
                d = json.load(f)
            os.rename(ANFRAGE, GEZEIGT)
        except Exception as ex:
            print("[dmxcsa-Updater] Anfrage defekt: %s" % ex)
            try:
                os.remove(ANFRAGE)
            except Exception:
                pass
            return
        liste = []
        for e in d.get("eintraege", []):
            text = e[0] if not e[1] else "%s   (%s)" % (e[0], e[1])
            liste.append((_s(text), _s(e[2])))
        titel = _s(d.get("titel", "dmxcsa - Version waehlen"))
        try:
            self.dialog = self.session.openWithCallback(self.fertig, ChoiceBox, title=titel, list=liste)
        except TypeError:
            self.dialog = self.session.openWithCallback(self.fertig, ChoiceBox, titel, liste)
        sek = int(d.get("timeout", 60))
        if sek > 0:
            self.zu_timer.start(sek * 1000, True)

    def zeit_um(self):
        if self.dialog is not None:
            try:
                self.dialog.close(None)
            except Exception:
                self.fertig(None)

    def fertig(self, wahl):
        self.zu_timer.stop()
        self.dialog = None
        antwort = wahl[1] if wahl else "behalten"
        if not isinstance(antwort, str):
            antwort = antwort.decode("utf-8") if isinstance(antwort, bytes) else str(antwort)
        _schreibe(ANTWORT, antwort)
        print("[dmxcsa-Updater] Auswahl: %s" % antwort)


waechter = None


def sessionstart(reason, session=None, **kwargs):
    global waechter
    if reason == 0 and session is not None and waechter is None:
        waechter = Waechter(session)


def menue(session, **kwargs):
    # Liste jederzeit oeffnen: der Updater sammelt die Versionen und schreibt die Anfrage
    subprocess.Popen("(/usr/bin/dmxcsa-update wahl) </dev/null >/dev/null 2>&1 &", shell=True)


def Plugins(**kwargs):
    return [
        PluginDescriptor(where=PluginDescriptor.WHERE_SESSIONSTART, fnc=sessionstart),
        PluginDescriptor(name="dmxcsa Version", description="dmxcsa-Version waehlen (Downgrade / neueste)",
                         where=PluginDescriptor.WHERE_PLUGINMENU, fnc=menue),
    ]

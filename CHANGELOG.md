# Changelog – dmxcsa Monitor + Updater

## 1.0.77 (5. Dezember 2026)

- **„AKTIV/NICHT AKTIV" auf preview2/3 zuverlässiger.** Wird ein Sender von der **Hardware** entschlüsselt (`algo=0 (hardware)`, 0 Pakete für dmxcsa), stand im Monitor fälschlich „AKTIV", weil nur auf „keys held" geprüft wurde – die Zeile steht aber auch bei Hardware-Entschlüsselung. Jetzt gilt dmxcsa nur als aktiv, wenn ein **CSA-ALT-Slot wirklich Pakete verarbeitet** (bzw. die `ACTIVE:`-Zeile gesetzt ist). Mit echten preview3-Dumps auf beiden Seiten geprüft; preview4 unverändert.

## 1.0.76 (5. Dezember 2026)

- **Verzögerung bleibt nach Modul-Neustart erhalten.** Lud das dmxcsa-Modul über `autoload` neu (z. B. nach GUI-Neustart), wurde der gemerkte Delay nicht zurückgeschrieben und stand wieder auf dem Modul-Default (auf manchen Boxen „aus"). Jetzt wird der gespeicherte Wert beim Laden direkt als `modprobe`-Parameter mitgegeben **und** nach dem Laden erneut angewendet – der Delay überlebt jeden Modul-Reload.
- **Verzögerungs-Anzeige korrekt beschriftet.** Der Monitor zeigt jetzt sauber „Automatisch" / „Aus" / „X ms" (bei preview4 kam teils das englische „automatic" bzw. „off" durch, oder „automatisch" wurde als „aus" missverstanden). Rein die Anzeige – der Wert war immer korrekt.
- **Falsche „dmxcsa läuft NICHT"-Meldung nach dem Neustart behoben.** Die Nach-Boot-Prüfung erkannte preview4 nicht (sie suchte nur das alte `enabled=1`, preview4 schreibt `state enabled`) und meldete deshalb auf preview4-Boxen „läuft NICHT", obwohl dmxcsa lief. Jetzt werden beide Formate erkannt.

## 1.0.75 (5. Dezember 2026)

- **preview4 wird korrekt angezeigt und als aktiv erkannt.** dmxcsa 2.0-preview4 bringt ein komplett neues `/proc/dmxcsa`-Format (Blöcke `state` / `since load` / `this service` / `slots`). Monitor **und** Updater haben jetzt einen eigenen preview4-Parser – rückwärtskompatibel zu preview3. Vorher zeigte der Monitor „dmxcsa ?/aus/0 %" und der Updater meldete „läuft nicht", obwohl preview4 einwandfrei entschlüsselte.
- **Install gepinnter Versionen (z. B. preview4) netz-robust.** Der Download im Installer hatte keinen Wiederholversuch – ein kurzer Netz-/TLS-Hänger führte zum Abbruch mit irreführendem „HTTP 000". Jetzt mehrere Versuche mit kurzer Wartezeit (wget, dann curl als Fallback), echter HTTP-Status statt pauschal 000, und `set -e`-sicher.
- **Versionsmenü wieder leichtgewichtig.** Die Auswahlliste kommt über die schlanke `/tags`-API (enthält Prereleases) statt der schweren Releases-Liste – kein schwerer API-Call mehr direkt vor dem Install.
- Hinweis für DreamOS: preview4 liegt im Modul-Repo nur als `.ipk` vor (kein `.deb`); auf original DreamOS ist preview4 daher noch nicht installierbar – der Updater stellt in dem Fall sauber zurück.

## 1.0.74 (5. Dezember 2026)

- **Prerelease-Versionen (z. B. 2.0-preview4) erscheinen jetzt im Versionsmenü.** Bisher wurde die Auswahlliste aus dem Atom-Feed geladen, der Prereleases nicht anzeigt – deshalb endete das Menü bei `2.0-preview3`, obwohl `2.0-preview4` längst mit allen Box-Paketen veröffentlicht war. Die Liste kommt nun aus der Releases-API (neueste zuerst, inklusive Previews) mit `/tags`-API und Atom-Feed als Rückfall. `preview4` ist damit wählbar und installierbar.
- **Auto-Update bleibt bewusst auf echten Vollversionen** (`releases/latest`): Previews werden **nicht** automatisch verteilt, sondern nur, wer sie im Menü ausdrücklich auswählt, bekommt sie. Keine ungetesteten Previews auf allen Boxen.
- **Hängende „wird aktualisiert"-Anzeige behoben:** Die Info-Box während des Plugin-Updates blieb bei manchen Boxen dauerhaft stehen. Sie hat jetzt ein Zeitlimit (5 Min) und wird nach dem Update zusätzlich aktiv geschlossen.

## 1.0.73 (5. Dezember 2026)

- **OSCam-Modus-Erkennung:** Der Monitor erkennt jetzt, wenn ein anderer Entschlüsseler dmxcsa den Stream wegnimmt – entweder **enigma-SoftCSA** (libdvbcsa im enigma2-Prozess geladen) oder **OSCam-StreamRelay** (`stream_relay_enabled=1` in der aktiven oscam.conf, Pfad aus `/tmp/.oscam/oscam.version`). Steht dmxcsa dann nur „bereit", erscheint eine klare Warnung mit Lösungshinweis. Rein lesend.
- **Ein-Klick-Umstellung auf dmxcsa** (`softcsa-on`): findet die aktive oscam.conf, legt ein Backup an, setzt `stream_relay_enabled=0` + `extended_cw_api=1` und startet OSCam neu. `softcsa-off` stellt aus dem Backup wieder her. Die Lib `libdvbcsa` wird **nicht** angetastet (OSCam braucht sie).
- **Kette auch ohne `ACTIVE:`-Zeile korrekt:** Boxen im Modus „decoder on its own node" (z. B. GigaBlue) liefern kein `ACTIVE:`/`dvr…`. Die Kette wird jetzt aus dem echten Format abgeleitet – Quelle aus `demuxN -> descrambled`, Ausgang aus dem Shadow-Demux – also z. B. `demux1 → CSA-ALT → demux9 → Decoder` statt leerer Kästchen.
- **Status-Feld AKTIV/BEREIT:** In der Info-Zeile steht jetzt der echte Entschlüssel-Status, live aus `/proc/dmxcsa` ausgelesen – **AKTIV**, wenn wirklich entschlüsselt wird, **BEREIT**, wenn das Modul nur geladen ist (z. B. auf freien Sendern). Kein statisches Label.

## 1.0.72 (5. Dezember 2026)

- **FEHLER zählt nur noch echte Störungen** (Schreibfehler + Überläufe). Der normale Schlüssel-/Zap-Nachlauf (`no_key`, `pes_bad`) ist kein Fehler mehr und steckt weiter in „% entschlüsselt" – auf gesunden Boxen steht FEHLER damit auf **0** statt verwirrender Hunderter.
- **Fehlerzähler zurücksetzen** im grünen Menü (Nullpunkt; Anzeige startet wieder bei 0).
- **Fehlerprotokoll** liegt jetzt auf festem Speicher (übersteht Neustart) und zeigt oben immer eine **Aufschlüsselung** – nie wieder leer/verwirrend.

## 1.0.71 (5. Dezember 2026)

- **Hinweise am TV / „Frauen-Modus":** neuer Schalter (grünes Menü). Bei „aus" keine unaufgeforderten Fenster beim Schauen, Updates laufen still, Neustart nur im Standby – Störungen werden weiter angezeigt.
- **FEHLER-Feld** färbt nach dem aktuellen Zustand (grün „gesamt" statt orange, wenn gerade sauber).
- NCam-`ecm.info`-Pfade ergänzt; ECM-Label zeigt NCam bzw. OSCam korrekt an.

## 1.0.70 (4. Dezember 2026)

- **Verzögerung bleibt erhalten:** Der gewählte Wert wird dauerhaft gemerkt und nach jedem Update/Neustart automatisch wieder aufs Modul geschrieben (ca. 120 s nach dem Boot, plus stündlicher Cron). Kein manuelles Neu-Einstellen mehr.
- NCam-Erkennung fürs ECM-Label; leere Ketten-Kästchen werden aus `demux`/`dvr` abgeleitet, wenn die `ACTIVE`-Zeile fehlt.

## 1.0.69 (4. Dezember 2026)

- Live-Daten statt toter Nullen: Die vier Fehler-Zähler-Felder sind durch echte, bewegte Werte ersetzt – **Datenrate** (Mbit/s), **Pakete/s**, **Daten gesamt** (+ Zuwachs), **Pakete gesamt**, dazu eine kompakte **Fehler**-Zeile. Alle Live-Werte kommen aus dem geladenen Modul und laufen auf jedem aktiven CSA-ALT-Sender zuverlässig (auch wenn der Byte-Zähler auf dem Hardware-Weg 0 bleibt). Die Fehler-Diagnose bleibt über das FEHLERFREI-Badge und die 60-Sekunden-Leiste erhalten.
- Image-Anzeige verfeinert: VTi wird jetzt dreiteilig und korrekt angezeigt (z. B. `VTi 16.0.00`, aus der Versionsnummer dekodiert); opendreambox und weitere Images sauber erkannt.
- „Modul festgehalten" erscheint nur noch, wenn der Pin wirklich zur geladenen bzw. installierten `.ko` passt – veraltete Festhalten-Labels verschwinden von selbst.

## 1.0.68 (3. Dezember 2026)

- Monitor zeigt jetzt oben rechts neben der Box auch das **Image** an, z. B. „VU+ Duo 4K SE · OpenPLi scarthgap · Updater 1.0.68" oder „… · OpenATV 8.1 · …". So sieht man auf jedem Screenshot sofort, auf welchem Image er entstanden ist.
- Getestet auf OpenPLi scarthgap (VU+ Duo 4K SE): dmxcsa, Updater und Monitor laufen dort ohne Anpassung.
- Reine Anzeige-Erweiterung. Am dmxcsa-Modul und an OSCam ändert sich nichts.

## 1.0.67 (3. Dezember 2026)

- Monitor-Anzeige korrigiert: Die Zeile „Modul festgehalten … aktiv nach Neustart" konnte in seltenen Fällen eine veraltete Version anzeigen, obwohl längst die neuere lief (z. B. „preview1", obwohl preview3 aktiv war). Der Monitor liest die Version jetzt direkt aus dem tatsächlich geladenen bzw. installierten Modul – keine Falschanzeige mehr, heilt sich bei bestehenden Boxen von selbst.
- Reine Anzeige-Korrektur. Am dmxcsa-Modul und an OSCam ändert sich nichts.
- Danke an **nixmachen** für den Hinweis. 🙌

## 1.0.66 (2. Dezember 2026)

- Hinweis-Meldungen aufgeräumt: keine technischen Befehle mehr in den Texten, die der Nutzer sieht. Verbindungsprobleme werden automatisch erneut versucht.
- Kleinere Feinschliffe. Am dmxcsa-Modul und an OSCam ändert sich nichts.

## 1.0.65 (2. Dezember 2026)

Gilt für alle Boxen (OpenATV, VTi, OpenPLi, Egami, Dreambox … / Python 2 und 3).

### Update-Fenster
- Das Fenster „Plugin-Update verfügbar" erscheint jetzt direkt am laufenden TV – ohne dass man vorher den Monitor öffnen muss.
- Es schließt nach 15 Sekunden von allein (zählt als „später") und fragt höchstens 3× (alle 30 Minuten), dann ist Ruhe.

### Auto-Update-Schalter (grünes Menü)
- Neuer Schalter **„Auto-Update: AN/AUS"**.
- **AN** (Standard): Updates laufen lautlos im Hintergrund, danach nur ein kurzer Hinweis „bitte bei Gelegenheit neu starten".
- **AUS**: das Plugin fragt per Ja/Nein-Fenster.

### Update-Prüfung deutlich robuster
- Prüfung und Download nutzen jetzt vier Spiegel (raw.githubusercontent, jsDelivr, statically.io, githack) und die Reihenfolge **curl → wget → Python**.
- Behebt „Update-Prüfung fehlgeschlagen / nicht möglich" auf Boxen mit wackeligem wget oder alten Zertifikaten (z. B. VTi).
- Hinweistext korrigiert: bei Zertifikatsproblemen **„opkg install ca-certificates"**.

### Monitor
- **DATEN** zeigt zusätzlich den Zuwachs seit der letzten Aktualisierung (z. B. „+4,2 MB") – so sieht man sofort, ob dmxcsa arbeitet, auch wenn schon viele GB durch sind.
- **Haken ✓** bei der laufenden Version jetzt als Grafik → zeigt auch auf älteren Images (z. B. VTi 15) mit altem Font.
- **Statuszeile** klarer: „Auto-Update: an/aus" (Plugin-Selbstupdate) getrennt von „Modul festgehalten: …".
- **Schriftgröße per Taste 2** umschaltbar: 100 % / 115 % / 130 % (bleibt gespeichert).

### Behoben
- Beim manuellen Update blieb die Box „wird aktualisiert – bitte nichts drücken" stehen. Jetzt schließt sie sich und meldet „Update durchgeführt – bitte neu starten".

### Installation / Update
```
cd /tmp && rm -f i.sh && wget https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/i.sh && sh i.sh
```

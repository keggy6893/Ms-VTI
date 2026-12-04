# Changelog – dmxcsa Monitor + Updater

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

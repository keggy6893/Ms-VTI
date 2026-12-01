# Senderliste

Fertige Enigma2-Senderliste zum Verteilen per git/wget.

## Installieren (auf der Empfaenger-Box, eine Zeile)

```
wget -O /tmp/sl.sh https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/senderliste/update.sh && sh /tmp/sl.sh
```

Das Skript:
1. laedt `senderliste.tar.gz` von GitHub,
2. sichert die vorhandene Liste nach `/etc/enigma2/senderliste-backup-<datum>/`,
3. spielt die neue Liste nach `/etc/enigma2/` ein,
4. startet die Oberflaeche sauber neu (`init 4` -> `init 3`).

## Voraussetzung

Die Empfaenger-Box sollte die **gleiche Sat-/Tuner-Konfiguration** haben,
sonst tunen einzelne Sender nicht.

## Liste aktualisieren (Ersteller)

Neue Liste auf der eigenen Box packen und `senderliste.tar.gz` in diesem
Ordner ersetzen:

```
cd /etc/enigma2 && tar czf /tmp/senderliste.tar.gz lamedb* bouquets.* userbouquet.*
```

## Backup zuruecksetzen

Falls doch die alte Liste gebraucht wird:

```
cp -f /etc/enigma2/senderliste-backup-*/ * /etc/enigma2/ 2>/dev/null; init 4; sleep 5; init 3
```

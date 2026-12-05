# Ms – OSCam + dmxcsa (automatisch)

Für **VTI, OpenATV, OpenPLi und Egami** (ARM und MIPS). Kern: OSCam-Installationsassistent (keggy6893).

**Download:** https://github.com/keggy6893/Ms-VTI/raw/main/release/enigma2-plugin-extensions-ms_1.0.1_all.ipk

```
wget -O /tmp/ms.ipk https://github.com/keggy6893/Ms-VTI/raw/main/release/enigma2-plugin-extensions-ms_1.0.1_all.ipk && opkg update && opkg install /tmp/ms.ipk
```
Danach nichts drücken: Ms richtet alles im Hintergrund ein (2–5 Minuten) und startet die Box für dmxcsa neu.
Status und Protokoll: **Plugins → Ms**.

## Was Ms automatisch macht
- erkennt Receiver, Image, CPU, Kernel und Netzwerk (DNS wird nur repariert, wenn keiner geht)
- sichert die vorhandene OSCam-Config – sie bleibt erhalten
- OSCam: VTI aus `release/` dieses Repos (Prüfsumme), OpenATV/OpenPLi/Egami aus dem OE-Alliance-Softcam-Feed
- `oscam.user`: `dvbapiau` mit `au = 1`, Gruppen 1–9 · `oscam.conf`: `extended_cw_api = 1`, StreamRelay aus
- OSCam wird aktive Cam und startet bei jedem Boot
- dmxcsa: Installation (openATV-Feed, sonst GitHub) und **Auto-Update** per Cron (nachts) und beim Boot;
  neues Modul wird beim nächsten Neustart aktiv, nachts im Standby automatisch

## Nur dmxcsa aktuell halten: dmxcsa-Updater (ohne ipk)
Für alle, die **nur** dmxcsa automatisch aktualisieren wollen. OSCam, Config und Cam werden nicht angefasst. Braucht nur `wget`.

**Installieren / aktualisieren:**
```
wget -T 15 -O /tmp/i.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@82b7813/dmxcsa-updater/install.sh && sh /tmp/i.sh
```
**Entfernen** (das dmxcsa-Modul bleibt):
```
wget -T 15 -O /tmp/i.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@82b7813/dmxcsa-updater/install.sh && sh /tmp/i.sh remove
```
- prüft **jede Stunde** und bei jedem Start, installiert neue dmxcsa-Versionen (openATV-Feed oder GitHub)
- fehlt das Modul (z. B. nach Kernel-Update), wird es installiert
- Box im Standby (ohne Aufnahme): Neustart automatisch · Box an: Fenster **„Jetzt neu starten? Ja / Nein“** (einmal pro Version)
- alle Programmdateien werden per SHA256 geprüft; unvollständiger Download → nichts wird installiert
- alles steckt in **einer** Datei (`install.sh`), nur ein Download nötig
- ersetzt `dmxcsa-installer` 1.0.11 bzw. die alte Updater-ipk (Modul bleibt); mit Ms nicht nötig (Ms enthält den Updater)
- **Ältere Version / Downgrade:** `dmxcsa-update 1` → 2.0-preview1 installieren und festhalten (keine Auto-Updates) · `dmxcsa-update neu` → zurück zur neuesten
- **Versionsauswahl am TV:** nach der Erstinstallation und nach jedem Update erscheint eine Liste („behalten“ / alle verfügbaren Versionen) – Auswahl mit OK, die Box installiert und startet neu
- **dmxcsa Monitor** (Erweiterungen / blaue Taste): Live-Anzeige – % entschlüsselt, Pakete ohne Schlüssel, PES-Fehler, Schreibfehler, Überläufe, Verzögerung, 60-s-Verlauf, Fehlerprotokoll, Updater-Status
- jederzeit: Plugin **„dmxcsa Version“** im Pluginmenü (oder grüne Taste im Monitor) oder `dmxcsa-update wahl` per SSH
- die Oberfläche startet bei der ersten Installation einmal kurz neu (für das Auswahl-Plugin)
- ohne Plugin (z. B. GUI noch nicht neu gestartet): Ja/Nein-Fenster „Probleme? Ja = zurück zur vorherigen Version“
- DreamOS (deb, systemd): getestet auf Dreambox One
- Status: `dmxcsa-update --status` · sofort prüfen: `dmxcsa-update --now` · Protokoll: `/etc/dmxcsa-updater/update.log`

## dmxcsa per Hand (in Ms und Updater enthalten)
`dmxcsa` per SSH: Box wählen und installieren, `dmxcsa --remove` deinstalliert, zeigt die installierte Version, `.ipk` und `.deb`.

## Ordner
- `release/` – ipk, `oscam-arm`, `oscam-mips`, `SHA256SUMS`, `manifest.json`
- `ms/` – Quellen der Ms-ipk
- `dmxcsa-updater/` – dmxcsa-Updater: `install.sh`, Dateien, `SHA256SUMS`
- `src/` – ältere Testversion „Ms VTI“ (nur VTI)

## Lizenz
Dieses Projekt (dmxcsa-Updater, dmxcsa Monitor, Ms-Plugin): **© 2026 keggy6893 – alle Rechte vorbehalten**. Siehe [`LICENSE`](LICENSE) und [`NOTICE.md`](NOTICE.md). Eigenständige Entwicklung; Weitergabe, Veränderung, Dekompilierung oder Übernahme in andere Projekte nur mit Genehmigung.

Fremde Bestandteile: OSCam: GPLv3, https://git.streamboard.tv/common/oscam · dmxcsa-Modul: https://github.com/oe-alliance-kernels/dmxcsa-modules

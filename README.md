# Ms – OSCam + dmxcsa (automatisch)

Für **VTI, OpenATV, OpenPLi und Egami** (ARM und MIPS). Kern: OSCam-Installationsassistent (keggy6893).

**Download:** https://github.com/keggy6893/Ms-VTI/raw/main/release/enigma2-plugin-extensions-ms_1.0.0_all.ipk

```
wget -O /tmp/ms.ipk https://github.com/keggy6893/Ms-VTI/raw/main/release/enigma2-plugin-extensions-ms_1.0.0_all.ipk && opkg update && opkg install /tmp/ms.ipk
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

## Ordner
- `release/` – ipk, `oscam-arm`, `oscam-mips`, `SHA256SUMS`, `manifest.json`
- `ms/` – Quellen der Ms-ipk
- `src/` – ältere Testversion „Ms VTI“ (nur VTI)

## Lizenz
OSCam: GPLv3, https://git.streamboard.tv/common/oscam · dmxcsa: https://github.com/oe-alliance-kernels/dmxcsa-modules

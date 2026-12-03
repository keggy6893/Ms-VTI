# OSCam + dmxcsa für OpenPLi (ARM) – ein Befehl

Für **OpenPLi auf ARM-Boxen** (z. B. VU+ Duo 4K SE). Läuft auf der **bestehenden** Box, kein neues Image nötig.

**Installieren** (per SSH/Telnet):
```
wget -T 15 -O /tmp/pli.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@e55edb1/oscam-pli/install.sh && sh /tmp/pli.sh
```
**Alles zurück wie vorher:**
```
sh /home/root/oscam-pli.sh restore
```

## Was der Befehl macht
1. Prüft: OpenPLi auf ARM – sonst Abbruch, ohne etwas zu ändern
2. Lädt das OSCam-Paket und prüft die Prüfsumme – vorher wird nichts geändert
3. Sichert `/etc/tuxbox/config` und die Softcam-Einstellung nach `/home/root/oscam-backup-original.tar.gz`
4. Stoppt andere Cams, entfernt Feed-OSCam und StreamRelay-Whitelist (Sky soll über dmxcsa laufen)
5. Setzt `oscam.conf` (mit `extended_cw_api = 1`), `oscam.user`, `oscam.dvbapi` (098D bevorzugt)
6. **`oscam.server` (eigene Lines) bleibt unangetastet**
7. Installiert OSCam 12013 (Roland) – inkl. `libcrypto.so.1.0.0`, falls sie fehlt
8. Installiert dmxcsa + Updater/Monitor, falls sie fehlen
9. Zeigt eine Übersicht und startet die Oberfläche neu (`init 4` / `init 3`)

## Fremde Bestandteile / Lizenzen
- **OSCam** 2.26.12-12013, Build von friendsforroland (Weitergabe mit Erlaubnis) – GPLv3, Quellcode: https://git.streamboard.tv/common/oscam
- **libcrypto.so.1.0.0** (OpenSSL 1.0.2) – OpenSSL-/SSLeay-Lizenz. Dieses Produkt enthält Software, die vom OpenSSL Project für die Verwendung im OpenSSL Toolkit entwickelt wurde (https://www.openssl.org/). Enthält kryptografische Software von Eric Young (eay@cryptsoft.com).
- Installer, Paketierung, Konfiguration: © 2026 keggy6893 – alle Rechte vorbehalten (siehe `LICENSE` im Hauptordner)

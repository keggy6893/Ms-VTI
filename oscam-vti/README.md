# OSCam + dmxcsa für VTI 15/16 (ARM) – ein Befehl

Für **VTI 15 und VTI 16 auf ARM-Boxen** (z. B. VU+ Duo 4K SE). Läuft auf der **bestehenden** Box, kein neues Image nötig. Für alte BusyBox geschrieben.

**Installieren** (per SSH/Telnet):
```
wget -O /tmp/vti.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@eb98340/oscam-vti/install.sh && sh /tmp/vti.sh
```
**Alles zurück wie vorher:**
```
sh /home/root/oscam-vti.sh restore
```

## Was der Befehl macht
1. Prüft: VTI auf ARM – sonst Abbruch, ohne etwas zu ändern
2. Lädt das OSCam-Paket und prüft die Prüfsumme – vorher wird nichts geändert
3. Sichert `/etc/tuxbox/config` und die aktive Cam nach `/home/root/oscam-vti-backup-original.tar.gz`
4. Stoppt die alte Cam (sie bleibt installiert)
5. Setzt `oscam.conf` (mit `extended_cw_api = 1`), `oscam.user`, `oscam.dvbapi` (098D bevorzugt), `oscam.srvid2`
6. **`oscam.server` (eigene Lines) bleibt unangetastet**
7. Installiert OSCam 12013 (Roland) mit VTI-Camskript und macht sie zur aktiven Cam – libcrypto als Reserve
8. Installiert dmxcsa + Updater/Monitor frisch
9. Zeigt eine Übersicht und startet neu (`init 4` / `init 3` bzw. durch den dmxcsa-Installer)

## Fremde Bestandteile / Lizenzen
- **OSCam** 2.26.12-12013, Build von friendsforroland (Weitergabe mit Erlaubnis) – GPLv3, Quellcode: https://git.streamboard.tv/common/oscam
- **libcrypto.so.1.0.0** (OpenSSL 1.0.2, nur als Reserve) – OpenSSL-/SSLeay-Lizenz. Dieses Produkt enthält Software, die vom OpenSSL Project für die Verwendung im OpenSSL Toolkit entwickelt wurde (https://www.openssl.org/). Enthält kryptografische Software von Eric Young (eay@cryptsoft.com).
- Installer, Paketierung, Konfiguration: © 2026 keggy6893 – alle Rechte vorbehalten (siehe `LICENSE` im Hauptordner)

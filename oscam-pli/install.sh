#!/bin/sh
# OSCam (Roland 12013) + dmxcsa fuer OpenPLi (ARM) - Ein-Befehl-Installation
# Copyright (C) 2026 keggy6893. Alle Rechte vorbehalten.
#
#   Installieren (laufende Box, kein neues Image noetig):
#     wget -T 15 -O /tmp/pli.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@<stand>/oscam-pli/install.sh && sh /tmp/pli.sh
#   Alles zurueck wie vorher:
#     sh /home/root/oscam-pli.sh restore
#
# Was passiert:
#   1. Sicherung von /etc/tuxbox/config + Softcam-Einstellung nach /home/root/oscam-backup-DATUM.tar.gz
#   2. Pruefung: OpenPLi auf ARM (armv7) - sonst Abbruch ohne Aenderung
#   3. andere Cams stoppen, Feed-OSCam und StreamRelay-Whitelist entfernen (Sky soll ueber dmxcsa laufen)
#   4. OSCam 12013 (Roland) installieren - inkl. libcrypto.so.1.0.0, falls sie fehlt
#   5. oscam.conf / oscam.user / oscam.dvbapi setzen - die oscam.server (eigene Lines) bleibt UNANGETASTET
#   6. dmxcsa + Updater/Monitor installieren, falls sie fehlen
#   7. Uebersicht + Neustart der Oberflaeche (init 4 / init 3)

VER=1.0.0
PKG=enigma2-plugin-softcams-oscam-roland
IPK=enigma2-plugin-softcams-oscam-roland_12013-r1_all.ipk
IPK_SHA=cec407a394a024cae4c5c0d5b28345645816dd2c8612d6d86fe0b0f461c27afb
REPO_PFAD=keggy6893/Ms-VTI
URLS="https://raw.githubusercontent.com/$REPO_PFAD/main/oscam-pli
https://cdn.jsdelivr.net/gh/$REPO_PFAD@main/oscam-pli
https://cdn.statically.io/gh/$REPO_PFAD/main/oscam-pli"
DMX_INSTALL="https://cdn.jsdelivr.net/gh/$REPO_PFAD@6120701/dmxcsa-updater/install.sh"
CFG=/etc/tuxbox/config
BAKDIR=/home/root
PATH="$PATH:/sbin:/usr/sbin:/bin:/usr/bin"

ok()   { echo "  [OK]     $*"; }
warn() { echo "  [HINWEIS] $*"; }
err()  { echo "  [FEHLER] $*"; }

lade() { # lade <datei> <ziel>
  for u in $URLS; do
    rm -f "$2"
    if wget -q -T 20 "$u/$1" -O "$2" 2>/dev/null && [ -s "$2" ]; then return 0; fi
  done
  rm -f "$2"; return 1
}

# ---------------------------------------------------------------- restore
if [ "$1" = "restore" ]; then
  B=$BAKDIR/oscam-backup-original.tar.gz
  [ -s "$B" ] || B=$(ls -t $BAKDIR/oscam-backup-2*.tar.gz 2>/dev/null | tail -n 1)
  [ -n "$B" ] || { err "Keine Sicherung in $BAKDIR gefunden."; exit 1; }
  echo "== Zurueck auf Sicherung: $B =="
  [ -x /etc/init.d/softcam.oscam ] && /etc/init.d/softcam.oscam stop >/dev/null 2>&1
  opkg remove $PKG >/dev/null 2>&1 && ok "OSCam (Roland) entfernt"
  T=/tmp/oscam-restore; rm -rf $T; mkdir -p $T
  tar -xzf "$B" -C $T || { err "Sicherung nicht lesbar."; exit 1; }
  if [ -s $T/removed-packages.txt ]; then
    opkg update >/dev/null 2>&1
    for p in $(cat $T/removed-packages.txt); do opkg install "$p" >/dev/null 2>&1 && ok "wieder installiert: $p"; done
  fi
  if [ -d $T/config ]; then
    mkdir -p $CFG
    for f in oscam.conf oscam.user oscam.dvbapi oscam.srvid2; do [ -e $T/config/$f ] || rm -f $CFG/$f; done
    cp -a $T/config/. $CFG/ && ok "Config zurueckgespielt"
  fi
  if [ -s $T/softcam-link.txt ]; then
    L=$(cat $T/softcam-link.txt)
    [ -e "/etc/init.d/$L" ] && ln -sf "$L" /etc/init.d/softcam && ok "Softcam wieder: $L"
  fi
  [ -x /etc/init.d/softcam ] && /etc/init.d/softcam start >/dev/null 2>&1
  rm -rf $T
  echo "Oberflaeche startet neu ..."; init 4; sleep 3; init 3
  exit 0
fi

echo "=================================================="
echo " OSCam 12013 (Roland) + dmxcsa fuer OpenPLi  v$VER"
echo "=================================================="

# ---------------------------------------------------------------- 2. Pruefung
IMG=$(head -n 1 /etc/issue 2>/dev/null | sed 's/\\[a-zA-Z]//g')
ARCH=$(uname -m)
echo "Box: $(cat /proc/stb/info/vumodel /proc/stb/info/model 2>/dev/null | head -n 1)  Image: $IMG  CPU: $ARCH"
if ! echo "$IMG" | grep -qi openpli; then
  err "Dieses Paket ist nur fuer OpenPLi. Gefunden: $IMG - nichts wurde geaendert."; exit 1
fi
case "$ARCH" in armv7*) ;; *) err "Nur fuer ARM-Boxen (armv7). Gefunden: $ARCH - nichts wurde geaendert."; exit 1 ;; esac
ok "OpenPLi auf ARM erkannt"
cp "$0" /home/root/oscam-pli.sh 2>/dev/null && chmod 755 /home/root/oscam-pli.sh

# ---------------------------------------------------------------- Download + Pruefsumme (vor jeder Aenderung)
echo "-- Lade OSCam-Paket ..."
if ! lade "$IPK" /tmp/$IPK; then err "Download fehlgeschlagen - Internet/DNS der Box pruefen. Nichts wurde geaendert."; exit 1; fi
SUM=$(sha256sum /tmp/$IPK | cut -d' ' -f1)
if [ "$SUM" != "$IPK_SHA" ]; then err "Pruefsumme falsch (Download unvollstaendig?). Nichts wurde geaendert."; rm -f /tmp/$IPK; exit 1; fi
ok "Paket geladen und geprueft"

# ---------------------------------------------------------------- 1. Sicherung
echo "-- Sicherung ..."
STAMP=$(date +%Y%m%d-%H%M%S)
T=/tmp/oscam-backup; rm -rf $T; mkdir -p $T
[ -d $CFG ] && cp -a $CFG $T/config
readlink /etc/init.d/softcam > $T/softcam-link.txt 2>/dev/null
: > $T/removed-packages.txt
mkdir -p $BAKDIR
tar -czf $BAKDIR/oscam-backup-$STAMP.tar.gz -C $T . && ok "Sicherung: $BAKDIR/oscam-backup-$STAMP.tar.gz"

# ---------------------------------------------------------------- 3. andere Cams / Konflikte
echo "-- Andere Cams und StreamRelay-Whitelist ..."
for s in /etc/init.d/softcam.*; do
  [ -x "$s" ] && "$s" stop >/dev/null 2>&1
done
for p in $(opkg list-installed 2>/dev/null | cut -d' ' -f1 | grep -E '^enigma2-plugin-softcams-(oscam|oscam-emu|streamrelay-whitelist)$'); do
  if opkg remove --force-depends "$p" >/dev/null 2>&1; then
    echo "$p" >> $T/removed-packages.txt; ok "entfernt: $p"
  fi
done
# Liste der entfernten Pakete mit in die Sicherung (fuer restore)
tar -czf $BAKDIR/oscam-backup-$STAMP.tar.gz -C $T .
# Erste Sicherung = Originalzustand (wird nie ueberschrieben, restore nimmt diese)
if [ ! -s $BAKDIR/oscam-backup-original.tar.gz ]; then
  cp $BAKDIR/oscam-backup-$STAMP.tar.gz $BAKDIR/oscam-backup-original.tar.gz && ok "Originalzustand gesichert: $BAKDIR/oscam-backup-original.tar.gz"
fi
rm -rf $T

# ---------------------------------------------------------------- 5. Configs (vor der ipk, damit deren Vorlage nicht greift)
echo "-- Config ..."
mkdir -p $CFG
cat > $CFG/oscam.conf <<'EOF_CONF'
# oscam.conf generated automatically by Streamboard OSCam 2.26.12-12013
# Read more: https://git.streamboard.info/common/oscam/blob/master/Distribution/doc/txt/oscam.conf.txt

[global]
logfile                       = /tmp/oscam.log
nice                          = -1
maxlogsize                    = 512

[dvbapi]
enabled                       = 1
au                            = 1
pmt_mode                      = 0
request_mode                  = 1
delayer                       = 60
user                          = dvbapi
read_sdt                      = 2
extended_cw_api               = 1
boxtype                       = dreambox

[webif]
httpport                      = 8888
httpcss                       = /etc/tuxbox/config/oscam-site.css
httpallowed                   = 127.0.0.1,192.168.0.0-192.168.255.255,10.0.0.0-10.255.255.255

EOF_CONF
cat > $CFG/oscam.user <<'EOF_USER'
# oscam.user generated automatically by Streamboard OSCam 2.26.12-12013
# Read more: https://git.streamboard.info/common/oscam/blob/master/Distribution/doc/txt/oscam.user.txt

[account]
user                          = dvbapi
au                            = 1
group                         = 1,2,3,4,5

EOF_USER
cat > $CFG/oscam.dvbapi <<'EOF_DVBAPI'
P: 098D
P: 1830
I: 098C
I: 09F0
EOF_DVBAPI
rm -f $CFG/oscam.ccache
ok "oscam.conf / oscam.user / oscam.dvbapi gesetzt (alte Dateien in der Sicherung)"
if [ -s $CFG/oscam.server ]; then
  ok "oscam.server (deine Lines) bleibt unveraendert"
else
  printf '# Hier deine Reader/Lines eintragen (WebIF -> Readers oder per Editor)\n' > $CFG/oscam.server
  warn "Noch keine oscam.server - bitte deine Lines eintragen."
fi

# ---------------------------------------------------------------- 4. OSCam installieren
echo "-- OSCam installieren ..."
opkg update >/dev/null 2>&1
if opkg install --force-reinstall /tmp/$IPK; then ok "OSCam 12013 installiert"; else err "opkg install fehlgeschlagen"; fi
rm -f /tmp/$IPK

# ---------------------------------------------------------------- 6. dmxcsa
echo "-- dmxcsa ..."
DMX_NEU=0
if [ -x /usr/bin/dmxcsa-update ]; then
  ok "dmxcsa-Updater/Monitor schon installiert"
else
  if wget -q -T 20 -O /tmp/i.sh "$DMX_INSTALL" && [ -s /tmp/i.sh ]; then
    DMX_NEU=1
  else
    err "dmxcsa-Installer nicht ladbar - spaeter: wget -T 15 -O /tmp/i.sh $DMX_INSTALL && sh /tmp/i.sh"
  fi
fi

# ---------------------------------------------------------------- 7. Uebersicht
echo "=================================================="
/usr/bin/oscam -V >/dev/null 2>&1 && ok "OSCam startet: $(/usr/bin/oscam -V 2>/dev/null | sed -n 's/^Version: *//p')" || err "OSCam startet nicht: $(/usr/bin/oscam -V 2>&1 | head -n 1)"
[ -e /usr/lib/libcrypto.so.1.0.0 ] || [ -e /lib/libcrypto.so.1.0.0 ] && ok "libcrypto.so.1.0.0 vorhanden" || err "libcrypto.so.1.0.0 fehlt"
/etc/init.d/softcam.oscam status >/dev/null 2>&1 && ok "OSCam laeuft (WebIF: Port 8888)" || warn "OSCam laeuft noch nicht"
grep -q '^extended_cw_api *= *1' $CFG/oscam.conf && ok "extended_cw_api = 1"
lsmod 2>/dev/null | grep -q '^dmxcsa' && ok "dmxcsa-Modul geladen" || warn "dmxcsa-Modul noch nicht geladen"
echo "  Zurueck wie vorher: sh /home/root/oscam-pli.sh restore"
echo "=================================================="

if [ "$DMX_NEU" = 1 ]; then
  echo "-- dmxcsa wird jetzt installiert (die Box startet dabei ggf. neu) ..."
  sh /tmp/i.sh
  exit $?
fi
if ! lsmod 2>/dev/null | grep -q '^dmxcsa' && [ -x /usr/bin/dmxcsa-update ]; then
  echo "-- dmxcsa-Modul nachinstallieren, danach Neustart der Box in 10 s ..."
  /usr/bin/dmxcsa-update --install
  sleep 10; reboot; exit 0
fi
echo "Oberflaeche startet neu ..."
init 4; sleep 3; init 3
exit 0

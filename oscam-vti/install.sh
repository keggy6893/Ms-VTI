#!/bin/sh
# OSCam (Roland 12013) + dmxcsa fuer VTI 15/16 (ARM) - Ein-Befehl-Installation
# Copyright (C) 2026 keggy6893. Alle Rechte vorbehalten.
#
#   Installieren (laufende Box, kein neues Image noetig):
#     wget -O /tmp/vti.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@<stand>/oscam-vti/install.sh && sh /tmp/vti.sh
#   Alles zurueck wie vorher:
#     sh /home/root/oscam-vti.sh restore
#
# Fuer alte BusyBox geschrieben: kein "head -n", kein "tar -z", kein "wget -T";
# Downloads ueber wget, sonst curl, sonst Python; Pruefsumme ueber sha256sum, sonst openssl/Python.

VER=1.0.0
PKG=enigma2-plugin-softcams-oscam-roland-vti
IPK=enigma2-plugin-softcams-oscam-roland-vti_12013-r1_all.ipk
IPK_SHA=4d09a9adbf4c36c1475ae583e56a4bcbcd2754fbcaf517c75d4db17bfc3789f9
REPO_PFAD=keggy6893/Ms-VTI
URLS="https://raw.githubusercontent.com/$REPO_PFAD/main/oscam-vti
https://cdn.jsdelivr.net/gh/$REPO_PFAD@main/oscam-vti
https://cdn.statically.io/gh/$REPO_PFAD/main/oscam-vti"
DMX_URLS="https://cdn.jsdelivr.net/gh/$REPO_PFAD@ca3151f/dmxcsa-updater/install.sh
https://raw.githubusercontent.com/$REPO_PFAD/ca3151f/dmxcsa-updater/install.sh"
CFG=/etc/tuxbox/config
CAM=/usr/script/oscam-roland-12013_cam.sh
BAKDIR=/home/root
TMPIPK=/tmp/vti-roland.ipk
PATH="$PATH:/sbin:/usr/sbin:/bin:/usr/bin"

ok()   { echo "  [OK]      $*"; }
warn() { echo "  [HINWEIS] $*"; }
err()  { echo "  [FEHLER]  $*"; }
erste() { sed -n 1p; }

PY=""
for p in python3 python; do command -v $p >/dev/null 2>&1 && { PY=$p; break; }; done

hole() { # hole <url> <ziel>  - wget, sonst curl, sonst Python
  rm -f "$2"
  wget -q -O "$2" "$1" 2>/dev/null && [ -s "$2" ] && return 0
  rm -f "$2"
  if command -v curl >/dev/null 2>&1; then curl -s -L -k -o "$2" "$1" 2>/dev/null && [ -s "$2" ] && return 0; fi
  rm -f "$2"
  if [ -n "$PY" ]; then
    $PY -c "
import sys
try:
    from urllib.request import urlopen
except ImportError:
    from urllib2 import urlopen
open(sys.argv[2],'wb').write(urlopen(sys.argv[1], timeout=30).read())" "$1" "$2" 2>/dev/null && [ -s "$2" ] && return 0
  fi
  rm -f "$2"; return 1
}

lade() { # lade <datei> <ziel>
  for u in $URLS; do hole "$u/$1" "$2" && return 0; done
  return 1
}

sha() { # sha256 einer Datei
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | sed 's/ .*//'
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | sed 's/.*= *//'
  elif [ -n "$PY" ]; then $PY -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"
  fi
}

packe() { # packe <quellordner> <ziel.tar.gz>
  ( cd "$1" && tar -cf - . ) | gzip -c > "$2"
}

# ---------------------------------------------------------------- restore
if [ "$1" = "restore" ]; then
  B=$BAKDIR/oscam-vti-backup-original.tar.gz
  [ -s "$B" ] || { err "Keine Sicherung $B gefunden."; exit 1; }
  echo "== Zurueck auf Sicherung: $B =="
  [ -x "$CAM" ] && "$CAM" stop >/dev/null 2>&1
  opkg remove $PKG >/dev/null 2>&1 && ok "OSCam (Roland) entfernt"
  T=/tmp/ovti-restore; rm -rf $T; mkdir -p $T
  gzip -dc "$B" | ( cd $T && tar -xf - ) || { err "Sicherung nicht lesbar."; exit 1; }
  if [ -d $T/config ]; then
    for f in oscam.conf oscam.user oscam.dvbapi oscam.srvid2; do [ -e $T/config/$f ] || rm -f $CFG/$f; done
    mkdir -p $CFG; cp -a $T/config/. $CFG/ && ok "Config zurueckgespielt"
  fi
  if [ -s $T/current_cam.txt ]; then
    L=$(cat $T/current_cam.txt)
    [ -e "$L" ] && ln -sf "$L" /etc/init.d/current_cam.sh && ok "Cam wieder: $L"
    [ -x /etc/init.d/current_cam.sh ] && /etc/init.d/current_cam.sh start >/dev/null 2>&1
  fi
  rm -rf $T
  echo "Oberflaeche startet neu ..."; init 4; sleep 3; init 3
  exit 0
fi

echo "=================================================="
echo " OSCam 12013 (Roland) + dmxcsa fuer VTI  v$VER"
echo "=================================================="

# ---------------------------------------------------------------- Pruefung
VTI=0
grep -qi 'vti' /etc/image-version 2>/dev/null && VTI=1
[ -e /etc/vtiversion.info ] && VTI=1
IVER=$(sed -n 's/^version=//p' /etc/image-version 2>/dev/null | erste)
ARCH=$(uname -m)
BOX=$(cat /proc/stb/info/vumodel 2>/dev/null | erste)
echo "Box: $BOX  Image: VTI $IVER  CPU: $ARCH"
[ "$VTI" = 1 ] || { err "Dieses Paket ist nur fuer VTI. Nichts wurde geaendert."; exit 1; }
case "$ARCH" in armv7*) ;; *) err "Nur fuer ARM-Boxen (armv7). Gefunden: $ARCH - nichts wurde geaendert."; exit 1 ;; esac
ok "VTI auf ARM erkannt"
cp "$0" $BAKDIR/oscam-vti.sh 2>/dev/null && chmod 755 $BAKDIR/oscam-vti.sh

# ---------------------------------------------------------------- Download + Pruefsumme (vor jeder Aenderung)
echo "-- Lade OSCam-Paket ..."
lade "$IPK" $TMPIPK || { err "Download fehlgeschlagen - Internet/DNS der Box pruefen. Nichts wurde geaendert."; exit 1; }
SUM=$(sha $TMPIPK)
if [ -n "$SUM" ] && [ "$SUM" != "$IPK_SHA" ]; then err "Pruefsumme falsch (Download unvollstaendig?). Nichts wurde geaendert."; rm -f $TMPIPK; exit 1; fi
[ -n "$SUM" ] && ok "Paket geladen und geprueft" || warn "Paket geladen (keine Pruefsummen-Funktion auf der Box)"

# ---------------------------------------------------------------- Sicherung
echo "-- Sicherung ..."
STAMP=$(date +%Y%m%d-%H%M%S)
T=/tmp/ovti-backup; rm -rf $T; mkdir -p $T
[ -d $CFG ] && cp -a $CFG $T/config
readlink /etc/init.d/current_cam.sh > $T/current_cam.txt 2>/dev/null
mkdir -p $BAKDIR
packe $T $BAKDIR/oscam-vti-backup-$STAMP.tar.gz && ok "Sicherung: $BAKDIR/oscam-vti-backup-$STAMP.tar.gz"
if [ ! -s $BAKDIR/oscam-vti-backup-original.tar.gz ]; then
  cp $BAKDIR/oscam-vti-backup-$STAMP.tar.gz $BAKDIR/oscam-vti-backup-original.tar.gz && ok "Originalzustand gesichert: $BAKDIR/oscam-vti-backup-original.tar.gz"
fi
rm -rf $T

# ---------------------------------------------------------------- alte Cam stoppen
echo "-- Alte Cam stoppen ..."
[ -x /etc/init.d/current_cam.sh ] && /etc/init.d/current_cam.sh stop >/dev/null 2>&1
sleep 1
ok "alte Cam gestoppt (bleibt installiert)"

# ---------------------------------------------------------------- Config
echo "-- Config ..."
mkdir -p $CFG
cat > $CFG/oscam.conf <<'EOF_CONF'
# oscam.conf generated automatically by Streamboard OSCam 2.26.11-11991
# Read more: https://git.streamboard.tv/common/oscam/blob/master/Distribution/doc/txt/oscam.conf.txt

[global]
logfile                       = /tmp/oscam.log
maxlogsize                    = 200

[dvbapi]
enabled                       = 1
au                            = 1
pmt_mode                      = 0
request_mode                  = 1
user                          = dvbapiau
read_sdt                      = 2
write_sdt_prov                = 1
extended_cw_api               = 1
boxtype                       = dreambox

[webif]
httpport                      = 8888
httpcss                       = /etc/tuxbox/config/oscam-site.css
httpallowed                   = 127.0.0.1,192.168.0.0-192.168.255.255,10.0.0.0-10.255.255.255,172.16.0.0-172.31.255.255

EOF_CONF
cat > $CFG/oscam.user <<'EOF_USER'
# oscam.user generated automatically by Streamboard OSCam 2.26.11-11991
# Read more: https://git.streamboard.tv/common/oscam/blob/master/Distribution/doc/txt/oscam.user.txt

[account]
user                          = dvbapiau
au                            = 1
group                         = 1,2,3

EOF_USER
cat > $CFG/oscam.dvbapi <<'EOF_DVBAPI'
P: 098D
P: 1830
I: 098C
I: 09F0
EOF_DVBAPI
cat > $CFG/oscam.srvid2 <<'EOF_SRVID2'
# oscam.srvid2 generated automatically by Streamboard OSCam 2.26.11-11991
# Read more: https://git.streamboard.tv/common/oscam/blob/master/Distribution/doc/txt/oscam.srvid2.txt


0083:098C,098D,09F0|Sky Cinema Premiere|TV||SKY
0093:098C,098D,09F0|Sky One|TV||SKY
07EB:098C,098D,09F0|AXN Black|TV||
EF10:1830,1843,1860,098C,186A,186D,098D,1842,4B64,4AF4@000001,09F0|RTL HD|TV||CBC
EF74:098C,098D,186D,1842,4B64,4AF4@000001,09F0,1830,1843,1860,186A|SAT.1 HD|TV||ProSiebenSat.1
006E:098C,098D,09F0|Sky Atlantic|TV||SKY
0082:098C,098D,09F0|NatGeo|TV||SKY
0802:FFFE@FFFFFE|HGTV HD|TV||
30D6:186D,1842,4B64,4AF4@000001,1830,1843,1860,186A|Eurosport 1 HD|TV||SES ASTRA
006C:098C,098D,09F0|Sky Sport News|TV||SKY
10CD:1867,098C,098D,1830,1842,1843,1860,186A,186D,4AF4@000001,09F0|Sportdigital1+|TV||SES
132F:0648,0650,0D95,0D98@000004,06E2,0500@051900,098D,09F0,098C|ORF1 HD|TV||ORF
101C:0648,0650,0500@051900|CANAL+ Action|TV||M7 Group
33FD:0D98@000004,0650,0D95,0648,06E2,098C,09F0,098D,0500@051900|ORF SPORT+ HD|TV||ORF
0084:09F0,098D,098C|DAZN 1|TV||SKY
008B:098C,098D,09F0|Sky Cinema Feelgood|TV||SKY
0070:098C,098D,09F0|Sky Documentaries|TV||SKY
1581:098C,0500@051900,098D,186D,1842,4B64,4AF4@000001,06E2,09F0,1830,1843,1860,186A|SPORT1 HD|TV||BetaDigital
EOF_SRVID2
rm -f $CFG/oscam.ccache
ok "oscam.conf / oscam.user / oscam.dvbapi / oscam.srvid2 gesetzt (alte Dateien in der Sicherung)"
if [ -s $CFG/oscam.server ]; then
  ok "oscam.server (deine Lines) bleibt unveraendert"
else
  printf '# Hier deine Reader/Lines eintragen (WebIF -> Readers oder per Editor)\n' > $CFG/oscam.server
  warn "Noch keine oscam.server - bitte deine Lines eintragen."
fi

# ---------------------------------------------------------------- OSCam installieren + aktive Cam
echo "-- OSCam installieren ..."
if opkg install --force-reinstall $TMPIPK; then ok "OSCam 12013 installiert"; else err "opkg install fehlgeschlagen"; fi
rm -f $TMPIPK
if [ -x $CAM ]; then
  ln -sf $CAM /etc/init.d/current_cam.sh
  $CAM start >/dev/null 2>&1
  ok "OSCam 12013 ist aktive Cam"
fi

# ---------------------------------------------------------------- dmxcsa frisch laden
echo "-- dmxcsa-Installer laden ..."
DMX_OK=0
for u in $DMX_URLS; do hole "$u" /tmp/i.sh && sed -n 1p /tmp/i.sh | grep -q '^#!' && { DMX_OK=1; break; }; done
[ "$DMX_OK" = 1 ] || err "dmxcsa-Installer nicht ladbar - spaeter erneut ausfuehren."

# ---------------------------------------------------------------- Uebersicht
sleep 2
echo "=================================================="
if /usr/bin/oscam-roland-12013 -V >/dev/null 2>&1; then
  ok "OSCam startet: $(/usr/bin/oscam-roland-12013 -V 2>/dev/null | sed -n 's/^Version: *//p')"
else
  err "OSCam startet nicht: $(/usr/bin/oscam-roland-12013 -V 2>&1 | erste)"
fi
if [ -e /usr/lib/libcrypto.so.1.0.0 ] || [ -e /lib/libcrypto.so.1.0.0 ]; then ok "libcrypto.so.1.0.0 vorhanden"; else err "libcrypto.so.1.0.0 fehlt"; fi
pidof oscam-roland-12013 >/dev/null 2>&1 && ok "OSCam laeuft (WebIF: Port 8888)" || warn "OSCam laeuft noch nicht"
grep -q '^extended_cw_api *= *1' $CFG/oscam.conf && ok "extended_cw_api = 1"
echo "  Zurueck wie vorher: sh /home/root/oscam-vti.sh restore"
echo "=================================================="

if [ "$DMX_OK" = 1 ]; then
  echo "-- dmxcsa wird jetzt frisch installiert (die Box startet dabei ggf. neu) ..."
  sh /tmp/i.sh
  exit $?
fi
echo "Oberflaeche startet neu ..."
init 4; sleep 3; init 3
exit 0

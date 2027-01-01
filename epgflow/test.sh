#!/bin/sh
# EPGFlow installieren oder aktualisieren: OpenATV, OpenPLi und andere Images mit Python 3, VTi 15/16 mit Python 2.7
VER=1.5.28-rc23
SUM_PY3=80a02256fe538e6f07447715a0bedb34
SUM_VTI=a74dfe69ff1a806fdd177fc21dc683bb
REPO=keggy6893/Ms-VTI
R=${EPGFLOW_ROOT:-}
T=$R/tmp/epgflow_install.ipk
N=$R/etc/enigma2/epgflow_aenderungen.txt
P=$R/usr/lib/enigma2/python/Plugins/Extensions/EPGFlow

merke() { echo "$(date '+%d.%m.%Y %H:%M')  $1" >> "$N" 2>/dev/null; }
ende() { echo "EPGFlow: $1"; merke "Installation $VER: $1"; rm -f "$T"; exit 1; }

hole() {
	rm -f "$T"
	command -v curl >/dev/null 2>&1 && curl -sfL --connect-timeout 15 -m 180 -o "$T" "$1" 2>/dev/null && [ -s "$T" ] && return 0
	wget -q -O "$T" "$1" 2>/dev/null && [ -s "$T" ]
}

# laeuft gerade eine Aufnahme? 
aufnahme() {
	U="http://127.0.0.1/api/statusinfo"
	if command -v curl >/dev/null 2>&1; then A=$(curl -s -m 5 "$U" 2>/dev/null); else A=$(wget -q -T 5 -O - "$U" 2>/dev/null); fi
	echo "$A" | grep -q '"isRecording": *"*true' && return 0
	[ -n "$A" ] && return 1
	# Webinterface antwortet nicht: hat die Oberflaeche gerade eine Aufnahmedatei offen?
	for i in $(pidof enigma2 2>/dev/null); do ls -l /proc/$i/fd 2>/dev/null | grep -q '\.ts$' && return 0; done
	return 1
}

# alles in einer Funktion: bricht der Download mittendrin ab, wird nichts ausgefuehrt
start() {
PY=
# entscheidend ist das Python, mit dem die Oberflaeche laeuft: VTi 16 hat nebenbei auch ein Python 3
L=$(grep -ao 'libpython[23]' $R/usr/bin/enigma2 2>/dev/null | sort -u)
case "$L" in
	libpython3) E=3 ;;
	libpython2) E=2 ;;
	*) if [ -d $R/usr/lib/python2.7 ]; then E=2; elif ls -d $R/usr/lib*/python3.* >/dev/null 2>&1; then E=3; else E=; fi ;;
esac
if [ "$E" = 3 ]; then
	F=enigma2-plugin-extensions-epgflow_${VER}_all.ipk; SUM=$SUM_PY3; PY=python3
elif [ "$E" = 2 ] && [ -d $R/usr/lib/python2.7 ]; then
	F=enigma2-plugin-extensions-epgflow-vti_${VER}_all.ipk; SUM=$SUM_VTI; PY=python
else
	ende "Dieses Image wird nicht unterstuetzt."
fi
command -v opkg >/dev/null 2>&1 || ende "Dieses Image hat kein opkg und wird noch nicht unterstuetzt."
ALT=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' "$P/core.py" 2>/dev/null)

echo "EPGFlow $VER wird geladen ..."
OK=
for U in "https://raw.githubusercontent.com/$REPO/main/epgflow/$F" "https://cdn.jsdelivr.net/gh/$REPO@cb9427d353b0df3d8d4043dfef69eef9902ab348/epgflow/$F"; do
	hole "$U" || continue
	if [ "$(md5sum < "$T" | cut -c1-32)" = "$SUM" ]; then OK=1; break; fi
done
[ -n "$OK" ] || ende "Laden nicht moeglich. Bitte Internet pruefen und noch einmal versuchen. Es wurde nichts geaendert."

# Einstellungen sichern, falls es doch nicht passt
K=$R/tmp/epgflow_sicherung; rm -rf "$K"; mkdir -p "$K"; chmod 700 "$K"
for f in $R/etc/enigma2/epgflow*.json $R/etc/enigma2/epgflow_iptv.txt $R/etc/enigma2/epgflow_map*.xml; do [ -f "$f" ] && cp -p "$f" "$K/"; done
opkg install --force-reinstall --force-downgrade "$T" </dev/null || { rm -rf "$K"; ende "Installation fehlgeschlagen."; }
rm -f "$T"

# kann das Python dieser Box alle Dateien lesen? Sonst gleich wieder entfernen, bevor die Oberflaeche neu startet
if command -v $PY >/dev/null 2>&1 && ! $PY -c 'import sys,io
for f in sys.argv[1:]: compile(io.open(f,"rb").read(),f,"exec")' "$P"/*.py </dev/null >/dev/null 2>&1; then
	opkg remove enigma2-plugin-extensions-epgflow </dev/null >/dev/null 2>&1
	cp -p "$K"/* $R/etc/enigma2/ 2>/dev/null
	rm -rf "$K"
	ende "Passt nicht zu dieser Box und wurde wieder entfernt."
fi
rm -rf "$K"
merke "Installiert: EPGFlow $VER (vorher ${ALT:-nicht vorhanden})"

if aufnahme; then
	echo "EPGFlow $VER ist installiert. Es laeuft eine Aufnahme, darum starte ich die Oberflaeche jetzt NICHT neu."
	echo "Bitte starte die Box nach der Aufnahme einmal neu."
	exit 0
fi
echo "EPGFlow $VER ist installiert. Die Oberflaeche startet neu, das dauert etwa eine Minute ..."
sleep 2
# laeuft weiter, auch wenn das Terminal abbricht, und schaut nach, ob das Bild wirklich wiederkommt
S=; command -v setsid >/dev/null 2>&1 && S=setsid
$S sh -c 'trap "" HUP INT TERM; init 4; sleep 4; init 3
for i in 1 2 3; do sleep ${EPGFLOW_WAIT:-25}; pidof enigma2 >/dev/null 2>&1 && exit 0; init 4; sleep 4; init 3; done' >/dev/null 2>&1 </dev/null &
exit 0
}

start

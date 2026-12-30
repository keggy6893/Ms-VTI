#!/bin/sh
# EPGFlow installieren oder aktualisieren: OpenATV und andere Images mit Python 3, VTi 15/16 mit Python 2.7
VER=1.5.18
SUM_PY3=70f703151aa7e7e63e6e1b5ac01f9504
SUM_VTI=19084b74dcad0c68c6a75f5415c16fbf
REPO=keggy6893/Ms-VTI
R=${EPGFLOW_ROOT:-}
T=$R/tmp/epgflow_install.ipk

ende() { echo "EPGFlow: $1"; rm -f "$T"; exit 1; }

# alles in einer Funktion: bricht der Download mittendrin ab, wird nichts ausgefuehrt
start() {
if ls -d $R/usr/lib*/python3.* >/dev/null 2>&1; then
	F=enigma2-plugin-extensions-epgflow_${VER}_all.ipk; SUM=$SUM_PY3
elif [ -d $R/usr/lib/python2.7 ]; then
	F=enigma2-plugin-extensions-epgflow-vti_${VER}_all.ipk; SUM=$SUM_VTI
else
	ende "Dieses Image wird nicht unterstuetzt."
fi
command -v opkg >/dev/null 2>&1 || ende "Dieses Image hat kein opkg und wird noch nicht unterstuetzt."

hole() {
	rm -f "$T"
	command -v curl >/dev/null 2>&1 && curl -sfL --connect-timeout 15 -m 180 -o "$T" "$1" 2>/dev/null && [ -s "$T" ] && return 0
	wget -q -O "$T" "$1" 2>/dev/null && [ -s "$T" ]
}

echo "EPGFlow $VER wird geladen ..."
OK=
for U in "https://raw.githubusercontent.com/$REPO/main/epgflow/$F" "https://cdn.jsdelivr.net/gh/$REPO@main/epgflow/$F"; do
	hole "$U" || continue
	if [ "$(md5sum < "$T" | cut -c1-32)" = "$SUM" ]; then OK=1; break; fi
done
[ -n "$OK" ] || ende "Laden nicht moeglich. Bitte Internet pruefen und noch einmal versuchen. Es wurde nichts geaendert."

opkg install --force-reinstall "$T" </dev/null || ende "Installation fehlgeschlagen."
rm -f "$T"
echo "EPGFlow $VER ist installiert. Die Oberflaeche startet neu ..."
sleep 2
S=; command -v setsid >/dev/null 2>&1 && S=setsid
$S sh -c 'init 4; sleep 3; init 3' >/dev/null 2>&1 </dev/null &
exit 0
}

start

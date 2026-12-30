#!/bin/sh
# EPGFlow: zeigt nur, wo die Senderlogos liegen. Aendert nichts und zeigt keine Zugangsdaten.
echo "=== EPGFlow Logo-Pruefung ==="
echo "Version: $(sed -n 's/^VERSION = "\(.*\)"/\1/p' /usr/lib/enigma2/python/Plugins/Extensions/EPGFlow/core.py 2>/dev/null)"
echo "Box: $(cat /proc/stb/info/model 2>/dev/null) $(hostname)"
for d in /picon /picons /usr/share/enigma2/*icon* /media/*/*icon* /media/net/*/*icon* /media/autofs/*/*icon* /mnt/*/*icon* /data/*icon*; do
	[ -d "$d" ] || continue
	n=$(ls "$d" 2>/dev/null | grep -c -i '\.png$')
	s=$(ls "$d" 2>/dev/null | grep -c -i '\.svg$')
	l=""; [ -L "$d" ] && l=" (Verweis auf $(readlink "$d"))"
	echo "Ordner $d$l: $n PNG, $s SVG"
done
J=/etc/enigma2/epgflow_logos.json
if [ -f $J ]; then
	echo "Von EPGFlow: $(grep -o '\.png"' $J | wc -l) Logos in $(sed -n 's/.*"dir": *"\([^"]*\)".*/\1/p' $J)"
else
	echo "Von EPGFlow: keine Logos gespeichert"
fi
grep -i "^config.picon\|picon_path\|showpicon\|primary_skin" /etc/enigma2/settings 2>/dev/null
grep -h "Senderlogos" /tmp/epgflow.log /etc/enigma2/epgflow_protokoll.txt 2>/dev/null | sort -u | tail -8
echo "=== Ende ==="

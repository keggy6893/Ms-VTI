#!/bin/sh
# EPGFlow: zeigt, was EPGFlow auf dieser Box gemacht hat und ob es an einem Absturz beteiligt war.
# Aendert nichts und zeigt keine Zugangsdaten.
R=${EPGFLOW_ROOT:-}
P=$R/usr/lib/enigma2/python/Plugins/Extensions/EPGFlow
E=$R/etc/enigma2
echo "=== EPGFlow Pruefung $(date '+%d.%m.%Y %H:%M') ==="
if [ -f "$P/core.py" ]; then
	echo "EPGFlow: $(sed -n 's/^VERSION = "\(.*\)"/\1/p' "$P/core.py")"
else
	echo "EPGFlow: nicht installiert"
fi
echo "Box: $(hostname), laeuft seit $(cut -d. -f1 /proc/uptime | awk '{printf "%d Std %d Min", $1/3600, $1%3600/60}')"
if pidof enigma2 >/dev/null 2>&1; then echo "Oberflaeche: laeuft"; else echo "Oberflaeche: STEHT. Abhilfe: init 3"; fi
echo "Speicher frei: $(df -h / | awk 'END{print $(NF-2)}') intern, $(awk '/MemAvailable|MemFree/{m=$2}END{print int(m/1024)}' /proc/meminfo) MB RAM"

echo "--- Abstuerze der Box (letzte 5) ---"
L=$(ls -t $R/home/root/logs/*crash*.log $R/home/root/*crash*.log $R/media/hdd/*crash*.log $R/media/usb/*crash*.log $R/tmp/*crash*.log 2>/dev/null | head -n 5)
[ -n "$L" ] || echo "keine Absturzprotokolle gefunden"
for f in $L; do
	d=$(ls -l "$f" | awk '{print $6, $7, $8}')
	if grep -q 'File ".*Extensions/EPGFlow/' "$f" 2>/dev/null; then echo "$d: EPGFlow BETEILIGT ($(basename "$f"))"; elif grep -q "EPGFlow" "$f" 2>/dev/null; then echo "$d: EPGFlow nur im Protokoll erwaehnt, Ursache unklar ($(basename "$f"))"; else echo "$d: EPGFlow nicht im Fehlerbericht"; fi
done
[ -f "$E/epgflow_laeuft" ] && echo "Hinweis: EPGFlow arbeitet gerade oder wurde dabei unterbrochen"

echo "--- EPG-Speicherort ---"
grep -E '^config\.(misc\.epgcache|epg\.saveepg)' "$E/settings" 2>/dev/null || echo "Standard des Images"
ls -lh $R/epg.dat* $E/epg.dat* $R/media/*/epg.dat* $R/usr/share/epgflow/epg.dat 2>/dev/null | awk '{print $5, $6, $7, $8, $9}'
awk '($2=="/" || $2 ~ /^\/media\/[^\/]*$/) && $3 !~ /nfs|cifs|smb|autofs/ {print $2}' /proc/mounts | sort -u | while read -r m; do df -h "$m" 2>/dev/null | awk 'END{if(NF>2) print $NF": "$(NF-2)" frei"}'; done
sed -n 's/.*"save_error": "\(..*\)".*/EPGFlow meldet: \1/p' "$E/epgflow.json" 2>/dev/null

echo "--- Senderlogos ---"
for d in $R/picon $R/usr/share/enigma2/picon $R/usr/share/enigma2/*[pP]icon* $R/media/*/*[pP]icon* $R/data/*[pP]icon*; do
	if [ -L "$d" ] && [ ! -d "$d" ]; then echo "$d zeigt auf ein fehlendes Laufwerk: $(readlink "$d")"; continue; fi
	[ -d "$d" ] || continue
	l=""; [ -L "$d" ] && l=" (liegt auf $(readlink "$d"))"
	echo "$d$l: $(ls "$d" 2>/dev/null | grep -c -i '\.png$\|\.svg$') Logos"
done | sort -u
J=$E/epgflow_logos.json
if [ -f "$J" ]; then echo "davon von EPGFlow: $(grep -o '\.png"' "$J" | wc -l)"; else echo "davon von EPGFlow: keine"; fi

echo "--- Was EPGFlow geaendert hat (letzte 12) ---"
if [ -s "$E/epgflow_aenderungen.txt" ]; then tail -n 12 "$E/epgflow_aenderungen.txt"; else echo "nichts aufgezeichnet (erst ab Version 1.5.19)"; fi
echo "=== Ende ==="

#!/bin/sh
# Zuerst der openATV Feed. Ende 0 = installiert, sonst nimmt postinst GitHub.
# (dmxcsa-installer 1.0.11, unveraendert)
k=$(uname -r)
mod="kernel-module-dmxcsa-$k"
aus() { echo "Feed nicht benutzt: $*"; exit 1; }

opkg update || echo "Hinweis: opkg update meldet Fehler."

# Nur wenn BEIDE Pakete in einer openATV Quelle stehen
for p in dmxcsa "$mod"; do
  grep -qx "Package: $p" /var/lib/opkg/lists/openatv-* 2>/dev/null || aus "$p fehlt im openATV Feed"
done

# Erst herunterladen: am alten Stand wird nichts geaendert, wenn das nicht klappt
tmp=$(mktemp -d /tmp/dmxcsa-feed.XXXXXX) || aus "kein Platz in /tmp"
( cd "$tmp" && opkg download dmxcsa && opkg download "$mod" )
rc=$?
anzahl=$(ls "$tmp"/*.ipk 2>/dev/null | grep -c .)
rm -rf "$tmp"
[ "$rc" = 0 ] && [ "$anzahl" -ge 2 ] || aus "Pakete nicht ladbar"

# Paket von GitHub (aeltere Installation) zuerst sauber entfernen
if [ -n "$(opkg list-installed kernel-module-dmxcsa)" ]; then
   opkg remove kernel-module-dmxcsa || aus "altes Paket nicht entfernbar"
fi

opkg install --force-reinstall dmxcsa "$mod" || aus "Installation fehlgeschlagen"

[ -f "/lib/modules/$k/extra/dmxcsa.ko" ] || aus "Moduldatei fehlt"
[ -x /etc/init.d/dmxcsa ] || aus "Startskript fehlt"
ls /etc/rcS.d/S*dmxcsa >/dev/null 2>&1 || update-rc.d dmxcsa start 66 S . >/dev/null 2>&1
echo "Quelle: openATV Feed"
exit 0

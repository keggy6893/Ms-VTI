#!/bin/sh
# ---------------------------------------------------------------
# Senderlisten-Update fuer Enigma2
# Holt die aktuelle Senderliste von GitHub (keggy6893/Ms-VTI),
# sichert die alte Liste, spielt die neue ein und startet die
# Oberflaeche sauber neu.
#
# Aufruf (eine Zeile):
#   wget -O /tmp/sl.sh https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/senderliste/update.sh && sh /tmp/sl.sh
# ---------------------------------------------------------------

RAW="https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/senderliste/senderliste.tar.gz"
CDN="https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@main/senderliste/senderliste.tar.gz"
E2=/etc/enigma2
TMP=/tmp/senderliste.tar.gz
STAMP=$(date +%Y%m%d-%H%M%S)
BK="$E2/senderliste-backup-$STAMP"

echo ""
echo "=== Senderlisten-Update ==="
echo ""

# --- 1) Download (raw zuerst = immer frisch, jsDelivr als Reserve) ---
echo "Lade Senderliste ..."
rm -f "$TMP" 2>/dev/null
if ! wget -q -T 25 -O "$TMP" "$RAW" 2>/dev/null || [ ! -s "$TMP" ]; then
    echo "  (Hauptquelle nicht erreichbar, versuche CDN ...)"
    rm -f "$TMP" 2>/dev/null
    wget -q -T 25 -O "$TMP" "$CDN" 2>/dev/null
fi
if [ ! -s "$TMP" ]; then
    echo ""
    echo "FEHLER: Download fehlgeschlagen."
    echo "Pruefe Internet/HTTPS auf der Box und versuche es erneut."
    exit 1
fi

# --- 2) Tarball pruefen ---
if ! tar tzf "$TMP" >/dev/null 2>&1; then
    echo ""
    echo "FEHLER: Heruntergeladene Datei ist kein gueltiges Archiv."
    rm -f "$TMP" 2>/dev/null
    exit 1
fi
echo "Download ok."

# --- 3) Alte Liste sichern ---
echo "Sichere aktuelle Liste nach:"
echo "  $BK"
mkdir -p "$BK"
cp -f "$E2"/lamedb* "$E2"/bouquets.* "$E2"/userbouquet.* "$BK"/ 2>/dev/null

# --- 4) Alte Userbouquets entfernen (sonst bleiben Reste stehen) ---
rm -f "$E2"/userbouquet.* 2>/dev/null

# --- 5) Neue Liste einspielen ---
echo "Spiele neue Senderliste ein ..."
if ! tar xzf "$TMP" -C "$E2"/ 2>/dev/null; then
    echo ""
    echo "FEHLER beim Entpacken. Stelle alte Liste wieder her ..."
    cp -f "$BK"/* "$E2"/ 2>/dev/null
    echo "Alte Liste wiederhergestellt. Kein Neustart."
    exit 1
fi
sync

echo ""
echo "Senderliste eingespielt."
echo "Backup liegt unter: $BK"
echo ""
echo "Oberflaeche startet in 2 Sekunden neu ..."

# --- 6) Robuster, abgekoppelter GUI-Neustart (init 4 -> init 3) ---
# Laeuft unabhaengig von diesem Skript weiter, auch wenn enigma2
# beim Stoppen diesen Prozess mitbeendet.
RESTART='sleep 2; init 4; sleep 5; init 3'
if command -v systemd-run >/dev/null 2>&1; then
    systemd-run --quiet --on-active=1 /bin/sh -c "$RESTART" 2>/dev/null && exit 0
fi
if command -v at >/dev/null 2>&1; then
    echo "$RESTART" | at now 2>/dev/null && exit 0
fi
if command -v setsid >/dev/null 2>&1; then
    setsid sh -c "$RESTART" </dev/null >/dev/null 2>&1 &
    exit 0
fi
# Letzter Ausweg
( sh -c "$RESTART" </dev/null >/dev/null 2>&1 & )
exit 0

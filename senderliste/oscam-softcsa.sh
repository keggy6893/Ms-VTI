#!/bin/sh
# ---------------------------------------------------------------
# softcsa / CSA-ALT fuer OSCam aktivieren
# Setzt in der aktiven oscam.conf im Abschnitt [dvbapi] die Zeile
#   extended_cw_api = 1
# damit OSCam das Control Word an dmxcsa (CSA-ALT) uebergibt.
# Sichert die Config vorher und startet OSCam neu.
# Aendert NUR diese eine Zeile - user, boxtype usw. bleiben wie sie sind.
#
# Aufruf (eine Zeile):
#   wget -O /tmp/oc.sh https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/senderliste/oscam-softcsa.sh && sh /tmp/oc.sh
# ---------------------------------------------------------------

STAMP=$(date +%Y%m%d-%H%M%S)

echo ""
echo "=== softcsa / CSA-ALT aktivieren ==="
echo ""

# --- 1) Aktive oscam.conf finden (die mit [dvbapi] enabled=1) ---
CONF=""
FALLBACK=""
for f in $(find /etc /usr /var -name oscam.conf 2>/dev/null); do
    grep -q '^\[dvbapi\]' "$f" 2>/dev/null || continue
    [ -z "$FALLBACK" ] && FALLBACK="$f"
    if sed -n '/\[dvbapi\]/,/^\[/p' "$f" | grep -qE '^[[:space:]]*enabled[[:space:]]*=[[:space:]]*1'; then
        CONF="$f"; break
    fi
done
[ -z "$CONF" ] && CONF="$FALLBACK"

if [ -z "$CONF" ]; then
    echo "FEHLER: Keine oscam.conf mit [dvbapi] gefunden."
    echo "Laeuft OSCam ueberhaupt und ist dvbapi aktiv?"
    exit 1
fi
echo "Gefundene Config: $CONF"

# --- 2) [dvbapi] vorhanden? ---
if ! grep -q '^\[dvbapi\]' "$CONF"; then
    echo "FEHLER: In $CONF gibt es keinen [dvbapi]-Abschnitt."
    echo "Nichts geaendert."
    exit 1
fi

# --- 3) Schon gesetzt? ---
AKT=$(sed -n '/\[dvbapi\]/,/^\[/p' "$CONF" | grep -E '^[[:space:]]*extended_cw_api[[:space:]]*=' | head -1 | sed 's/.*=[[:space:]]*//' | tr -d '[:space:]')
if [ "$AKT" = "1" ]; then
    echo ""
    echo "extended_cw_api = 1 ist bereits gesetzt - keine Aenderung noetig."
    echo "Falls dmxcsa trotzdem NICHT AKTIV zeigt: Sender einmal neu aufrufen."
    exit 0
fi

# --- 4) Sichern ---
cp -f "$CONF" "$CONF.bak-$STAMP"
echo "Backup: $CONF.bak-$STAMP"

# --- 5) extended_cw_api = 1 nur im [dvbapi] setzen/einfuegen ---
TMP="$CONF.tmp-$STAMP"
awk '
/^\[dvbapi\]/      { indvb=1; print; next }
/^\[/ && indvb     { if(!added){print "extended_cw_api                = 1"; added=1} indvb=0; print; next }
indvb && $1=="extended_cw_api" { print "extended_cw_api                = 1"; added=1; next }
                   { print }
END                { if(indvb && !added) print "extended_cw_api                = 1" }
' "$CONF" > "$TMP"

# Plausi: Ergebnis muss die Zeile enthalten
if ! sed -n '/\[dvbapi\]/,/^\[/p' "$TMP" | grep -qE '^extended_cw_api[[:space:]]*=[[:space:]]*1'; then
    echo "FEHLER beim Schreiben - lasse Original unveraendert."
    rm -f "$TMP"
    exit 1
fi
mv "$TMP" "$CONF"
sync
echo "extended_cw_api = 1 gesetzt."

# --- 6) OSCam neu starten ---
echo "Starte OSCam neu ..."
if [ -x /etc/init.d/softcam ]; then
    /etc/init.d/softcam restart >/dev/null 2>&1
elif [ -x /etc/init.d/softcam.oscam ]; then
    /etc/init.d/softcam.oscam restart >/dev/null 2>&1
else
    # Reserve: ueber Enigma2-Neustart (startet den Softcam mit)
    echo "Kein Softcam-Initskript gefunden - Oberflaeche startet neu (init 4 -> init 3)."
    RESTART='sleep 2; init 4; sleep 5; init 3'
    if command -v setsid >/dev/null 2>&1; then
        setsid sh -c "$RESTART" </dev/null >/dev/null 2>&1 &
    else
        ( sh -c "$RESTART" </dev/null >/dev/null 2>&1 & )
    fi
    echo ""
    echo "FERTIG. Nach dem Neustart Sky-Sender aufrufen - laeuft dann ueber CSA-ALT."
    exit 0
fi

sleep 2
echo ""
echo "FERTIG. OSCam neu gestartet."
echo "Jetzt einen Sky-Sender aufrufen - dmxcsa sollte auf AKTIV / CSA-ALT springen."
exit 0

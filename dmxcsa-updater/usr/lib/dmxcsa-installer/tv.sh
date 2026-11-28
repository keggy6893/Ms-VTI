# Meldungen am Fernseher ueber OpenWebif - nur mit wget (kein curl noetig)
#   tv TYP TEXT SEKUNDEN   (1 Info, 2 Warnung, 3 Fehler; 0 = bleibt bis OK)
#   tvzu                   offene Meldung schliessen (Taste Exit)
#   neustart               Box neu starten (Webif, sonst reboot)

# Text fuer die URL kodieren (jedes Byte als %XX, auch Umlaute/Zeilenumbrueche).
# Mehrere Wege, weil das od von BusyBox je nach Image stark abgespeckt ist (z. B. VTI: kein -A/-t).
urlenc() {
  h=$(printf '%s' "$1" | od -An -tx1 -v 2>/dev/null | tr -d ' \n')
  if [ -z "$h" ]; then
    # abgespecktes od: nur -b (oktal) -> selbst in hex umrechnen
    h=$(printf '%s' "$1" | od -b -v 2>/dev/null | awk '{ for (i = 2; i <= NF; i++) { o = $i; d = 0
         for (j = 1; j <= length(o); j++) d = d * 8 + substr(o, j, 1); printf "%02x", d } }')
  fi
  if [ -z "$h" ] && command -v hexdump >/dev/null 2>&1; then
    h=$(printf '%s' "$1" | hexdump -v -e '/1 "%02x"')
  fi
  printf '%s' "$h" | sed 's/\(..\)/%\1/g'
}

_webif() { wget -q -T 10 -O - "http://127.0.0.1/web/$1" 2>/dev/null; }

_sid() {
  sid=$(wget -q -T 10 -O - --post-data='' http://127.0.0.1/web/session 2>/dev/null \
        | sed -n 's|.*<e2sessionid>\(.*\)</e2sessionid>.*|\1|p')
  if [ -n "$sid" ]; then sidarg="&sessionid=$sid"; else sidarg=""; fi
}

# Ohne OpenWebif (z. B. DreamOS): Meldung ueber das Plugin DmxcsaUpdater.
# Das Plugin erneuert /tmp/dmxcsa-wahl.lebt alle 3 s und liest /tmp/dmxcsa-meldung.txt
# (1. Zeile "TYP SEKUNDEN", danach der Text).
_plugin_da() {
  [ -f /tmp/dmxcsa-wahl.lebt ] || return 1
  a=$(stat -c %Y /tmp/dmxcsa-wahl.lebt 2>/dev/null) || return 0
  [ $(( $(date +%s) - a )) -lt 20 ]
}

_plugin_meldung() {
  _plugin_da || return 1
  { echo "$1 ${3:-0}"; printf '%s\n' "$2"; } > /tmp/dmxcsa-meldung.txt.tmp && mv -f /tmp/dmxcsa-meldung.txt.tmp /tmp/dmxcsa-meldung.txt
}

tv() {
  _sid
  r=$(_webif "message?text=$(urlenc "$2")&type=$1&timeout=${3:-0}$sidarg")
  case $r in *[Tt]rue*) return 0 ;; esac
  _plugin_meldung "$1" "$2" "$3" && return 0
  echo "Hinweis: TV-Meldung nicht moeglich."; return 1
}

tvzu() {
  _sid
  if [ -n "$(_webif "remotecontrol?command=174$sidarg")" ]; then sleep 3; return 0; fi
  if _plugin_da; then : > /tmp/dmxcsa-meldung.zu; sleep 4; return 0; fi
  echo "Hinweis: Meldung nicht geschlossen."
}

neustart() {
  _sid
  # ohne Webif-Antwort (z. B. DreamOS) gleich mit reboot neu starten
  [ -n "$(_webif "powerstate?newstate=2$sidarg")" ] && sleep 60
  # Laeuft dieses Script noch, hat der Neustart ueber das Webif nicht geklappt
  echo "Webif-Neustart ohne Wirkung, starte mit reboot neu ..."
  sync
  reboot
}

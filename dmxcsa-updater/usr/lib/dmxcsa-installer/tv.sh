# Meldungen am Fernseher ueber OpenWebif - nur mit wget (kein curl noetig)
#   tv TYP TEXT SEKUNDEN   (1 Info, 2 Warnung, 3 Fehler; 0 = bleibt bis OK)
#   tvzu                   offene Meldung schliessen (Taste Exit)
#   neustart               Box neu starten (Webif, sonst reboot)

# Text fuer die URL kodieren (jedes Byte als %XX, auch Umlaute/Zeilenumbrueche)
urlenc() {
  if command -v od >/dev/null 2>&1; then
    printf '%s' "$1" | od -An -tx1 -v | tr -d ' \n' | sed 's/\(..\)/%\1/g'
  else
    printf '%s' "$1" | hexdump -v -e '/1 "%%%02x"'
  fi
}

_webif() { wget -q -T 10 -O - "http://127.0.0.1/web/$1" 2>/dev/null; }

_sid() {
  sid=$(wget -q -T 10 -O - --post-data='' http://127.0.0.1/web/session 2>/dev/null \
        | sed -n 's|.*<e2sessionid>\(.*\)</e2sessionid>.*|\1|p')
  if [ -n "$sid" ]; then sidarg="&sessionid=$sid"; else sidarg=""; fi
}

tv() {
  _sid
  r=$(_webif "message?text=$(urlenc "$2")&type=$1&timeout=${3:-0}$sidarg")
  case $r in *[Tt]rue*) return 0 ;; *) echo "Hinweis: TV-Meldung nicht moeglich."; return 1 ;; esac
}

tvzu() {
  _sid
  _webif "remotecontrol?command=174$sidarg" >/dev/null || echo "Hinweis: Meldung nicht geschlossen."
  sleep 3
}

neustart() {
  _sid
  _webif "powerstate?newstate=2$sidarg" >/dev/null
  sleep 60
  # Laeuft dieses Script noch, hat der Neustart ueber das Webif nicht geklappt
  echo "Webif-Neustart ohne Wirkung, starte mit reboot neu ..."
  sync
  reboot
}

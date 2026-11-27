# Meldung am Fernseher: tv TYP TEXT SEKUNDEN (1 Info, 2 Warnung, 3 Fehler; 0 = bleibt bis OK)
# VTI: OpenWebif 1.2.9-vti braucht keine Session. Die Session-ID wird nur
# mitgeschickt, wenn das Webif eine liefert.
_sid() {
  sid=$(curl -s -m 10 -X POST http://localhost/web/session | sed -n 's|.*<e2sessionid>\(.*\)</e2sessionid>.*|\1|p')
  if [ -n "$sid" ]; then sidarg="sessionid=$sid"; else sidarg="x=1"; fi
}

tv() {
  _sid
  r=$(curl -s -m 10 -G http://localhost/web/message --data-urlencode "text=$2" -d "type=$1" -d "timeout=${3:-0}" -d "$sidarg")
  case $r in *[Tt]rue*) return 0 ;; *) echo "Hinweis: TV-Meldung nicht moeglich."; return 1 ;; esac
}

# Offene Meldung schliessen: Taste "Exit" (Code 174) wie auf der Fernbedienung
tvzu() {
  _sid
  curl -s -m 10 -G http://localhost/web/remotecontrol -d command=174 -d "$sidarg" >/dev/null || echo "Hinweis: Meldung nicht geschlossen."
  sleep 3
}

# Box neu starten: zuerst ueber das Webif (sauber), sonst direkt
neustart() {
  _sid
  curl -s -m 10 -X POST http://localhost/web/powerstate -d newstate=2 -d "$sidarg" >/dev/null 2>&1
  sleep 60
  # Laeuft dieses Script noch, hat der Neustart ueber das Webif nicht geklappt
  echo "Webif-Neustart ohne Wirkung, starte mit reboot neu ..."
  sync
  reboot
}

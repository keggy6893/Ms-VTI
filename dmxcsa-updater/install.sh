#!/bin/sh
# dmxcsa-Updater - Installation ohne ipk, alles in EINER Datei (nur wget noetig)
#
#   Installieren / aktualisieren:
#     wget -T 15 -O /tmp/i.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@<stand>/dmxcsa-updater/install.sh && sh /tmp/i.sh
#   Entfernen:
#     sh /tmp/i.sh remove
#
# Haelt dmxcsa automatisch aktuell (stuendlich + beim Start). OSCam wird nicht angefasst.
# Diese Datei ist automatisch erzeugt (gen_install.py) - alle Programmdateien stehen unten in schreibe_dateien().

VERSION=1.0.16
FILES="usr/bin/dmxcsa-update usr/bin/dmxcsa usr/lib/dmxcsa-installer/dmxcsa-auto usr/lib/dmxcsa-installer/feed.sh usr/lib/dmxcsa-installer/tv.sh etc/init.d/dmxcsa-updater etc/init.d/dmxcsa-depmod etc/init.d/dmxcsa-meldung usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/__init__.py usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/layout.py usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/monitor.py usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/bilder.py lib/systemd/system/dmxcsa-updater.service"
ROOT=${DMXUP_ROOT:-}

say() { echo "  $*"; }
fail() { echo ""; echo "  FEHLER: $*"; echo ""; exit 1; }

rc_add() { # name nummer S|D
  if command -v update-rc.d >/dev/null 2>&1; then
    if [ "$3" = S ]; then update-rc.d "$1" start "$2" S . >/dev/null 2>&1 && return 0
    else update-rc.d "$1" defaults "$2" >/dev/null 2>&1 && return 0; fi
  fi
  if [ "$3" = S ]; then mkdir -p /etc/rcS.d; ln -sf ../init.d/"$1" /etc/rcS.d/S"$2""$1"
  else for r in 2 3 4 5; do mkdir -p /etc/rc$r.d; ln -sf ../init.d/"$1" /etc/rc$r.d/S"$2""$1"; done; fi
}

rc_del() {
  update-rc.d -f "$1" remove >/dev/null 2>&1
  rm -f /etc/rc*.d/S[0-9][0-9]"$1"
}

alte_pakete_weg() {
  command -v opkg >/dev/null 2>&1 || return 0
  for p in dmxcsa-updater dmxcsa-installer; do
    if [ -n "$(opkg list-installed "$p" 2>/dev/null)" ]; then
      say "Altes Paket $p wird entfernt (das dmxcsa-Modul bleibt) ..."
      opkg remove "$p" >/dev/null 2>&1 || opkg remove --force-depends "$p" >/dev/null 2>&1
    fi
  done
}

entfernen() {
  echo ""; echo "  dmxcsa-Updater wird entfernt ..."
  [ -x /usr/bin/dmxcsa-update ] && /usr/bin/dmxcsa-update --remove-cron >/dev/null 2>&1
  [ -x /etc/init.d/dmxcsa-updater ] && /etc/init.d/dmxcsa-updater stop
  rc_del dmxcsa-updater
  rc_del dmxcsa-meldung
  if command -v systemctl >/dev/null 2>&1; then systemctl disable dmxcsa-updater.service >/dev/null 2>&1; fi
  rm -f /lib/systemd/system/dmxcsa-updater.service
  rm -f /usr/bin/dmxcsa-update /etc/init.d/dmxcsa-updater /etc/dmxcsa-pruefen
  rm -rf /etc/dmxcsa-updater /usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater
  rm -f /tmp/dmxcsa-wahl.* /tmp/dmxcsa-meldung.* /tmp/dmxcsa-monitor.log
  rm -rf /tmp/dmxcsa-monitor-img
  say "Fertig. Das dmxcsa-Modul bleibt installiert und laeuft weiter."
  say "Modul entfernen:  dmxcsa --remove"
  echo ""
}

# Alle Programmdateien (unveraendert, Pruefsummen in SUMMEN)
schreibe_dateien() { # zielverzeichnis
  mkdir -p "$1/usr/bin"
  cat > "$1/usr/bin/dmxcsa-update" <<'MS_DATEI_ENDE_1'
#!/bin/sh
# dmxcsa-Updater 1.0.16: dmxcsa automatisch installieren und aktuell halten (OSCam wird nicht angefasst)
# Braucht nur wget (kein curl).
#   --first       direkt nach der ipk-Installation (installiert ggf. + Neustart wie das Original)
#   --install     nur installieren, kein Neustart
#   --cron        stuendlicher Lauf: pruefen, aktualisieren; Standby -> Neustart,
#                 Box an -> Fenster "Jetzt neu starten? Ja/Nein" (einmal pro Version)
#   --boot        nach dem Start: pruefen (Neustart ist ja gerade passiert)
#   --now         sofort pruefen (Taste im Plugin), Meldung am TV
#   --loop        ohne cron: jede Stunde --cron
#   --setup-cron / --remove-cron
#   1 / 2 / ...   bestimmte Version (2.0-preview1, 2.0-preview2 ...) installieren und festhalten
#   neu           Festhalten aufheben, neueste Version
#   wahl          Versionsliste am Fernseher (Plugin)
#   --status      KEY=WERT fuer das Plugin
PATH="$PATH:/sbin:/usr/sbin:/bin:/usr/bin"
MODE=${1:---now}
ST=/etc/dmxcsa-updater/state
LOG=/etc/dmxcsa-updater/update.log
LOCK=/tmp/dmxcsa-updater.lock
lock_frei() { rm -f "$LOCK/pid"; rmdir "$LOCK" 2>/dev/null; }
REPO_API=https://api.github.com/repos/oe-alliance-kernels/dmxcsa-modules
API=$REPO_API/releases/latest
K=$(uname -r)
mkdir -p /etc/dmxcsa-updater

log() { echo "$(date '+%F %T') $*" >> "$LOG"; echo "$*"; }
[ -f /usr/lib/dmxcsa-installer/tv.sh ] && . /usr/lib/dmxcsa-installer/tv.sh
command -v tv >/dev/null 2>&1 || tv() { return 1; }
command -v wget >/dev/null 2>&1 || { echo "wget fehlt"; exit 1; }
# Zeitlimit; GNU-wget wuerde sonst bis zu 20 Mal wiederholen
if wget --version 2>/dev/null | grep -q 'GNU Wget'; then WOPT="-t 3 -T 20"; else WOPT="-T 20"; fi

st_get() { sed -n "s/^$1=//p" "$ST" 2>/dev/null | tail -n 1; }
st_set() {
  touch "$ST"; grep -v "^$1=" "$ST" > "$ST.tmp" 2>/dev/null; echo "$1=$2" >> "$ST.tmp"; mv -f "$ST.tmp" "$ST"
}
norm() { echo "$1" | sed 's/^[vV]//; s/~/-/g; s/[: ]//g'; }
aktiv_version() { head -n 1 /proc/dmxcsa 2>/dev/null | sed -n 's/^dmxcsa \([^:]*\):.*/\1/p' | sed 's/^ *//; s/ *$//; s/  */-/g'; }
aktiv() { grep -q 'enabled=1' /proc/dmxcsa 2>/dev/null; }
neu_version() {
  wget -q $WOPT -U dmxcsa-updater -O - "$API" 2>/dev/null | tr ',' '\n' | grep '"tag_name"' | head -n 1 \
    | sed 's/.*"tag_name"[^"]*"\([^"]*\)".*/\1/'
}
ist_atv() { grep -qiE 'openatv' /etc/issue /etc/image-version 2>/dev/null; }
modul_da() { [ -f "/lib/modules/$K/extra/dmxcsa.ko" ]; }

warte_opkg() {
  i=0
  while pidof opkg >/dev/null 2>&1; do i=$((i+1)); [ "$i" -gt 150 ] && return 1; sleep 2; done
  return 0
}

rc_meldung() {
  if command -v update-rc.d >/dev/null 2>&1; then update-rc.d dmxcsa-meldung defaults 99 >/dev/null 2>&1 && return 0; fi
  for r in 2 3 4 5; do mkdir -p /etc/rc$r.d; ln -sf ../init.d/dmxcsa-meldung /etc/rc$r.d/S99dmxcsa-meldung; done
}

# Installiert oder aktualisiert. 0 = neues Modul installiert (Neustart noetig)
installiere() {
  warte_opkg || { log "opkg ist gesperrt, spaeter erneut"; return 1; }
  vorher=$(aktiv_version); [ -n "$vorher" ] || vorher=$(st_get VERSION)
  stub=$(mktemp -d /tmp/dmxcsa-stub.XXXXXX)
  printf '#!/bin/sh\necho "Laden des Moduls auf den Neustart verschoben."\n' > "$stub/modprobe"
  chmod 755 "$stub/modprobe"
  quelle=
  if [ -z "$DMXCSA_API" ] && ist_atv && PATH="$stub:$PATH" sh /usr/lib/dmxcsa-installer/feed.sh >> "$LOG" 2>&1; then
    quelle=feed
  elif PATH="$stub:$PATH" /usr/lib/dmxcsa-installer/dmxcsa-auto --auto >> "$LOG" 2>&1; then
    quelle=github
  fi
  rm -rf "$stub"
  if [ -z "$quelle" ]; then
    log "dmxcsa NICHT installiert (kein passendes Modul oder Download-Fehler, siehe Log)"
    return 1
  fi
  depmod -a >/dev/null 2>&1
  touch /etc/dmxcsa-pruefen
  rc_meldung
  st_set SOURCE "$quelle"
  [ "$quelle" = github ] && [ -n "$NEU" ] && st_set VERSION "$(norm "$NEU")"
  st_set REBOOT 1
  st_set INSTALLED "$(date '+%F %T')"
  # Nach dem Neustart fragen "Probleme? zurueck?" - nur bei einem echten Update (nicht beim Zurueckgehen)
  if [ -z "$DMXCSA_API" ] && [ -n "$vorher" ] && [ "$(norm "$vorher")" != "$(norm "$NEU")" ]; then
    st_set PREV "$(norm "$vorher")"; st_set ASK_AFTER 1
  fi
  log "dmxcsa installiert (Quelle: $quelle${NEU:+, Version $(norm "$NEU")}), aktiv nach Neustart"
  return 0
}

# Prueft auf Updates. 0 = etwas installiert
pruefe() {
  st_set CHECKED "$(date '+%F %T')"
  quelle=$(st_get SOURCE)
  NEU=$(neu_version)
  [ -n "$NEU" ] && st_set LATEST "$(norm "$NEU")"
  fest=$(st_get FEST)
  if ! modul_da; then
    log "Kein dmxcsa-Modul fuer Kernel $K vorhanden (neu oder nach Kernel-Update) -> installieren"
    if [ -n "$fest" ]; then version_installieren "$fest"; return $?; fi
    installiere; return $?
  fi
  if [ -n "$fest" ]; then
    if [ -n "$NEU" ] && [ "$(norm "$NEU")" != "$fest" ] && [ "$(st_get ANNOUNCED_FEST)" != "$(norm "$NEU")" ]; then
      st_set ANNOUNCED_FEST "$(norm "$NEU")"
      tv 1 "dmxcsa $fest ist festgehalten (keine Auto-Updates).
Neuere Version verfügbar: $(norm "$NEU")

Zur neuesten wechseln:  dmxcsa-update neu" 30
    fi
    log "dmxcsa $fest ist festgehalten, kein Update"; return 2
  fi
  if [ "$quelle" = feed ] || { [ -z "$quelle" ] && ist_atv; }; then
    warte_opkg || return 1
    opkg update >/dev/null 2>&1
    if opkg list-upgradable 2>/dev/null | grep -qE "^(dmxcsa|kernel-module-dmxcsa)"; then
      log "Feed-Update fuer dmxcsa gefunden"
      if opkg upgrade dmxcsa "kernel-module-dmxcsa-$K" >> "$LOG" 2>&1; then
        depmod -a >/dev/null 2>&1; touch /etc/dmxcsa-pruefen; rc_meldung
        st_set SOURCE feed; st_set REBOOT 1; log "Feed-Update installiert, aktiv nach Neustart"; return 0
      fi
      log "Feed-Update fehlgeschlagen"; return 1
    fi
    log "dmxcsa aus dem Feed ist aktuell"; return 2
  fi
  if [ -z "$NEU" ]; then log "GitHub nicht erreichbar, naechster Versuch spaeter"; return 1; fi
  hat=$(st_get VERSION); [ -n "$hat" ] || hat=$(aktiv_version)
  if [ "$(norm "$hat")" = "$(norm "$NEU")" ]; then
    log "dmxcsa ist aktuell ($(norm "$NEU"))"; return 2
  fi
  log "dmxcsa-Update: installiert ${hat:-?}, neu $(norm "$NEU")"
  installiere
}

status_json() { wget -q -T 10 -O - http://127.0.0.1/api/statusinfo 2>/dev/null; }

# Release-Tag zu einer Kurzangabe finden: "1" -> 2.0-preview1, "2.0-preview1", "v2.0-preview1"
tag_finden() {
  wget -q $WOPT -U dmxcsa-updater -O - "$REPO_API/releases?per_page=50" 2>/dev/null | tr ',' '\n' \
    | grep '"tag_name"' | sed 's/.*"tag_name"[^"]*"\([^"]*\)".*/\1/' > /tmp/dmxcsa-tags.txt
  [ -s /tmp/dmxcsa-tags.txt ] || return 1
  case "$1" in
    [0-9]|[0-9][0-9]) t=$(grep -E "preview$1\$" /tmp/dmxcsa-tags.txt | head -n 1) ;;
    *) w=$(norm "$1"); t=$(while read -r x; do [ "$(norm "$x")" = "$w" ] && echo "$x"; done < /tmp/dmxcsa-tags.txt | head -n 1) ;;
  esac
  [ -n "$t" ] && echo "$t"
}

# Bestimmte Version installieren und festhalten. 0 = installiert
version_installieren() {
  tag=$(tag_finden "$1")
  if [ -z "$tag" ]; then
    liste=$(sed 's/^v//' /tmp/dmxcsa-tags.txt 2>/dev/null | tr '\n' ' ')
    log "Version $1 nicht gefunden. Verfuegbar: ${liste:-? (GitHub nicht erreichbar)}"
    tv 2 "dmxcsa: Version $1 nicht gefunden.
Verfügbar: ${liste:-GitHub nicht erreichbar}" 20
    return 1
  fi
  ver=$(norm "$tag")
  log "Installiere festgehaltene Version $ver"
  NEU=$tag
  if DMXCSA_API="$REPO_API/releases/tags/$tag" installiere; then
    st_set FEST "$ver"; st_set VERSION "$ver"; st_set ASK_AFTER 0; st_set SOURCE github
    return 0
  fi
  tv 3 "dmxcsa $ver konnte nicht installiert werden
(kein Modul für diese Box/diesen Kernel?).
Es wurde nichts geändert." 20
  return 1
}

# Vorgaengerversion zur laufenden Version (aus der Release-Liste, neueste zuerst)
vorgaenger() {
  tag_finden x >/dev/null 2>&1   # fuellt /tmp/dmxcsa-tags.txt
  [ -s /tmp/dmxcsa-tags.txt ] || return 1
  a=$(norm "$1"); gefunden=0
  while read -r x; do
    if [ "$gefunden" = 1 ]; then norm "$x"; return 0; fi
    [ "$(norm "$x")" = "$a" ] && gefunden=1
  done < /tmp/dmxcsa-tags.txt
  return 1
}

# Laeuft das Auswahl-Plugin? (es erneuert /tmp/dmxcsa-wahl.lebt alle 3 Sekunden)
plugin_lebt() {
  rm -f /tmp/dmxcsa-wahl.lebt
  i=0; while [ "$i" -lt 8 ]; do [ -f /tmp/dmxcsa-wahl.lebt ] && return 0; sleep 1; i=$((i+1)); done
  return 1
}

# Versionsliste am TV. Gibt "behalten", "neu" oder eine Version aus. Rueckgabe 1 = Liste nicht moeglich
auswahl() { # kopfzeilen (mit \n getrennt)
  plugin_lebt || return 1
  tag_finden x >/dev/null 2>&1; [ -s /tmp/dmxcsa-tags.txt ] || return 1
  akt=$(norm "$(aktiv_version)"); prev=$(st_get PREV); fest=$(st_get FEST)
  neueste=$(norm "$(head -n 1 /tmp/dmxcsa-tags.txt)")
  e="[\"${akt:-aktuelle Version} behalten\", \"läuft\", \"behalten\"]"
  nz=""   # festgehalten: die neueste Version hebt das Festhalten auf (ein Eintrag statt zwei)
  if [ -n "$fest" ] && [ "$akt" != "$neueste" ]; then
    e="$e, [\"$neueste\", \"neueste + Auto-Update\", \"neu\"]"; nz=1
  fi
  while read -r x; do
    v=$(norm "$x"); [ "$v" = "$akt" ] && continue
    [ -n "$nz" ] && [ "$v" = "$neueste" ] && continue
    z=""; [ "$v" = "$neueste" ] && z="neueste"; [ -n "$prev" ] && [ "$v" = "$prev" ] && z="vorher installiert"
    e="$e, [\"$v\", \"$z\", \"$v\"]"
  done < /tmp/dmxcsa-tags.txt
  rm -f /tmp/dmxcsa-wahl.antwort /tmp/dmxcsa-wahl.gezeigt
  printf '{"titel": "%s", "timeout": 60, "eintraege": [%s]}\n' "$1" "$e" > /tmp/dmxcsa-wahl.json.tmp
  mv -f /tmp/dmxcsa-wahl.json.tmp /tmp/dmxcsa-wahl.json
  i=0
  while [ "$i" -lt 80 ]; do
    if [ -f /tmp/dmxcsa-wahl.antwort ]; then cat /tmp/dmxcsa-wahl.antwort; rm -f /tmp/dmxcsa-wahl.antwort; return 0; fi
    # nach 8 s nicht angezeigt -> Plugin haengt, Rueckfall
    [ "$i" = 8 ] && [ -f /tmp/dmxcsa-wahl.json ] && { rm -f /tmp/dmxcsa-wahl.json; return 1; }
    sleep 1; i=$((i+1))
  done
  echo behalten
}

# Version installieren, festhalten, Meldung, Neustart
zurueck_und_neustart() { # version
  if version_installieren "$1"; then
    tv 1 "dmxcsa $1 wird installiert
und festgehalten (keine Auto-Updates).

Zurück zur neuesten Version:
dmxcsa-update neu  (oder Plugin \"dmxcsa Version\")

Die Box startet gleich neu." 15
    sleep 17; st_set REBOOT 0; sync
    lock_frei
    neustart
  fi
}

# Festhalten aufheben und neueste Version installieren
auf_neueste() {
  st_set FEST ""; st_set ANNOUNCED_FEST ""
  log "Festhalten aufgehoben"
  pruefe; rc=$?
  if [ "$rc" = 0 ]; then
    echo "Neueste dmxcsa-Version installiert. Die Box startet neu."
    tv 1 "dmxcsa: Neueste Version $(st_get LATEST) wird installiert.
Auto-Update ist wieder an.

Die Box startet gleich neu." 15
    st_set ASK_AFTER 0; st_set ASKED_FOR "$(st_get LATEST)"
    sleep 17; st_set REBOOT 0; sync
    lock_frei
    neustart
  else
    echo "dmxcsa ist bereits die neueste Version ($(aktiv_version)). Auto-Update ist wieder an."
    tv 1 "dmxcsa $(aktiv_version) ist die neueste Version.
Auto-Update ist wieder an." 15
  fi
}

# Einmal pro Version fragen: Liste (Plugin) oder Ja/Nein. Rueckgabe 0 = Nutzer hat gewechselt
probleme_frage() { # vorgaenger [zusatztext]
  akt=$(aktiv_version)
  [ -n "$akt" ] || return 1
  [ -n "$(st_get FEST)" ] && return 1
  [ "$(st_get ASKED_FOR)" = "$(norm "$akt")" ] && return 1
  st_set ASKED_FOR "$(norm "$akt")"
  w=$(auswahl "dmxcsa $akt läuft.$(printf '%s' "$2" | sed 's/$/\\n/' | tr -d '\n')\nProbleme? Dann eine ältere Version wählen:"); rc=$?
  if [ "$rc" = 0 ]; then
    case "$w" in
      ""|behalten) log "Nutzer: Version $akt behalten"; return 1 ;;
      neu) auf_neueste; return 0 ;;
      *) log "Nutzer: Probleme mit $akt, wechselt zu $w"; zurueck_und_neustart "$w"; return 0 ;;
    esac
  fi
  # Rueckfall ohne Plugin: Ja/Nein auf die vorherige Version
  [ -n "$1" ] || return 1
  frage "dmxcsa $akt läuft.$2

Gibt es Probleme (Bild, Ton, Aussetzer)?
Ja = zurück zu $1
Nein = neue Version behalten"; a=$?
  [ "$a" = 0 ] || { log "Nutzer: Version $akt behalten (Nein/keine Antwort)"; return 1; }
  log "Nutzer: Probleme mit $akt, zurueck zu $1"
  zurueck_und_neustart "$1"
  return 0
}

standby_ohne_aufnahme() {
  s=$(status_json)
  [ -n "$s" ] || return 1
  echo "$s" | grep -qiE '"inStandby"[^,}]*true' || return 1
  echo "$s" | grep -qiE '"isRecording"[^,}]*true' && return 1
  return 0
}

nimmt_auf() { status_json | grep -qiE '"isRecording"[^,}]*true'; }

# Ja/Nein-Fenster am TV (OpenWebif). 0 = Ja gedrueckt
frage() {
  _sid
  r=$(_webif "message?text=$(urlenc "$1")&type=0&timeout=60$sidarg")
  case $r in *[Tt]rue*) ;; *) return 2 ;; esac
  sleep 62
  a=$(_webif "messageanswer?getanswer=now$sidarg")
  echo "$a" | grep -qi 'yes' && return 0
  return 1
}

crontab_datei() {
  for d in /etc/cron/crontabs /var/spool/cron/crontabs; do
    [ -d "$d" ] && { echo "$d/root"; return 0; }
  done
  if command -v crond >/dev/null 2>&1; then mkdir -p /etc/cron/crontabs; echo /etc/cron/crontabs/root; return 0; fi
  return 1
}

setup_cron() {
  f=$(crontab_datei) || { log "Kein cron auf diesem Image, der Updater prueft beim Boot und jede Stunde"; st_set CRON loop; return 1; }
  min=$(awk 'BEGIN { srand(); print int(rand() * 60) }')
  touch "$f"; grep -v '# dmxcsa-updater' "$f" > "$f.tmp"
  echo "$min * * * * /usr/bin/dmxcsa-update --cron >/dev/null 2>&1 # dmxcsa-updater" >> "$f.tmp"
  mv -f "$f.tmp" "$f"; chmod 600 "$f"
  if ! pidof crond >/dev/null 2>&1; then
    if [ -x /etc/init.d/busybox-cron ]; then /etc/init.d/busybox-cron start >/dev/null 2>&1
    elif [ -x /etc/init.d/crond ]; then /etc/init.d/crond start >/dev/null 2>&1
    else crond -c "$(dirname "$f")" >/dev/null 2>&1; fi
  fi
  # Zeitplan in crontab ggf. neu einlesen
  command -v crontab >/dev/null 2>&1 && crontab -c "$(dirname "$f")" -l >/dev/null 2>&1
  st_set CRON "stündlich (Minute $min)"
  log "Cron eingerichtet: stuendlich zur Minute $min ($f)"
}

remove_cron() {
  for f in /etc/cron/crontabs/root /var/spool/cron/crontabs/root; do
    [ -f "$f" ] && { grep -v '# dmxcsa-updater' "$f" > "$f.tmp"; mv -f "$f.tmp" "$f"; }
  done
}

# Nur LESEN: steht extended_cw_api = 1 in der oscam.conf? (es wird nichts geaendert)
ecw_hinweis() {
  # 1. Config-Ordner der laufenden OSCam (-c / --config-dir), 2. uebliche Ordner
  dirs=""
  for pd in /proc/[0-9]*; do
    case "$(cat "$pd/comm" 2>/dev/null)" in *oscam*|*ncam*) ;; *) continue ;; esac
    d=$(tr '\0' '\n' < "$pd/cmdline" 2>/dev/null | awk 'n { print; exit } /^(-c|--config-dir)$/ { n = 1 } /^--config-dir=/ { sub(/^[^=]*=/, ""); print; exit }')
    [ -n "$d" ] && dirs="$dirs $d"
  done
  dirs="$dirs /etc/tuxbox/config /etc/tuxbox/config/oscam /etc/tuxbox/config/oscam-emu /var/tuxbox/config /var/tuxbox/config/oscam /usr/keys /var/keys /etc/oscam /usr/local/etc /var/etc"
  gefunden=0
  for d in $dirs; do
    c="$d/oscam.conf"; [ -f "$c" ] || continue
    gefunden=1
    awk '{ sub(/\r$/, "") }
         /^[ \t]*\[/ { d = ($0 ~ /^[ \t]*\[dvbapi\]/) }
         d && /^[ \t]*extended_cw_api[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*(#.*)?$/, "", v) }
         END { exit (v == "1") ? 0 : 1 }' "$c" && return 0
  done
  [ "$gefunden" = 1 ] || return 0   # keine oscam.conf gefunden: kein Hinweis
  printf '\n\nHinweis: In oscam.conf fehlt unter [dvbapi]:\nextended_cw_api = 1'
}

# Log klein halten
[ -f "$LOG" ] && [ "$(wc -l < "$LOG")" -gt 400 ] && { tail -n 200 "$LOG" > "$LOG.tmp"; mv -f "$LOG.tmp" "$LOG"; }

case "$MODE" in
  --status)
    echo "AKTIV=$(aktiv && echo 1 || echo 0)"; echo "AKTIV_VERSION=$(aktiv_version)"
    for k in FEST ASKED_FOR SOURCE VERSION LATEST PREV REBOOT CHECKED CRON INSTALLED ANNOUNCED; do echo "$k=$(st_get $k)"; done
    exit 0 ;;
  --setup-cron) setup_cron; exit $? ;;
  --remove-cron) remove_cron; exit 0 ;;
  --loop)
    while true; do sleep 3600; "$0" --cron; done ;;
esac

lock_holen() {
  if mkdir "$LOCK" 2>/dev/null; then echo $$ > "$LOCK/pid"; return 0; fi
  p=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -z "$p" ] || ! kill -0 "$p" 2>/dev/null; then   # verwaiste Sperre
    lock_frei; mkdir "$LOCK" 2>/dev/null && { echo $$ > "$LOCK/pid"; return 0; }
  fi
  return 1
}
case "$MODE" in
  --cron|--boot|--now) lock_holen || { echo "laeuft bereits"; exit 0; } ;;
  *) n=0; until lock_holen; do   # Handbefehl: warten, bis z.B. eine TV-Frage fertig ist
       [ "$n" = 0 ] && echo "Warte, am TV ist gerade eine Frage offen ..."
       n=$((n+1)); [ "$n" -gt 90 ] && { echo "laeuft bereits"; exit 0; }; sleep 1; done ;;
esac
trap 'lock_frei' EXIT

case "$MODE" in
  [0-9]|[0-9][0-9]|*preview*|v[0-9]*)
    tag_finden "$MODE" >/dev/null && echo "dmxcsa $(norm "$(tag_finden "$MODE")") wird installiert und festgehalten, danach Neustart."
    zurueck_und_neustart "$MODE"
    exit 0 ;;
  neu|--latest)
    auf_neueste
    exit 0 ;;
  wahl)
    w=$(auswahl "dmxcsa $(aktiv_version) läuft.\nVersion wählen:"); rc=$?
    if [ "$rc" != 0 ]; then
      echo "Auswahlliste am TV nicht moeglich (Plugin laeuft nicht - GUI einmal neu starten: init 4 && init 3)."
      echo "Per Befehl: dmxcsa-update 1 | 2 | ...   oder   dmxcsa-update neu"
      exit 1
    fi
    case "$w" in
      ""|behalten) echo "Nichts geaendert." ;;
      neu) auf_neueste ;;
      *) zurueck_und_neustart "$w" ;;
    esac
    exit 0 ;;
  --first)
    if aktiv && modul_da; then
      pruefe; rc=$?
      zeit=$(st_get CRON); [ "$zeit" = loop ] && zeit="jede Stunde"
      if [ "$rc" = 0 ]; then
        tv 1 "dmxcsa-Updater ist eingerichtet.

Neues dmxcsa installiert, aktiv nach dem nächsten Neustart
(im Standby automatisch).$(ecw_hinweis)

Mit OK schließen." 0
      else
        prev=$(vorgaenger "$(aktiv_version)")
        if [ -n "$prev" ] && [ -z "$(st_get FEST)" ]; then
          probleme_frage "$prev" "
dmxcsa-Updater ist eingerichtet, Prüfung ${zeit:-stündlich}.$(ecw_hinweis)"
        else
          tv 1 "dmxcsa-Updater ist eingerichtet.

dmxcsa $(aktiv_version) läuft.
Automatische Prüfung: ${zeit:-stündlich} und beim Start.$(ecw_hinweis)

Mit OK schließen." 0
        fi
      fi
      exit 0
    fi
    NEU=$(neu_version); [ -n "$NEU" ] && st_set LATEST "$(norm "$NEU")"
    tv 1 "dmxcsa wird installiert. Bitte NICHTS drücken." 0
    if installiere; then
      tvzu 2>/dev/null
      tv 1 "FERTIG!

Die Box startet in 20 Sekunden von selbst neu.
Nach dem Neustart kommt eine Bestätigung.$(ecw_hinweis)

Bis dahin bitte NICHTS drücken." 20
      sleep 22; st_set REBOOT 0; sync
      lock_frei
      neustart
    else
      tvzu 2>/dev/null
      grund="Für diese Box/diesen Kernel gibt es (noch) kein Modul."
      grep -qE "Download fehlgeschlagen|Download ist leer|Could not resolve" "$LOG" && grund="Download fehlgeschlagen. Internet/DNS der Box prüfen."
      tv 3 "dmxcsa wurde NICHT installiert.
$grund
Der Updater prüft täglich weiter.

Mit OK schließen." 0
    fi
    exit 0 ;;
  --install)
    if aktiv && modul_da; then log "dmxcsa laeuft bereits ($(aktiv_version))"; st_set REBOOT 0; exit 2; fi
    NEU=$(neu_version); [ -n "$NEU" ] && st_set LATEST "$(norm "$NEU")"
    installiere; exit $? ;;
  --boot)
    st_set REBOOT 0
    aktiv && log "Boot: dmxcsa $(aktiv_version) aktiv" || log "Boot: dmxcsa nicht aktiv"
    # Nach dem Neustart: bei neuer Version einmal fragen, ob es Probleme gibt
    if aktiv; then
      prev=$(st_get PREV); [ "$(st_get ASK_AFTER)" = 1 ] || prev=""
      [ -n "$prev" ] || prev=$(vorgaenger "$(aktiv_version)")
      st_set ASK_AFTER 0
      probleme_frage "$prev" && exit 0
    fi
    pruefe; rc=$?
    [ "$rc" = 0 ] && tv 1 "dmxcsa-Updater: dmxcsa-Update installiert.
Wird beim nächsten Neustart aktiv." 15
    exit 0 ;;
  --now)
    pruefe; rc=$?
    case $rc in
      0) tv 1 "dmxcsa-Updater: dmxcsa-Update installiert.
Wird beim nächsten Neustart aktiv." 15 ;;
      2) tv 1 "dmxcsa-Updater: dmxcsa ist aktuell ($(aktiv_version))." 8 ;;
      *) tv 2 "dmxcsa-Updater: dmxcsa-Prüfung fehlgeschlagen.
Details: /etc/dmxcsa-updater/update.log" 15 ;;
    esac
    exit 0 ;;
  --cron)
    pruefe
    if [ "$(st_get REBOOT)" = 1 ]; then
      ver=$(st_get VERSION); [ -n "$ver" ] || ver=$(st_get LATEST)
      if standby_ohne_aufnahme; then
        log "Box im Standby ohne Aufnahme: Neustart fuer dmxcsa-Update"
        st_set REBOOT 0; sync
        lock_frei
        neustart
      elif [ "$(st_get ANNOUNCED)" != "${ver:-neu}" ]; then
        st_set ANNOUNCED "${ver:-neu}"
        if nimmt_auf; then
          log "Update installiert, Aufnahme laeuft: nur Hinweis"
          tv 1 "dmxcsa-Updater: Neues dmxcsa ${ver} installiert.
Es wird aktiv, sobald die Box im Standby ist
(eine Aufnahme läuft gerade)." 30
        else
          frage "dmxcsa-Updater: Neues dmxcsa ${ver} installiert.

Jetzt neu starten, damit es aktiv wird?

Ja = Neustart  ·  Nein = später (beim nächsten Standby)"; a=$?
          if [ "$a" = 0 ]; then
            log "Nutzer: Jetzt neu starten"
            st_set REBOOT 0; sync
            lock_frei
            neustart
          elif [ "$a" = 2 ]; then
            log "Fenster nicht moeglich (OpenWebif), Neustart beim naechsten Standby"
          else
            log "Nutzer: spaeter (Nein oder keine Antwort), Neustart beim naechsten Standby"
          fi
        fi
      else
        log "Neustart noch offen (schon gemeldet), wartet auf Standby"
      fi
    fi
    exit 0 ;;
  *) echo "Benutzung: dmxcsa-update wahl  |  1|2|... (Version festhalten)  |  neu  |  --status  |  --now"; exit 1 ;;
esac
MS_DATEI_ENDE_1
  mkdir -p "$1/usr/bin"
  cat > "$1/usr/bin/dmxcsa" <<'MS_DATEI_ENDE_2'
#!/usr/bin/env bash
# Paket aus dem aktuellen dmxcsa-Release suchen, auswählen und installieren.
set -euo pipefail

clear

API_URL="https://api.github.com/repos/oe-alliance-kernels/dmxcsa-modules/releases/latest"
workdir=

cleanup() {
  if [[ -n ${workdir:-} ]]; then
    rm -rf -- "$workdir"
  fi
}
trap cleanup EXIT

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Verwendung: dmxcsa [--ipk|--deb|--remove]

Liest den Boxnamen vom Webinterface auf http://localhost.
Enter übernimmt den erkannten Namen, eine eigene Eingabe ersetzt ihn.
Danach sucht das Script passende Pakete im aktuellen Release
https://github.com/oe-alliance-kernels/dmxcsa-modules/releases/latest
und installiert die gewählte Nummer. Statt einer Nummer kann auch ein
anderer Boxname eingegeben werden.

Boxname remove oder --remove entfernt dmxcsa und kernel-module-dmxcsa
mit opkg remove oder dpkg --remove, je nach System.
Boxname exit beendet das Script.

Ohne Option werden .deb und .ipk angezeigt. --deb oder --ipk begrenzt die Liste.
EOF
}

normalize() {
  local s=${1,,}
  printf '%s' "${s//[^a-z0-9]/}"
}

package_order() {
  if [[ -d /etc/opkg || -d /var/lib/opkg ]]; then
    printf '%s\n' ipk
    return
  fi
  if command -v dpkg >/dev/null 2>&1; then
    printf '%s\n' deb
    return
  fi
  if command -v opkg >/dev/null 2>&1; then
    printf '%s\n' ipk
    return
  fi
  return 1
}

http_get() {
  local url=$1 dest=$2
  local code
  if command -v curl >/dev/null 2>&1; then
    code=$(curl -kfsSL --retry 3 --retry-delay 1 -A dmxcsa -o "$dest" -w '%{http_code}' "$url") || true
  elif command -v wget >/dev/null 2>&1; then
    if wget -q -O "$dest" -U dmxcsa "$url"; then
      code=200
    else
      code=000
    fi
  else
    die "curl oder wget wird benötigt."
  fi
  [[ $code == 200 ]] || die "Download fehlgeschlagen (HTTP ${code}): ${url}"
  [[ -s $dest ]] || die "Download ist leer: ${url}"
}

box_token() {
  local stem=${1%.*}
  printf '%s' "${stem##*_}"
}

trim_left() {
  printf '%s' "${1#"${1%%[![:space:]]*}"}"
}

field_value() {
  local value=$1
  value=${value#*:}
  value=$(trim_left "$value")
  value=${value#\"}
  value=${value%%\"*}
  value=${value%$'\r'}
  printf '%s' "$value"
}

load_release() {
  local json=$1 line url name
  [[ -s $json ]] || die "Release-Antwort ist leer."
  command -v tr >/dev/null 2>&1 || die "tr wird benötigt."
  tag=
  release_names=()
  release_urls=()
  while IFS= read -r line || [[ -n $line ]]; do
    case $line in
      *'"tag_name"'*)
        if [[ -z $tag ]]; then
          tag=$(field_value "$line")
        fi
        ;;
      *browser_download_url*)
        url=$(field_value "$line")
        name=${url##*/}
        name=${name//%20/ }
        case $name in
          *.ipk|*.deb)
            release_names+=("$name")
            release_urls+=("$url")
            ;;
        esac
        ;;
    esac
  done < <(tr ',' '\n' < "$json" | grep -e '"tag_name"' -e browser_download_url)
  [[ -n $tag ]] || die "Release-Antwort enthält keinen Tag."
}

collect_matches() {
  local query_norm=$1 allowed=$2 prefer=$3
  local i name url token token_norm rank ext bias
  match_lines=()
  for i in "${!release_names[@]}"; do
    name=${release_names[$i]}
    url=${release_urls[$i]}
    ext=${name##*.}
    [[ " $allowed " == *" $ext "* ]] || continue
    token=$(box_token "$name")
    token_norm=$(normalize "$token")
    [[ -n $token_norm ]] || continue
    rank=
    if [[ $token_norm == "$query_norm" ]]; then
      rank=0
    elif [[ $token_norm == "$query_norm"* ]]; then
      rank=1
    elif [[ $token_norm == *"$query_norm"* ]]; then
      rank=2
    elif [[ $query_norm == *kernelmodule* && $query_norm == *"$token_norm"* ]]; then
      rank=3
    else
      continue
    fi
    bias=1
    [[ $ext == "$prefer" ]] && bias=0
    match_lines+=("${rank}"$'\t'"${bias}"$'\t'"${name}"$'\t'"${url}")
  done
}

refine_boxname() {
  local _boxname=$1
  if [[ $_boxname == *UHD* ]]; then
    _boxname=${_boxname//UHD/}
  fi
  if [[ $_boxname == *4k* ]]; then
    _boxname=${_boxname// /}
  fi
  if [[ $_boxname == " "* ]]; then
    _boxname=${_boxname#" "}
  fi
  if [[ $_boxname == "one" ]]; then
    _boxname=dreamone
  elif [[ $_boxname == "two" ]]; then
    _boxname=dreamtwo
  fi
  _boxname=${_boxname// /}
  printf '%s' "$_boxname"
}

detect_boxname() {
  local SESSIONID _boxname
  command -v curl >/dev/null 2>&1 || return 1
  # Dieselben Aufrufe wie in der erprobten Box-Erkennung. pipefail ist dort aus,
  # sonst bricht grep ohne Treffer die Erkennung beim Start ab.
  set +o pipefail
  SESSIONID=`curl -ks -X POST "http://localhost/web/session" | grep -o -E "<e2sessionid>(.*)</e2sessionid>" |sed "s|.*<e2sessionid>\(.*\)</e2sessionid>.*|\\1|"`
  _boxname=`curl -ks -X POST "http://localhost/web/deviceinfo?&sessionid=$SESSIONID" | grep -o -E "<e2devicename>(.*)</e2devicename>" |sed "s|.*<e2devicename>\(.*\)</e2devicename>.*|\\1|"`
  set -o pipefail
  if [[ -n $SESSIONID ]]; then
    printf 'Session-ID: %s\n' "$SESSIONID" >&2
  fi
  _boxname=$(refine_boxname "$_boxname")
  [[ -n $(normalize "$_boxname") ]] || return 1
  printf '%s' "$_boxname"
}

prompt_boxname() {
  local detected=${1-}
  local entered
  while true; do
    if [[ -n $detected ]]; then
      printf 'Erkannter Boxname: \e[97m%s\e[0m\n' "$detected"
      printf '%s\n' "Enter übernimmt ihn, oder einen anderen Boxnamen eingeben. remove deinstalliert, exit beendet."
    else
      printf '%s\n' "Boxname eingeben. remove deinstalliert, exit beendet."
    fi
    read -r -p "Boxname: " entered || die "Abgebrochen."
    if [[ -z $entered && -n $detected ]]; then
      entered=$detected
    fi
    if [[ -n $(normalize "$entered") ]]; then
      boxname=$entered
      return 0
    fi
    printf '%s\n' "Bitte einen Boxnamen eingeben."
  done
}

show_installed() {
  local pkg info version status
  if [[ $(package_order || true) == ipk ]] && command -v opkg >/dev/null 2>&1; then
    for pkg in kernel-module-dmxcsa dmxcsa; do
      info=$(opkg status "$pkg" 2>/dev/null || true)
      version=
      status=
      while IFS= read -r line || [[ -n $line ]]; do
        case $line in
          Version:*) version=${line#Version:}; version=${version#"${version%%[![:space:]]*}"} ;;
          Status:*) status=${line#Status:}; status=${status#"${status%%[![:space:]]*}"} ;;
        esac
      done <<< "$info"
      if [[ $status == *" installed" && -n $version ]]; then
        printf 'Installiert: %s %s\n' "$pkg" "$version"
      fi
    done
    return 0
  fi
  if command -v dpkg-query >/dev/null 2>&1; then
    for pkg in kernel-module-dmxcsa dmxcsa; do
      status=$(dpkg-query -W -f '${Status}' "$pkg" 2>/dev/null || true)
      [[ $status == *" installed" ]] || continue
      version=$(dpkg-query -W -f '${Version}' "$pkg" 2>/dev/null || true)
      [[ -n $version ]] || continue
      printf 'Installiert: %s %s\n' "$pkg" "$version"
    done
  fi
}

remove_packages() {
  local prefer
  prefer=$(package_order || true)
  if [[ $prefer == ipk ]]; then
    command -v opkg >/dev/null 2>&1 || die "opkg wurde nicht gefunden."
    printf 'Entferne mit opkg ...\n'
    if [[ ${DMXCSA_DRY_RUN:-} == 1 ]]; then
      printf 'DRY-RUN: opkg remove dmxcsa kernel-module-dmxcsa\n'
      return 0
    fi
    run_install opkg remove dmxcsa kernel-module-dmxcsa
  else
    command -v dpkg >/dev/null 2>&1 || die "dpkg wurde nicht gefunden."
    printf 'Entferne mit dpkg ...\n'
    if [[ ${DMXCSA_DRY_RUN:-} == 1 ]]; then
      printf 'DRY-RUN: dpkg --remove dmxcsa kernel-module-dmxcsa\n'
      return 0
    fi
    run_install dpkg --remove dmxcsa kernel-module-dmxcsa
  fi
  printf '%s\n' "Fertig."
}

run_install() {
  if [[ $(id -u) -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    die "Bitte als root starten."
  fi
}

main() {
  local forced= prefer= allowed= boxname query_norm json sorted_count do_remove=0
  forced=
  while [[ $# -gt 0 ]]; do
    case $1 in
      --ipk) forced=ipk ;;
      --deb) forced=deb ;;
      --remove) do_remove=1 ;;
      -h|--help) usage; exit 0 ;;
      *) die "Unbekannte Option: $1 (siehe --help)" ;;
    esac
    shift
  done

  show_installed
  if [[ $do_remove -eq 1 ]]; then
    remove_packages
    exit 0
  fi

  prefer=$(package_order || true)
  if [[ -n $forced ]]; then
    allowed=$forced
    prefer=$forced
  else
    allowed="deb ipk"
    [[ -n $prefer ]] || prefer=deb
  fi

  local detected=
  detected=$(detect_boxname || true)
  prompt_boxname "$detected"
  if [[ $(normalize "$boxname") == exit ]]; then
    printf '%s\n' "Beendet."
    exit 0
  fi
  if [[ $(normalize "$boxname") == remove ]]; then
    remove_packages
    exit 0
  fi

  json=$(mktemp)
  trap 'rm -f "$json"' RETURN
  printf '%s\n' "Suche im aktuellen Release ..."
  http_get "$API_URL" "$json"
  load_release "$json"
  rm -f "$json"
  trap - RETURN

  local sorted=() line name url choice n picked=
  local -a shown_names=() shown_urls=()
  while [[ -z $picked ]]; do
    query_norm=$(normalize "$boxname")
    collect_matches "$query_norm" "$allowed" "$prefer"
    if [[ ${#match_lines[@]} -eq 0 ]]; then
      printf 'Keine Pakete für "%s" im Release %s.\n' "$boxname" "$tag"
      printf '%s\n' "Anderen Boxnamen eingeben."
      prompt_boxname ""
      continue
    fi

    sorted=()
    while IFS= read -r line; do
      [[ -n $line ]] || continue
      sorted+=("$line")
    done < <(printf '%s\n' "${match_lines[@]}" | LC_ALL=C sort)
    sorted_count=${#sorted[@]}

    printf 'Release %s, %d Treffer:\n' "$tag" "$sorted_count"

    shown_names=()
    shown_urls=()
    n=1
    for line in "${sorted[@]}"; do
    name=${line#*$'\t'}
    name=${name#*$'\t'}
    url=${name#*$'\t'}
    name=${name%%$'\t'*}
      shown_names+=("$name")
      shown_urls+=("$url")
      printf '  %d) %s\n' "$n" "$name"
      n=$((n + 1))
    done
    printf '%s\n' "Statt der Nummer kann ein anderer Boxname eingegeben werden."

    while true; do
      read -r -p "Nummer: " choice || die "Abgebrochen."
      if [[ $choice == [Qq] ]]; then
        printf '%s\n' "Abgebrochen."
        exit 0
      fi
      if [[ $choice =~ ^[0-9]+$ ]]; then
        if (( choice >= 1 && choice <= sorted_count )); then
          picked=$choice
          break
        fi
        printf 'Bitte eine Nummer von 1 bis %d eingeben, oder einen anderen Boxnamen.\n' "$sorted_count"
        continue
      fi
      if [[ $(normalize "$choice") == exit ]]; then
        printf '%s\n' "Beendet."
        exit 0
      fi
      if [[ $(normalize "$choice") == remove ]]; then
        remove_packages
        exit 0
      fi
      if [[ -n $(normalize "$choice") ]]; then
        boxname=$choice
        break
      fi
      printf '%s\n' "Bitte eine Nummer oder einen Boxnamen eingeben."
    done
  done

  name=${shown_names[$((picked - 1))]}
  url=${shown_urls[$((picked - 1))]}

  local dest
  workdir=$(mktemp -d "${TMPDIR:-/tmp}/dmxcsa.XXXXXX")
  dest="${workdir}/${name}"

  printf 'Lade %s herunter ...\n' "$name"
  http_get "$url" "$dest"

  # DMXCSA_DRY_RUN=1 lädt das Paket und zeigt den Installationsbefehl, ohne ihn auszuführen.
  case $name in
    *.ipk)
      if [[ ${DMXCSA_DRY_RUN:-} == 1 ]]; then
        printf 'DRY-RUN: opkg install --force-reinstall %s\n' "$dest"
        exit 0
      fi
      command -v opkg >/dev/null 2>&1 || die "opkg wurde nicht gefunden."
      printf 'Installiere mit opkg ...\n'
      run_install opkg install --force-reinstall "$dest"
      ;;
    *.deb)
      if [[ ${DMXCSA_DRY_RUN:-} == 1 ]]; then
        printf 'DRY-RUN: dpkg -i %s\n' "$dest"
        exit 0
      fi
      command -v dpkg >/dev/null 2>&1 || die "dpkg wurde nicht gefunden."
      printf 'Installiere mit dpkg ...\n'
      run_install dpkg -i "$dest"
      ;;
    *)
      die "Unbekanntes Paketformat: $name"
      ;;
  esac
  printf '%s\n' "Fertig."
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
MS_DATEI_ENDE_2
  mkdir -p "$1/usr/lib/dmxcsa-installer"
  cat > "$1/usr/lib/dmxcsa-installer/dmxcsa-auto" <<'MS_DATEI_ENDE_3'
#!/usr/bin/env bash
# dmxcsa-auto: automatische Modulauswahl (--auto) fuer Ms und den dmxcsa-Updater.
# Basis: dmxcsa aus dem dmxcsa-installer 1.0.11, mit -k und Paketformat-Erkennung
# aus dem neuen dmxcsa-Skript. Zum Bedienen per Hand: /usr/bin/dmxcsa
set -euo pipefail

# DMXCSA_API: bestimmte Version (Release-Tag), sonst die neueste
API_URL="${DMXCSA_API:-https://api.github.com/repos/oe-alliance-kernels/dmxcsa-modules/releases/latest}"
workdir=

cleanup() {
  if [[ -n ${workdir:-} ]]; then
     rm -rf -- "$workdir"
  fi
}
trap cleanup EXIT

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Verwendung: dmxcsa [--ipk|--deb]

Liest den Boxnamen vom Webinterface auf http://localhost.
Enter übernimmt den erkannten Namen, eine eigene Eingabe ersetzt ihn.
Danach sucht das Script passende Pakete im aktuellen Release
https://github.com/oe-alliance-kernels/dmxcsa-modules/releases/latest
und installiert die gewählte Nummer. Statt einer Nummer kann auch ein
anderer Boxname eingegeben werden.

Ohne Option gilt opkg/.ipk, sobald opkg installiert ist, sonst dpkg/.deb.
EOF
}

normalize() {
  local s=${1,,}
  printf '%s' "${s//[^a-z0-9]/}"
}

detect_ext() {
  # wie package_order im neuen dmxcsa: opkg-System -> ipk, sonst dpkg (DreamOS) -> deb
  if [[ -d /etc/opkg || -d /var/lib/opkg ]]; then
     printf '%s\n' ipk
  elif command -v dpkg >/dev/null 2>&1; then
     printf '%s\n' deb
  elif command -v opkg >/dev/null 2>&1; then
     printf '%s\n' ipk
  else
     return 1
  fi
}

http_get() {
  local url=$1 dest=$2
  local code
  code=000
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || die "curl oder wget wird benötigt."
  if command -v wget >/dev/null 2>&1; then   # wget zuerst, curl nur als Notloesung
     local wo="-T 20"
     wget --version 2>/dev/null | grep -q 'GNU Wget' && wo="-t 2 -T 20"
     if wget -q $wo -O "$dest" -U dmxcsa "$url" && [[ -s $dest ]]; then code=200; fi
  fi
  if [[ $code != 200 ]] && command -v curl >/dev/null 2>&1; then
     command -v wget >/dev/null 2>&1 && printf '%s\n' "wget ohne Erfolg, versuche curl ..."
     rm -f "$dest"
     code=$(curl -kfsSL --connect-timeout 10 --max-time 60 -A dmxcsa -o "$dest" -w '%{http_code}' "$url" 2>/dev/null) || true
     [[ $code == 200 && -s $dest ]] || code=000
  fi
  [[ $code == 200 ]] || die "Download fehlgeschlagen (HTTP ${code}): ${url}"
  [[ -s $dest ]] || die "Download ist leer: ${url}"
}

box_token() {
  local stem=${1%.*}
  printf '%s' "${stem##*_}"
}

trim_left() {
  printf '%s' "${1#"${1%%[![:space:]]*}"}"
}

field_value() {
  local value=$1
  value=${value#*:}
  value=$(trim_left "$value")
  value=${value#\"}
  value=${value%%\"*}
  value=${value%$'\r'}
  printf '%s' "$value"
}

load_release() {
  local json=$1 line url name
  [[ -s $json ]] || die "Release-Antwort ist leer."
  command -v tr >/dev/null 2>&1 || die "tr wird benötigt."
  tag=
  release_names=()
  release_urls=()
  ko_names=()
  while IFS= read -r line || [[ -n $line ]]; do
    case $line in
       *'"tag_name"'*)
         if [[ -z $tag ]]; then
            tag=$(field_value "$line")
         fi
           ;;
        *browser_download_url*)
           url=$(field_value "$line")
           name=${url##*/}
           name=${name//%20/ }
           case $name in
              *.ko) ko_names+=("$name") ;;
              *.ipk|*.deb)
                release_names+=("$name")
                release_urls+=("$url")
                ;;
           esac
           ;;
      esac
    done < <(tr ',' '\n' < "$json" | grep -e '"tag_name"' -e browser_download_url)
    [[ -n $tag ]] || die "Release-Antwort enthält keinen Tag."
}

collect_matches() {
  local query_norm=$1 ext=$2
  local i name url token token_norm rank
  match_lines=()
  for i in "${!release_names[@]}"; do
    name=${release_names[$i]}
    url=${release_urls[$i]}
    [[ $name == *.$ext ]] || continue
    token=$(box_token "$name")
    token_norm=$(normalize "$token")
    [[ -n $token_norm ]] || continue
    rank=
    if [[ $token_norm == "$query_norm" ]]; then
       rank=0
    elif [[ $token_norm == "$query_norm"* ]]; then
       rank=1
    elif [[ $token_norm == *"$query_norm"* ]]; then
       rank=2
    elif [[ $query_norm == *kernelmodule* && $query_norm == *"$token_norm"* ]]; then
       rank=3
    else
       continue
    fi
    match_lines+=("${rank}"$'\t'"${name}"$'\t'"${url}")
  done
}

refine_boxname() {
  local _boxname=$1
  if [[ $_boxname == *UHD* ]]; then
     _boxname=${_boxname//UHD/}
  fi
  if [[ $_boxname == *4k* ]]; then
     _boxname=${_boxname// /}
  fi
  if [[ $_boxname == " "* ]]; then
     _boxname=${_boxname#" "}
  fi
  if [[ $_boxname == "one" ]]; then
     _boxname=dreamone
  elif [[ $_boxname == "two" ]]; then
     _boxname=dreamtwo
  fi
  _boxname=${_boxname// /}
  printf '%s' "$_boxname"
}

detect_boxname() {
  local SESSIONID _boxname
  if ! command -v curl >/dev/null 2>&1; then
     # ohne curl: dieselbe Abfrage mit wget (OpenWebif braucht meist keine Session)
     command -v wget >/dev/null 2>&1 || return 1
     _boxname=$(wget -q -T 10 -O - "http://127.0.0.1/web/deviceinfo" 2>/dev/null | sed -n "s|.*<e2devicename>\(.*\)</e2devicename>.*|\1|p" | head -n 1)
     _boxname=$(refine_boxname "$_boxname")
     [[ -n $(normalize "$_boxname") ]] || return 1
     printf '%s' "$_boxname"
     return 0
  fi
  # Dieselben Aufrufe wie in der erprobten Box-Erkennung. pipefail ist dort aus,
  # sonst bricht grep ohne Treffer die Erkennung beim Start ab.
  set +o pipefail
  SESSIONID=`curl -ks -X POST "http://localhost/web/session" | grep -o -E "<e2sessionid>(.*)</e2sessionid>" |sed "s|.*<e2sessionid>\(.*\)</e2sessionid>.*|\\1|"`
  _boxname=`curl -ks -X POST "http://localhost/web/deviceinfo?&sessionid=$SESSIONID" | grep -o -E "<e2devicename>(.*)</e2devicename>" |sed "s|.*<e2devicename>\(.*\)</e2devicename>.*|\\1|"`
  set -o pipefail
  if [[ -n $SESSIONID ]]; then
     printf 'Session-ID: %s\n' "$SESSIONID" >&2
  fi
  _boxname=$(refine_boxname "$_boxname")
  [[ -n $(normalize "$_boxname") ]] || return 1
  printf '%s' "$_boxname"
}

prompt_boxname() {
  local detected=${1-}
  local entered
  while true; do
    if [[ -n $detected ]]; then
       printf 'Erkannter Boxname: \e[97m%s\e[0m\n' "$detected"
       printf '%s\n' "Enter übernimmt ihn, oder einen anderen Boxnamen eingeben."
    fi
    read -r -p "Boxname: " entered || die "Abgebrochen."
    if [[ -z $entered && -n $detected ]]; then
       entered=$detected
    fi
    if [[ -n $(normalize "$entered") ]]; then
       boxname=$entered
       return 0
    fi
    printf '%s\n' "Bitte einen Boxnamen eingeben."
  done
}

# Ohne Rückfragen: Boxname aus Hostname, sonst Webinterface. Installiert wird nur
# bei genau einem exakten Paket UND einem Modul für Box plus laufenden Kernel.
auto_select() {
  local ext=$1 kernel cand q line ko base hits kb
  kernel=$(uname -r)
  local kfull stbm
  kfull=$(sed -n 's/^Linux version \([0-9][0-9.]*\).*/\1/p' /proc/version 2>/dev/null | head -n 1)
  stbm=$(head -n 1 /proc/stb/info/model 2>/dev/null)
  [[ -z $stbm && -r /proc/stb/info/vumodel ]] && stbm="vu$(head -n 1 /proc/stb/info/vumodel)"
  stbm=$(refine_boxname "$stbm")
  for cand in "$(hostname || true)" "$(detect_boxname || true)" "$stbm"; do
    q=$(normalize "$cand")
    [[ -n $q ]] || continue
    collect_matches "$q" "$ext"
    hits=()
    for line in ${match_lines[@]+"${match_lines[@]}"}; do
       [[ $line == 0$'\t'* ]] && hits+=("${line#*$'\t'}")
    done
    [[ ${#hits[@]} -eq 1 ]] || continue
    for ko in ${ko_names[@]+"${ko_names[@]}"}; do
       base=${ko#dmxcsa-}
       base=${base%.ko}
       kb=${base#*-}; kb=${kb%-noneon}   # Kernel aus dem Modulnamen
       if [[ $base == *-"$kernel" && $(normalize "${base%-"$kernel"}") == "$q" ]] || \
          { [[ $(normalize "${base%%-*}") == "$q" ]] && [[ ( -n $kfull && $kb == "$kfull"* ) || $kb == "$kernel".* ]]; }; then
          auto_name=${hits[0]%%$'\t'*}
          auto_url=${hits[0]#*$'\t'}
          printf 'Box %s, Kernel %s: %s\n' "$cand" "$kernel" "$auto_name"
          return 0
       fi
    done
    die "Paket für ${cand} gefunden, aber kein Modul für Kernel ${kernel}. Nichts installiert."
  done
  die "Box nicht eindeutig erkannt. Bitte dmxcsa ohne --auto starten."
}

run_install() {
  if [[ $(id -u) -eq 0 ]]; then
     "$@"
  elif command -v sudo >/dev/null 2>&1; then
     sudo "$@"
  else
     die "Bitte als root starten."
  fi
}

main() {
local forced= ext boxname query_norm json sorted_count
forced=
local auto=
while [[ $# -gt 0 ]]; do
  case $1 in
     --ipk) forced=ipk ;;
     --deb) forced=deb ;;
     --auto) auto=1 ;;
     -h|--help) usage; exit 0 ;;
     *) die "Unbekannte Option: $1 (siehe --help)" ;;
  esac
  shift
done

if [[ -n $forced ]]; then
   ext=$forced
else
   ext=$(detect_ext) || die "Weder opkg noch dpkg gefunden."
fi

local detected=
if [[ -z $auto ]]; then
   detected=$(detect_boxname || true)
   prompt_boxname "$detected"
fi

json=$(mktemp)
trap 'rm -f "$json"' RETURN
printf '%s\n' "Suche im aktuellen Release ..."
http_get "$API_URL" "$json"
load_release "$json"
rm -f "$json"
trap - RETURN

local sorted=() line name url choice n picked=
local -a shown_names=() shown_urls=()
if [[ -n $auto ]]; then
   auto_select "$ext"
   shown_names=("$auto_name")
   shown_urls=("$auto_url")
   picked=1
fi
while [[ -z $picked ]]; do
   query_norm=$(normalize "$boxname")
   collect_matches "$query_norm" "$ext"
   if [[ ${#match_lines[@]} -eq 0 ]]; then
      printf 'Keine .%s-Pakete für "%s" im Release %s.\n' "$ext" "$boxname" "$tag"
      printf '%s\n' "Anderen Boxnamen eingeben."
      prompt_boxname ""
      continue
   fi

  sorted=()
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    sorted+=("$line")
  done < <(printf '%s\n' "${match_lines[@]}" | LC_ALL=C sort)
  sorted_count=${#sorted[@]}

  local manager=opkg
  [[ $ext == deb ]] && manager=dpkg
  printf 'Release %s, %d Treffer (.%s, %s):\n' "$tag" "$sorted_count" "$ext" "$manager"

  shown_names=()
  shown_urls=()
  n=1
  for line in "${sorted[@]}"; do
    name=${line#*$'\t'}
    url=${name#*$'\t'}
    name=${name%%$'\t'*}
    shown_names+=("$name")
    shown_urls+=("$url")
        printf ' %d) %s\n' "$n" "$name"
        n=$((n + 1))
      done
      printf '%s\n' "Statt der Nummer kann ein anderer Boxname eingegeben werden."

    while true; do
       read -r -p "Nummer: " choice || die "Abgebrochen."
       if [[ $choice == [Qq] ]]; then
          printf '%s\n' "Abgebrochen."
          exit 0
       fi
       if [[ $choice =~ ^[0-9]+$ ]]; then
          if (( choice >= 1 && choice <= sorted_count )); then
             picked=$choice
             break
          fi
          printf 'Bitte eine Nummer von 1 bis %d eingeben, oder einen anderen Boxnamen.\n' "$sorted_count"
          continue
       fi
       if [[ -n $(normalize "$choice") ]]; then
          boxname=$choice
          break
       fi
       printf '%s\n' "Bitte eine Nummer oder einen Boxnamen eingeben."
    done
  done

    name=${shown_names[$((picked - 1))]}
    url=${shown_urls[$((picked - 1))]}

    local dest
    workdir=$(mktemp -d "${TMPDIR:-/tmp}/dmxcsa.XXXXXX")
    dest="${workdir}/${name}"

    printf 'Lade %s herunter ...\n' "$name"
    http_get "$url" "$dest"

    # DMXCSA_DRY_RUN=1 lädt das Paket und zeigt den Installationsbefehl, ohne ihn auszuführen.
    if [[ ${DMXCSA_DRY_RUN:-} == 1 ]]; then
       if [[ $ext == ipk ]]; then
          printf 'DRY-RUN: opkg install --force-reinstall %s\n' "$dest"
       else
          printf 'DRY-RUN: dpkg -i %s\n' "$dest"
       fi
       exit 0
    fi

    if [[ $ext == ipk ]]; then
       command -v opkg >/dev/null 2>&1 || die "opkg wurde nicht gefunden."
       printf 'Installiere mit opkg ...\n'
       # Feed Pakete vertragen sich nicht mit dem GitHub Paket: erst jetzt entfernen,
       # nachdem der Download geklappt hat
       local p
       for p in dmxcsa "kernel-module-dmxcsa-$(uname -r)"; do
         if [[ -n $(opkg list-installed "$p") ]]; then run_install opkg remove "$p"; fi
       done
       run_install opkg install --force-reinstall --force-downgrade "$dest"
    else
       command -v dpkg >/dev/null 2>&1 || die "dpkg wurde nicht gefunden."
       printf 'Installiere mit dpkg ...\n'
       run_install dpkg -i "$dest"
    fi
    printf '%s\n' "Fertig."
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
   main "$@"
fi
MS_DATEI_ENDE_3
  mkdir -p "$1/usr/lib/dmxcsa-installer"
  cat > "$1/usr/lib/dmxcsa-installer/feed.sh" <<'MS_DATEI_ENDE_4'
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
MS_DATEI_ENDE_4
  mkdir -p "$1/usr/lib/dmxcsa-installer"
  cat > "$1/usr/lib/dmxcsa-installer/tv.sh" <<'MS_DATEI_ENDE_5'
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
MS_DATEI_ENDE_5
  mkdir -p "$1/etc/init.d"
  cat > "$1/etc/init.d/dmxcsa-updater" <<'MS_DATEI_ENDE_6'
#!/bin/sh
### BEGIN INIT INFO
# Provides:          dmxcsa-updater
# Required-Start:    $network
# Default-Start:     2 3 4 5
# Default-Stop:
# Short-Description: dmxcsa beim Start pruefen und aktuell halten
### END INIT INFO
PID=/var/run/dmxcsa-updater.pid
stop() { [ -f "$PID" ] && kill "$(cat "$PID")" 2>/dev/null; rm -f "$PID"; }
case "$1" in
  start)   # beim Boot: nach 2 Minuten pruefen, ohne cron danach jede Stunde
    stop   # nie zwei Schleifen
    sh -c 'echo $$ > /var/run/dmxcsa-updater.pid
           sleep 120
           /usr/bin/dmxcsa-update --boot
           grep -q "^CRON=loop" /etc/dmxcsa-updater/state 2>/dev/null && exec /usr/bin/dmxcsa-update --loop
           rm -f /var/run/dmxcsa-updater.pid' </dev/null >/dev/null 2>&1 &
    ;;
  loop)    # nur die Stunden-Schleife (nach der Installation, ohne cron)
    stop
    sh -c 'echo $$ > /var/run/dmxcsa-updater.pid
           exec /usr/bin/dmxcsa-update --loop' </dev/null >/dev/null 2>&1 &
    ;;
  stop) stop ;;
esac
exit 0
MS_DATEI_ENDE_6
  mkdir -p "$1/etc/init.d"
  cat > "$1/etc/init.d/dmxcsa-depmod" <<'MS_DATEI_ENDE_7'
#!/bin/sh
# Laeuft beim Start VOR /etc/init.d/dmxcsa (S66): fehlt das Modul im Modulverzeichnis,
# wird das Verzeichnis erneuert, damit modprobe es findet.
[ "$1" = start ] || exit 0
PATH="$PATH:/sbin:/usr/sbin:/bin:/usr/bin"
k=$(uname -r)
[ -f "/lib/modules/$k/extra/dmxcsa.ko" ] || exit 0
grep -q 'dmxcsa\.ko' "/lib/modules/$k/modules.dep" 2>/dev/null && exit 0
echo "$(date) Eintrag fehlt, depmod -a" >> /etc/dmxcsa-boot.log
depmod -a >> /etc/dmxcsa-boot.log 2>&1
exit 0
MS_DATEI_ENDE_7
  mkdir -p "$1/etc/init.d"
  cat > "$1/etc/init.d/dmxcsa-meldung" <<'MS_DATEI_ENDE_8'
#!/bin/sh
# Zeigt EINMAL nach dem Neustart an, ob das Modul laeuft.
[ "$1" = start ] || exit 0
[ -f /etc/dmxcsa-pruefen ] || exit 0
(
  . /usr/lib/dmxcsa-installer/tv.sh
  sleep 60
  if grep -q 'enabled=1' /proc/dmxcsa 2>/dev/null; then
    typ=1; text="dmxcsa ist installiert und läuft.

Mit OK schließen."
    # OSCam Einstellung nur LESEN, nichts aendern
    # 1. Ordner des laufenden OSCam (-c oder --config-dir)
    confs=$(for p in /proc/[0-9]*/cmdline; do
      tr '\0' '\n' < "$p" 2>/dev/null | awk '
        NR == 1 { n = $0; sub(/.*\//, "", n); if (tolower(n) !~ /oscam/) exit }
        want { print; exit }
        $0 == "-c" || $0 == "--config-dir" { want = 1; next }
        /^--config-dir=/ { sub(/^[^=]*=/, ""); print; exit }'
    done | sort -u | while read -r d; do [ -f "${d%/}/oscam.conf" ] && echo "${d%/}/oscam.conf"; done)
    # 2. Sonst im Standardordner samt Unterordnern suchen
    [ -n "$confs" ] || confs=$(find /etc/tuxbox/config/ -follow -name oscam.conf 2>/dev/null)
    anzahl=$(printf '%s\n' "$confs" | grep -c .)
    conf=$confs
    if [ "$anzahl" -gt 1 ]; then
      typ=2; text="dmxcsa läuft.

OSCam Einstellung konnte nicht geprüft werden.

Mit OK schließen."
    elif [ "$anzahl" -eq 0 ]; then
      typ=2; text="dmxcsa läuft.

OSCam wurde nicht gefunden.

Mit OK schließen."
    elif ! awk '{ sub(/\r$/, "") }
                /^[ \t]*\[/ { d = ($0 ~ /^[ \t]*\[dvbapi\]/) }
                d && /^[ \t]*extended_cw_api[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*(#.*)?$/, "", v) }
                END { exit (v == "1") ? 0 : 1 }' "$conf"; then
      typ=2; text="dmxcsa läuft.

In OSCam fehlt noch:
extended_cw_api = 1

Mit OK schließen."
    fi
  else
    typ=3; text="dmxcsa läuft NICHT.

1. Mit OK schließen.
2. Box noch einmal neu starten."
  fi
  i=0
  while [ "$i" -lt 18 ]; do
     if tv "$typ" "$text" 0; then
        [ "$typ" != 3 ] && rm -f /etc/dmxcsa-pruefen
        exit 0
     fi
     i=$((i+1)); sleep 10
  done
) </dev/null >/tmp/dmxcsa-meldung.log 2>&1 &
exit 0
MS_DATEI_ENDE_8
  mkdir -p "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater"
  cat > "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/__init__.py" <<'MS_DATEI_ENDE_9'
# dmxcsa-Updater: Versionsauswahl am Fernseher
MS_DATEI_ENDE_9
  mkdir -p "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater"
  cat > "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py" <<'MS_DATEI_ENDE_10'
# -*- coding: utf-8 -*-
# dmxcsa-Updater: Versionsauswahl und Meldungen am Fernseher, dazu der dmxcsa-Monitor (monitor.py).
# Der Updater (Shell) schreibt /tmp/dmxcsa-wahl.json, dieses Plugin zeigt die Liste
# und schreibt die Antwort nach /tmp/dmxcsa-wahl.antwort. Python 2 und 3.
from __future__ import absolute_import, print_function

import os
import json
import subprocess

from enigma import eTimer
from Plugins.Plugin import PluginDescriptor
from Screens.ChoiceBox import ChoiceBox
from Screens.MessageBox import MessageBox

ANFRAGE = "/tmp/dmxcsa-wahl.json"
GEZEIGT = "/tmp/dmxcsa-wahl.gezeigt"
ANTWORT = "/tmp/dmxcsa-wahl.antwort"
LEBT = "/tmp/dmxcsa-wahl.lebt"
MELDUNG = "/tmp/dmxcsa-meldung.txt"
MELDUNG_ZU = "/tmp/dmxcsa-meldung.zu"
TYPEN = {1: MessageBox.TYPE_INFO, 2: MessageBox.TYPE_WARNING, 3: MessageBox.TYPE_ERROR}


def _s(x):
    """Python 2: Unicode -> UTF-8-Bytes (enigma2 erwartet str), Python 3: unveraendert."""
    if str is bytes and not isinstance(x, str):
        return x.encode("utf-8")
    return x


def _schreibe(pfad, text):
    try:
        tmp = pfad + ".tmp"
        with open(tmp, "w") as f:
            f.write(text)
        os.rename(tmp, pfad)
    except Exception as ex:
        print("[dmxcsa-Updater] Schreiben %s: %s" % (pfad, ex))


class Waechter(object):
    """Prueft alle 3 Sekunden, ob der Updater eine Auswahl anzeigen moechte."""

    def __init__(self, session):
        self.session = session
        self.dialog = None
        self.meldung = None
        self.zu_timer = eTimer()
        self.timer = eTimer()
        try:
            self.timer.callback.append(self.pruefen)
            self.zu_timer.callback.append(self.zeit_um)
        except AttributeError:  # DreamOS / neuere enigma2
            self.timer_conn = self.timer.timeout.connect(self.pruefen)
            self.zu_conn = self.zu_timer.timeout.connect(self.zeit_um)
        self.timer.start(3000, False)
        self.pruefen()

    def pruefen(self):
        _schreibe(LEBT, "1")  # zeigt dem Updater: Plugin laeuft
        self.meldungen()
        if self.dialog is not None or not os.path.exists(ANFRAGE):
            return
        self.meldung_schliessen()
        try:
            with open(ANFRAGE) as f:
                d = json.load(f)
            os.rename(ANFRAGE, GEZEIGT)
        except Exception as ex:
            print("[dmxcsa-Updater] Anfrage defekt: %s" % ex)
            try:
                os.remove(ANFRAGE)
            except Exception:
                pass
            return
        liste = []
        for e in d.get("eintraege", []):
            text = e[0] if not e[1] else "%s   (%s)" % (e[0], e[1])
            liste.append((_s(text), _s(e[2])))
        titel = _s(d.get("titel", "dmxcsa - Version waehlen"))
        try:
            self.dialog = self.session.openWithCallback(self.fertig, ChoiceBox, title=titel, list=liste)
        except TypeError:
            self.dialog = self.session.openWithCallback(self.fertig, ChoiceBox, titel, liste)
        sek = int(d.get("timeout", 60))
        if sek > 0:
            self.zu_timer.start(sek * 1000, True)

    def meldungen(self):
        """Meldungen des Updaters ohne OpenWebif (z. B. DreamOS)."""
        if os.path.exists(MELDUNG_ZU):
            try:
                os.remove(MELDUNG_ZU)
            except Exception:
                pass
            self.meldung_schliessen()
        if self.dialog is not None or self.meldung is not None or not os.path.exists(MELDUNG):
            return
        try:
            with open(MELDUNG) as f:
                kopf = f.readline().split()
                text = f.read().rstrip("\n")
            os.remove(MELDUNG)
            typ = TYPEN.get(int(kopf[0]) if kopf else 1, MessageBox.TYPE_INFO)
            sek = int(kopf[1]) if len(kopf) > 1 else 0
        except Exception as ex:
            print("[dmxcsa-Updater] Meldung defekt: %s" % ex)
            try:
                os.remove(MELDUNG)
            except Exception:
                pass
            return
        if str is not bytes and isinstance(text, bytes):
            text = text.decode("utf-8", "replace")
        try:
            self.meldung = self.session.openWithCallback(self.meldung_weg, MessageBox, text, typ, timeout=sek)
        except Exception as ex:
            self.meldung = None
            print("[dmxcsa-Updater] Meldung anzeigen: %s" % ex)

    def meldung_weg(self, *args):
        self.meldung = None

    def meldung_schliessen(self):
        if self.meldung is not None:
            try:
                self.meldung.close()
            except Exception:
                pass
            self.meldung = None

    def zeit_um(self):
        if self.dialog is not None:
            try:
                self.dialog.close(None)
            except Exception:
                self.fertig(None)

    def fertig(self, wahl):
        self.zu_timer.stop()
        self.dialog = None
        antwort = wahl[1] if wahl else "behalten"
        if not isinstance(antwort, str):
            antwort = antwort.decode("utf-8") if isinstance(antwort, bytes) else str(antwort)
        _schreibe(ANTWORT, antwort)
        print("[dmxcsa-Updater] Auswahl: %s" % antwort)


waechter = None


def sessionstart(reason, session=None, **kwargs):
    global waechter
    if reason == 0 and session is not None and waechter is None:
        waechter = Waechter(session)


def menue(session, **kwargs):
    # Liste jederzeit oeffnen: der Updater sammelt die Versionen und schreibt die Anfrage
    subprocess.Popen("(/usr/bin/dmxcsa-update wahl) </dev/null >/dev/null 2>&1 &", shell=True)


def monitor(session, **kwargs):
    try:
        try:
            from .monitor import DmxcsaMonitor
        except Exception:
            from Plugins.Extensions.DmxcsaUpdater.monitor import DmxcsaMonitor
        session.open(DmxcsaMonitor)
    except Exception:
        import traceback
        fehler = traceback.format_exc()
        print("[dmxcsa-Updater] Monitor: %s" % fehler)
        try:
            with open("/tmp/dmxcsa-monitor.log", "a") as f:
                f.write("MONITOR-START-FEHLER\n%s\n" % fehler)
            from Screens.MessageBox import MessageBox
            session.open(MessageBox, _s("dmxcsa Monitor konnte nicht starten.\n\n%s\n\nDetails: /tmp/dmxcsa-monitor.log" % fehler.strip().splitlines()[-1]),
                         MessageBox.TYPE_ERROR, timeout=20)
        except Exception:
            pass


def Plugins(**kwargs):
    return [
        PluginDescriptor(where=PluginDescriptor.WHERE_SESSIONSTART, fnc=sessionstart),
        PluginDescriptor(name="dmxcsa Monitor", description="Live-Anzeige der Entschluesselung + Updater",
                         where=[PluginDescriptor.WHERE_PLUGINMENU, PluginDescriptor.WHERE_EXTENSIONSMENU], fnc=monitor),
        PluginDescriptor(name="dmxcsa Version", description="dmxcsa-Version waehlen (Downgrade / neueste)",
                         where=PluginDescriptor.WHERE_PLUGINMENU, fnc=menue),
    ]
MS_DATEI_ENDE_10
  mkdir -p "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater"
  cat > "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/layout.py" <<'MS_DATEI_ENDE_11'
# -*- coding: utf-8 -*-
# Layout des dmxcsa-Monitors in 1280x720-Einheiten (FHD = x1.5).
# Wird vom Plugin (Widgets) und beim Bauen (Hintergrundgrafik) gleich benutzt.

PANEL = (40, 40, 1240, 680)

PILL = (980, 60, 240, 40)            # x, y, w, h  Statuspille
BOXINFO = (760, 108, 460, 22)        # Box + Updater-Version (rechtsbuendig)

RING_C = (230, 300)                  # Mittelpunkt
RING_R = 125                         # Radius der Punkte
RING_N = 48                          # Anzahl Punkte
RING_DOT = 15                        # Punktgroesse
PCT = (115, 255, 230, 60)            # grosse Prozentzahl
PKTS = (95, 343, 270, 24)            # x / y Pakete
LIVE = (60, 458, 340, 30)            # Live 2 s

SENDER = (420, 146, 800, 40)
SUBLINE = (420, 186, 800, 26)

CHAIN_Y = 228; CHAIN_W = 165; CHAIN_H = 70; CHAIN_GAP = 40; CHAIN_X = 420
CHAIN_HOT = 1                        # Knoten 1 (dmxcsa) rot hervorgehoben
CHAIN_SUB = ("Tuner", "dmxcsa", "Shadow", "Bild/Ton")

ROWS_X = 420; ROWS_Y = 330; ROWS_DX = 410; ROWS_DY = 56
ROW_TITEL = ("Ohne Schlüssel", "PES fehlerhaft", "Schreibfehler", "Überläufe (Decoder)", "Daten", "Verzögerung")

HIST_Y = 520; HIST_X0 = 70; HIST_X1 = 1220; HIST_N = 30; HIST_H = 38
UPDLINE = (70, 603, 1150, 26)
KEYS_Y = 642
KEYS = ("Schließen", "Version / Update", "Fehlerprotokoll", "Updater-Status")


def chain_x(i):
    return CHAIN_X + i * (CHAIN_W + CHAIN_GAP)


def row_xy(i):
    return ROWS_X + (i % 2) * ROWS_DX, ROWS_Y + (i // 2) * ROWS_DY


def hist_x(i):
    w = (HIST_X1 - HIST_X0) / float(HIST_N)
    return HIST_X0 + i * w, w


def ring_xy(i):
    import math
    t = math.radians(i * 360.0 / RING_N - 90)
    return RING_C[0] + RING_R * math.cos(t), RING_C[1] + RING_R * math.sin(t)
MS_DATEI_ENDE_11
  mkdir -p "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater"
  cat > "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/monitor.py" <<'MS_DATEI_ENDE_12'
# -*- coding: utf-8 -*-
# dmxcsa-Monitor: liest /proc/dmxcsa alle 2 Sekunden und zeigt den Zustand an.
# Python 2 und 3, alle Images (VTI, OpenATV, OpenPLi, Egami, DreamOS).
from __future__ import absolute_import, division, print_function

import os
import re
import time
import base64
import subprocess

PROC = "/proc/dmxcsa"
STATE = "/etc/dmxcsa-updater/state"
UPDATER = "/usr/bin/dmxcsa-update"
UPDLOG = "/etc/dmxcsa-updater/update.log"
MONLOG = "/tmp/dmxcsa-monitor.log"
IMGDIR = "/tmp/dmxcsa-monitor-img"


# ---------------------------------------------------------------- Auslesen (ohne enigma2, testbar)

def _int(m, i=1):
    try:
        return int(m.group(i))
    except Exception:
        return 0


def lese_proc(text=None):
    """/proc/dmxcsa -> dict mit Zaehlern. None, wenn dmxcsa nicht geladen ist."""
    if text is None:
        try:
            with open(PROC) as f:
                text = f.read()
        except Exception:
            return None
    d = {"version": "", "enabled": False, "active": False, "pfad": "", "quelle": "", "ziel": "",
         "scrambled": 0, "descrambled": 0, "no_key": 0, "bytes": 0, "write_errors": 0,
         "pes_ok": 0, "pes_bad": 0, "dropped": 0, "line_kb": "", "delay": "", "delay_ms": "",
         "algo": "", "keys": ""}
    erste = text.split("\n", 1)[0]
    m = re.match(r"\s*dmxcsa\s+([^:]+):", erste)
    if m:
        d["version"] = re.sub(r"\s+", "-", m.group(1).strip())
    d["enabled"] = "enabled=1" in erste
    m = re.search(r"ACTIVE:\s*(.*)$", erste)
    if m:
        d["active"] = True
        d["pfad"] = m.group(1).strip()
        teile = [t.strip() for t in d["pfad"].split("->")]
        d["quelle"] = teile[0] if teile else ""
        d["ziel"] = teile[2] if len(teile) > 2 else ""
    for key in ("scrambled", "descrambled", "no_key", "bytes", "write_errors"):
        m = re.search(r"\b%s=(\d+)" % key, text)
        d[key] = _int(m)
    m = re.search(r"pes starts[^\n]*ok=(\d+)\s+bad=(\d+)", text)
    if m:
        d["pes_ok"], d["pes_bad"] = int(m.group(1)), int(m.group(2))
    m = re.search(r"decoder line:\s*(\d+)\s*KB of\s*(\d+)\s*KB,\s*(\d+)\s*dropped", text)
    if m:
        d["line_kb"] = "%s/%s KB" % (m.group(1), m.group(2))
        d["dropped"] = int(m.group(3))
    m = re.search(r"playback delay:\s*([^\n]+)", text)
    if m:
        d["delay"] = m.group(1).strip()
    m = re.search(r"\n\s*\w+:\s*(\d+)\s*ms\s*\(", text)
    if m:
        d["delay_ms"] = m.group(1)
    m = re.search(r"algo=\d+\s*\(([^)]+)\)", text)
    if m:
        d["algo"] = m.group(1)
    m = re.search(r"keys held:\s*([a-z ]*?)\s{2,}", text)
    if not m:
        m = re.search(r"keys held:\s*([a-z ]+)", text)
    if m:
        d["keys"] = m.group(1).strip()
    return d


PY2 = str is bytes


def txt(x):
    """Text fuer enigma2: Python 2 braucht UTF-8-Bytes (str), Python 3 str."""
    if x is None:
        return ""
    if PY2:
        if isinstance(x, unicode):  # noqa: F821 (nur Python 2)
            return x.encode("utf-8")
        return x if isinstance(x, str) else str(x)
    if isinstance(x, bytes):
        return x.decode("utf-8", "replace")
    return x if isinstance(x, str) else str(x)


def tausender(n):
    return "{:,}".format(int(n)).replace(",", ".")


def prozent(a, b):
    if b <= 0:
        return None
    return 100.0 * a / b


def pct_text(p):
    if p is None:
        return "–"
    if p >= 99.995:
        return "100,00"
    return ("%.2f" % min(p, 99.99)).replace(".", ",")


def groesse(b):
    for e, n in (("GB", 1 << 30), ("MB", 1 << 20), ("KB", 1 << 10)):
        if b >= n:
            return ("%.1f %s" % (b / float(n), e)).replace(".", ",")
    return "%d B" % b


class Auswertung(object):
    """Vergleicht zwei Messungen (2 s) und fuehrt den 60-s-Verlauf."""

    def __init__(self, n=30):
        self.n = n
        self.vorher = None
        self.verlauf = ["-"] * n          # g ok, a Warnung, r Stoerung, - keine Messung
        self.live = None
        self.delta = {}
        self.ereignisse = []

    def neu(self, d, jetzt=None):
        jetzt = jetzt or time.time()
        zust = "-"
        self.live = None
        self.delta = {}
        if d and self.vorher and d.get("version") == self.vorher.get("version"):
            for k in ("scrambled", "descrambled", "no_key", "pes_bad", "write_errors", "dropped", "bytes"):
                self.delta[k] = max(0, d[k] - self.vorher[k])
            if d["active"] and self.delta["scrambled"] > 0:
                self.live = prozent(self.delta["descrambled"], self.delta["scrambled"])
                if self.delta["write_errors"] or self.delta["dropped"]:
                    zust = "r"
                elif self.delta["no_key"] or self.delta["pes_bad"]:
                    zust = "a"
                else:
                    zust = "g"
                if self.live is not None and self.live < 95.0:
                    zust = "r"
            elif d["active"]:
                zust = "g"
            if zust in ("a", "r"):
                t = []
                for k, name in (("no_key", "ohne Schlüssel"), ("pes_bad", "PES fehlerhaft"),
                                ("write_errors", "Schreibfehler"), ("dropped", "Überlauf")):
                    if self.delta.get(k):
                        t.append("+%d %s" % (self.delta[k], name))
                self.ereignis(jetzt, ("STÖRUNG " if zust == "r" else "Warnung ") + ", ".join(t))
        self.vorher = d
        self.verlauf = (self.verlauf + [zust])[-self.n:]
        return zust

    def ereignis(self, jetzt, text):
        zeile = "%s  %s" % (time.strftime("%H:%M:%S", time.localtime(jetzt)), text)
        self.ereignisse = (self.ereignisse + [zeile])[-200:]
        try:
            with open(MONLOG, "a") as f:
                f.write(time.strftime("%Y-%m-%d ", time.localtime(jetzt)) + zeile + "\n")
            if os.path.getsize(MONLOG) > 100000:
                with open(MONLOG) as f:
                    rest = f.readlines()[-300:]
                with open(MONLOG, "w") as f:
                    f.writelines(rest)
        except Exception:
            pass

    def status(self, d):
        """-> (farbe g/a/r/d, text)"""
        if d is None:
            return "d", "NICHT GELADEN"
        if not d["enabled"]:
            return "d", "AUSGESCHALTET"
        if not d["active"]:
            return "d", "NICHT AKTIV"
        letzte = [z for z in self.verlauf[-5:] if z != "-"]
        if "r" in letzte:
            return "r", "STÖRUNG"
        if "a" in letzte:
            return "a", "WARNUNG"
        return "g", "FEHLERFREI"


def updater_info():
    st = {}
    try:
        with open(STATE) as f:
            for z in f:
                if "=" in z:
                    k, v = z.rstrip("\n").split("=", 1)
                    st[k] = v
    except Exception:
        pass
    ver = ""
    try:
        with open(UPDATER) as f:
            for z in f.readlines()[:3]:
                m = re.search(r"dmxcsa-Updater (\d[\d.]*)", z)
                if m:
                    ver = m.group(1)
                    break
    except Exception:
        pass
    return st, ver


def updater_zeile(st, aktiv_version):
    fest = st.get("FEST", "")
    neu = st.get("LATEST", "")
    if fest:
        t = "Auto-Update aus  ·  %s festgehalten" % fest
        if neu and neu != fest:
            t += "  ·  neueste: %s" % neu
        return "a", t
    t = "Auto-Update an"
    if st.get("CHECKED"):
        t += "  ·  zuletzt geprüft %s" % st["CHECKED"][11:16]
    inst = st.get("VERSION", "")
    if inst and aktiv_version and inst != aktiv_version:
        t += "  ·  %s installiert, aktiv nach Neustart" % inst
    return "g", t


def boxname():
    def lies(p):
        try:
            with open(p) as f:
                return f.readline().strip()
        except Exception:
            return ""
    vu = lies("/proc/stb/info/vumodel")
    if vu:
        namen = {"duo4kse": "Duo 4K SE", "duo4k": "Duo 4K", "uno4kse": "Uno 4K SE", "uno4k": "Uno 4K",
                 "ultimo4k": "Ultimo 4K", "solo4k": "Solo 4K", "zero4k": "Zero 4K", "duo2": "Duo²",
                 "solo2": "Solo²", "solose": "Solo SE", "zero": "Zero", "ultimo": "Ultimo", "uno": "Uno"}
        return "VU+ " + namen.get(vu, vu)
    m = lies("/proc/stb/info/model")
    if m in ("one", "two"):
        return "Dreambox " + m.capitalize()
    b = lies("/proc/stb/info/boxtype") or m
    return b or os.uname()[1]


def bilder_bereit():
    """Grafiken aus bilder.py nach /tmp schreiben (einmal pro Start)."""
    try:
        from . import bilder
    except Exception:
        import bilder
    try:
        os.makedirs(IMGDIR)
    except Exception:
        pass
    for n, teile in bilder.BILDER.items():
        p = os.path.join(IMGDIR, n)
        if not os.path.exists(p):
            daten = base64.b64decode("".join(teile) if isinstance(teile, tuple) else teile)
            with open(p + ".tmp", "wb") as f:
                f.write(daten)
            os.rename(p + ".tmp", p)


# ---------------------------------------------------------------- Bildschirm (enigma2)

try:
    from enigma import eTimer, getDesktop, gRGB
    from Screens.Screen import Screen
    from Components.ActionMap import ActionMap
    from Components.Label import Label
    from Components.Pixmap import Pixmap
    from Components.ScrollLabel import ScrollLabel
    E2 = True
except Exception:  # Test ausserhalb von enigma2
    E2 = False

try:
    from . import layout as L
except Exception:
    import layout as L

FARBE = {"g": 0x46d778, "a": 0xf0b428, "r": 0xe11423, "d": 0x2d2d32, "-": 0x2d2d32}
WEISS, GRAU = 0xf5f5f5, 0x96969b


def _k():
    try:
        w = getDesktop(0).size().width()
    except Exception:
        w = 1280
    return (1.5, "fhd") if w >= 1900 else (w / 1280.0, "hd")


def baue_skin():
    k, res = _k()
    s = lambda v: int(round(v * k))
    lbl = ('<widget name="%s" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00%06x" '
           'backgroundColor="#00080809" transparent="1" halign="%s" valign="center" noWrap="1" zPosition="%d" />\n')
    t = '<screen name="DmxcsaMonitor" position="0,0" size="%d,%d" flags="wfNoBorder" backgroundColor="#ff000000">\n' % (s(1280), s(720))
    t += '<ePixmap pixmap="%s/bg_%s.png" position="0,0" size="%d,%d" zPosition="0" alphatest="blend" />\n' % (IMGDIR, res, s(1280), s(720))
    x, y, w, h = L.PILL
    t += '<widget name="pill" position="%d,%d" size="%d,%d" zPosition="1" alphatest="blend" />\n' % (s(x), s(y), s(w), s(h))
    t += lbl % ("pilltext", s(x + 40), s(y), s(w - 50), s(h), s(20), WEISS, "left", 2)
    x, y, w, h = L.BOXINFO
    t += lbl % ("boxinfo", s(x), s(y), s(w), s(h), s(14), GRAU, "right", 2)
    for i in range(L.RING_N):
        px, py = L.ring_xy(i); d = L.RING_DOT
        t += '<widget name="r%d" position="%d,%d" size="%d,%d" zPosition="1" alphatest="blend" />\n' % (i, s(px - d / 2.0), s(py - d / 2.0), s(d), s(d))
    for n, (x, y, w, h), fs, col in (("pct", L.PCT, 44, WEISS), ("pkts", L.PKTS, 15, FARBE["g"]), ("live", L.LIVE, 17, WEISS)):
        t += lbl % (n, s(x), s(y), s(w), s(h), s(fs), col, "center", 2)
    for n, (x, y, w, h), fs, col in (("sender", L.SENDER, 27, WEISS), ("subline", L.SUBLINE, 16, GRAU), ("updline", L.UPDLINE, 15, FARBE["a"])):
        t += lbl % (n, s(x), s(y), s(w), s(h), s(fs), col, "left", 2)
    for i in range(4):
        x = L.chain_x(i)
        t += lbl % ("node%d" % i, s(x + 4), s(L.CHAIN_Y + 8), s(L.CHAIN_W - 8), s(36), s(19), WEISS, "center", 2)
        t += '<widget name="led%d" position="%d,%d" size="%d,%d" zPosition="2" alphatest="blend" />\n' % (i, s(x + L.CHAIN_W - 18), s(L.CHAIN_Y + 8), s(10), s(10))
    for i in range(6):
        x, y = L.row_xy(i)
        t += lbl % ("val%d" % i, s(x + 16), s(y + 16), s(250), s(30), s(23), WEISS, "left", 2)
        t += lbl % ("ext%d" % i, s(x + 200), s(y + 20), s(180), s(24), s(14), GRAU, "right", 2)
    for i in range(L.HIST_N):
        x, w = L.hist_x(i)
        t += ('<widget name="h%d" position="%d,%d" size="%d,%d" font="Regular;10" backgroundColor="#002d2d32" '
              'transparent="0" zPosition="1" />\n') % (i, s(x + 2), s(L.HIST_Y + 70 - L.HIST_H), max(2, s(w - 6)), s(L.HIST_H))
    t += '</screen>'
    return t


if E2:
    def _pix(w, pfad):
        try:
            w.instance.setPixmapFromFile(pfad)
        except Exception:
            try:
                from Tools.LoadPixmap import LoadPixmap
                w.instance.setPixmap(LoadPixmap(pfad))
            except Exception:
                pass

    def _vg(w, rgb):
        try:
            w.instance.setForegroundColor(gRGB(rgb))
            w.instance.invalidate()
        except Exception:
            pass

    def _hg(w, rgb):
        try:
            w.instance.setBackgroundColor(gRGB(rgb))
            w.instance.invalidate()
        except Exception:
            pass

    class DmxcsaText(Screen):
        """Einfaches Textfenster (Fehlerprotokoll / Updater-Status)."""

        def __init__(self, session, titel, text):
            k, res = _k()
            s = lambda v: int(round(v * k))
            self.skin = ('<screen name="DmxcsaText" position="%d,%d" size="%d,%d" flags="wfNoBorder" backgroundColor="#10080809">'
                         '<widget name="titel" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00e11423" backgroundColor="#10080809" transparent="1" />'
                         '<widget name="text" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#00f5f5f5" backgroundColor="#10080809" transparent="1" />'
                         '<widget name="hilfe" position="%d,%d" size="%d,%d" font="Regular;%d" foregroundColor="#0096969b" backgroundColor="#10080809" transparent="1" halign="right" />'
                         '</screen>') % (s(140), s(90), s(1000), s(540),
                                         s(30), s(20), s(900), s(40), s(28),
                                         s(30), s(75), s(940), s(415), s(17),
                                         s(30), s(500), s(940), s(28), s(15))
            Screen.__init__(self, session)
            self["titel"] = Label(txt(titel))
            self["text"] = ScrollLabel(txt(text))
            self["hilfe"] = Label("▲▼ blättern  ·  OK / EXIT schließen")
            self["actions"] = ActionMap(["OkCancelActions", "DirectionActions"], {
                "ok": self.close, "cancel": self.close,
                "up": self["text"].pageUp, "down": self["text"].pageDown,
                "left": self["text"].pageUp, "right": self["text"].pageDown}, -1)

    class DmxcsaMonitor(Screen):
        def __init__(self, session):
            bilder_bereit()
            self.k, self.res = _k()
            self.skin = baue_skin()
            Screen.__init__(self, session)
            self.aw = Auswertung(L.HIST_N)
            self.cache = {}
            for n in ("pill",) + tuple("r%d" % i for i in range(L.RING_N)) + tuple("led%d" % i for i in range(4)):
                self[n] = Pixmap()
            for n in ("pilltext", "boxinfo", "pct", "pkts", "live", "sender", "subline", "updline") + \
                    tuple("node%d" % i for i in range(4)) + tuple("val%d" % i for i in range(6)) + \
                    tuple("ext%d" % i for i in range(6)) + tuple("h%d" % i for i in range(L.HIST_N)):
                self[n] = Label("")
            self["actions"] = ActionMap(["OkCancelActions", "ColorActions"], {
                "ok": self.close, "cancel": self.close, "red": self.close,
                "green": lambda: self.sicher(self.version), "yellow": lambda: self.sicher(self.protokoll), "blue": lambda: self.sicher(self.updater)}, -1)
            self.timer = eTimer()
            try:
                self.timer.callback.append(self.tick_sicher)
            except AttributeError:
                self.timer_conn = self.timer.timeout.connect(self.tick_sicher)
            self.onLayoutFinish.append(self.start)
            self.onClose.append(self.timer.stop)

        def start(self):
            self.sicher(self.tick)
            self.timer.start(2000, False)

        def sicher(self, fn, *a):
            """Fehler im Monitor duerfen enigma2 nie abstuerzen lassen."""
            try:
                return fn(*a)
            except Exception:
                import traceback
                fehler = traceback.format_exc()
                try:
                    with open(MONLOG, "a") as f:
                        f.write("MONITOR-FEHLER %s\n%s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), fehler))
                except Exception:
                    pass
                try:
                    self["subline"].setText(txt("Anzeigefehler – Details: Gelb (Fehlerprotokoll)"))
                except Exception:
                    pass
                if not getattr(self, "gemeldet", False):
                    self.gemeldet = True
                    self.aw.ereignisse.append(txt("MONITOR-FEHLER: " + fehler.strip().splitlines()[-1]))

        def tick_sicher(self):
            self.sicher(self.tick)

        def img(self, w, name):
            if self.cache.get(w) != name:
                self.cache[w] = name
                _pix(self[w], "%s/%s_%s.png" % (IMGDIR, name, self.res))

        def setz(self, w, text):
            text = txt(text)
            if self.cache.get("t" + w) != text:
                self.cache["t" + w] = text
                self[w].setText(text)

        def farbe(self, w, rgb, hg=False):
            key = ("b" if hg else "f") + w
            if self.cache.get(key) != rgb:
                self.cache[key] = rgb
                (_hg if hg else _vg)(self[w], rgb)

        def sender(self):
            try:
                srv = self.session.nav.getCurrentService()
                n = txt(srv and srv.info() and srv.info().getName() or "")
                # Steuerzeichen der Sendernamen (Hervorhebung) entfernen
                for z in ("\xc2\x86", "\xc2\x87") if PY2 else (u"\x86", u"\x87"):
                    n = n.replace(z, "")
                return n.strip()
            except Exception:
                return ""

        def tick(self):
            d = lese_proc()
            self.aw.neu(d)
            fz, ftext = self.aw.status(d)
            st, uver = updater_info()
            self.img("pill", "pill_" + fz)
            self.setz("pilltext", ftext)
            self.farbe("pilltext", FARBE[fz] if fz != "d" else 0xb4b4b8)
            self.setz("boxinfo", "%s  ·  Updater %s" % (boxname(), uver or "?"))
            self.setz("sender", self.sender() or "–")
            if d is None:
                self.setz("subline", "dmxcsa ist nicht geladen  ·  Grün = installieren / Version wählen")
                for i in range(L.RING_N):
                    self.img("r%d" % i, "dot_d")
                self.setz("pct", "–"); self.setz("pkts", ""); self.setz("live", "")
                for i in range(6):
                    self.setz("val%d" % i, "–"); self.setz("ext%d" % i, "")
            else:
                keys = d["keys"].replace("even", "gerade ✔").replace("odd", "ungerade ✔") if d["keys"] else "–"
                self.setz("subline", "dmxcsa %s   ·   %s   ·   Schlüssel: %s" % (d["version"] or "?", d["algo"] or "–", keys))
                p = prozent(d["descrambled"], d["scrambled"])
                ringf = "g" if p is None or p >= 99.9 else ("a" if p >= 98.0 else "r")
                if fz in ("a", "r"):
                    ringf = fz
                an = 0 if p is None else int(round(L.RING_N * p / 100.0))
                if p is not None and p > 0 and an == 0:
                    an = 1
                for i in range(L.RING_N):
                    self.img("r%d" % i, "dot_" + (ringf if i < an else "d"))
                self.setz("pct", pct_text(p))
                self.setz("pkts", "%s / %s" % (tausender(d["descrambled"]), tausender(d["scrambled"])) if d["scrambled"] else "noch keine verschlüsselten Pakete")
                self.farbe("pkts", FARBE[ringf])
                self.setz("live", "LIVE 2 s:  %s %%" % pct_text(self.aw.live) if self.aw.live is not None else "LIVE 2 s:  –")
                dl = self.aw.delta
                werte = [
                    (tausender(d["no_key"]), "+%d" % dl.get("no_key", 0), "a" if d["no_key"] else "g"),
                    (tausender(d["pes_bad"]), "%s ok" % tausender(d["pes_ok"]), "a" if d["pes_bad"] else "g"),
                    (tausender(d["write_errors"]), "+%d" % dl.get("write_errors", 0), "r" if d["write_errors"] else "g"),
                    (tausender(d["dropped"]), d["line_kb"], "r" if d["dropped"] else "g"),
                    (groesse(d["bytes"]), "", None),
                    (("%s ms" % d["delay_ms"]) if d["delay_ms"] else (d["delay"] or "–"),
                     "automatisch" if "auto" in d["delay"] else ("" if not d["delay"] else d["delay"][:20]), None),
                ]
                for i, (v, e, c) in enumerate(werte):
                    self.setz("val%d" % i, v); self.setz("ext%d" % i, e)
                    self.farbe("val%d" % i, FARBE[c] if c else WEISS)
            # Kette
            aktiv = bool(d and d["active"])
            if aktiv:
                knoten = [d["quelle"] or "–", d["algo"] or "CSA", d["ziel"] or "–", "Decoder"]
            else:
                knoten = ["–", "aus" if d is None or not d["enabled"] else "bereit", "–", "Decoder"]
            for i in range(4):
                self.setz("node%d" % i, knoten[i])
                self.img("led%d" % i, "led_" + ((fz if fz != "d" else "g") if aktiv else "d"))
            # Verlauf
            for i, z in enumerate(self.aw.verlauf):
                self.farbe("h%d" % i, FARBE[z], hg=True)
            # Updater
            uf, ut = updater_zeile(st, d and d["version"])
            self.setz("updline", "⟳  " + ut)
            self.farbe("updline", FARBE[uf])

        def version(self):
            self.close()
            subprocess.Popen("(%s wahl) </dev/null >/dev/null 2>&1 &" % UPDATER, shell=True)

        def protokoll(self):
            zeilen = list(self.aw.ereignisse)
            if not zeilen:
                try:
                    with open(MONLOG) as f:
                        zeilen = [z.rstrip("\n") for z in f.readlines()[-60:]]
                except Exception:
                    pass
            text = "\n".join(reversed(zeilen)) if zeilen else \
                "Keine Fehler aufgezeichnet.\n\nDer Monitor schreibt jede Warnung und Störung hierher\n(gespeichert in %s)." % MONLOG
            self.session.open(DmxcsaText, "Fehlerprotokoll (neueste oben)", text)

        def updater(self):
            try:
                out = subprocess.Popen([UPDATER, "--status"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT).communicate()[0]
                if not isinstance(out, str):
                    out = out.decode("utf-8", "replace")
            except Exception as ex:
                out = "Updater nicht gefunden (%s)" % ex
            namen = {"AKTIV": "dmxcsa aktiv", "AKTIV_VERSION": "läuft", "FEST": "festgehalten", "VERSION": "installiert",
                     "LATEST": "neueste auf GitHub", "PREV": "vorher", "CHECKED": "zuletzt geprüft", "CRON": "Prüfung",
                     "SOURCE": "Quelle", "REBOOT": "Neustart nötig", "INSTALLED": "eingerichtet", "ASKED_FOR": "gefragt für",
                     "ANNOUNCED": "gemeldet"}
            z = []
            for zeile in out.splitlines():
                if "=" in zeile:
                    k, v = zeile.split("=", 1)
                    if k in ("AKTIV", "REBOOT"):
                        v = "ja" if v == "1" else ("nein" if v == "0" else v)
                    z.append("%-20s %s" % (namen.get(k, k) + ":", v or "–"))
                else:
                    z.append(zeile)
            try:
                with open(UPDLOG) as f:
                    log = [l.rstrip("\n") for l in f.readlines()[-12:]]
                z += ["", "Letzte Einträge im Protokoll:"] + log
            except Exception:
                pass
            self.session.open(DmxcsaText, "dmxcsa-Updater – Status", "\n".join(z))
MS_DATEI_ENDE_12
  mkdir -p "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater"
  cat > "$1/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/bilder.py" <<'MS_DATEI_ENDE_13'
# -*- coding: utf-8 -*-
# Grafiken des dmxcsa-Monitors (base64, automatisch erzeugt)
BILDER = {
    "bg_fhd.png": (
        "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"
    ),
    "bg_hd.png": (
        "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"
        "AQAQIADARPn/Rsev1rUG2AEAAAAASUVORK5CYII="
    ),
    "dot_a_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAABYAAAAWCAYAAADEtGw7AAADFElEQVR42qWVzWucVRTGn+fc951JYucrZWrBhaAhCYHgQnDvRrRt"
        "NC1kdqXQpfgHZGUpRerGtUipZuFqggvbpB926daVGNuJCooLFVIzX00yue+9j4uZhOZDS8ezvJz3d8/7nHOeCxwTqsMdPmuuzFZ0"
        "b2Zcgh3MXXDHMXgclDWE7z57PZ15eesCqbM+w2tRehEgSWykDmsk73e3Y7063+joCoxXEf8VXK/D1WoIm7cm5/N5+2g072YAwHsh"
        "C4IAJA7IJQYYsLMTfvOe14rnHt6U+iwSOgBWfcGxthw2b09dL51wi7te2O7FDABBEoMPQQiQICifWjI6auh0w1LhzKPLA55IiE//"
        "/t9fT12vnEwXW80si4IZD+p5RDYgAgrlcpo2N7MvK3OPLu6xuFdpa3X6XGHM3e5sZT5GJuRR/f/jit1SKcm1mv798tz6p6ovOErg"
        "T3cnctXgfhjL26tbu4oEHJ4vYpoQWaZON8aJl95d3zASOhXT98qFZOJJLw4DBQDr7cZYLLrSGN1lAH0NFeN5ACL6HR0maGTwEqE5"
        "ADAJhGHWexGkDQuGYD0vgphsrsxWrLU6W4ZY9UHYH6lhKiYQgiCobIinDUngcRv4P4IM0azU/rFF4nFiHAz/kEoIcEYAaKsY/jLW"
        "EGLUw1wKEYrDNw8xl1IG/FJ8c33DAMDRVuDI4bFADFKSIwG7vz8VuyEut1rZnyN5s/6aPrcMyqVktxt2Mm83BnO8YNX5Rofg4sio"
        "GaQwhML+hULifIaPT55f+131BXfAhB7fmloaH08vNTe9F5jYM/xCggRllXKStlvZg+LZxttYBlFD5CCBWIZhDeq8Mb1UKLqLT7oR"
        "PovZwDINHHii9oxN0RmTQtGh243fdC29cPqt77f2PJlP3b5v1J3V6Q+ShB+OjFo1eKHnhRD6RGdELiWSHLG9Hboh6pO7nzeu1ZYR"
        "pEEZhxdDAHEF5FXEP7565VTpRP5SFM4oYipEjQsyI5vO8WdHPNiJ8YvKO41f9wrjs/bg8AOpb2cr7XuT0+07MzPtOxPVY3KP9OIf"
        "40+Ch7dE4QUAAAAASUVORK5CYII="
    ),
    "dot_a_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAACBUlEQVR42n2TPWhUQRSFz7lv3u7Lz7o/kkbEwiY/lWUaIYUWAVMm"
        "RhAkXbBOH2vtLUQCoohkqyhGEAuxsBObmKydJoKNrLtms5u8fTPHYpOYCNlT3ZnhO9w7nAuckFYRHdcbEzltTFT0cXLg+G4ZJoFH"
        "5+NCAklo983olItsIfOYDFLRgD3n7FPq/bPi9NeXACCABEQJRHXWMFsNu+tj9wcTW4oi4iAN8AEwAknOAAKtTngynLQXMfU9BSCH"
        "6qxxrurra2MPyiNuqVHPPCSRtKNuOmkmEqFUie/8/pUMVIib0rIRAOqvxq8WBvmhve+7IdCR/8Y5LaXFoss1G/5Waab2wnqDa9E5"
        "KgTwbBAQGIWuAoi7AEBtTOSa38JWEvNyp6tAwM6GoTgiM6+mizBuP7fToqRipp41+ogAQhAEDUluxLLWfouGVtQXO2FAgMB+NwsN"
        "uzT3oxMCPic5EyDfDxQQBvIWJNbKM5s7dmj3GAb23vvR8lHeTIErJGSrq4gqN2qvG3+yp6XzcSypK8BLUC94kIQgKS2V41yznr0v"
        "H2w9kmA8zCp3qhfzpUJhpTBk874rdFIhBMFIJDnC5Yl227/LDPPnrtXquAfyZFYBoLk+fjt2WPCZrnhhOCI6zvFL5vW8MF17iF4n"
        "JKFTi3H4mwKAvbejF6IkKoUDtAavb27/v0AA8BcPTwPf4BZv1AAAAABJRU5ErkJggg=="
    ),
    "dot_d_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAABYAAAAWCAYAAADEtGw7AAACyUlEQVR42qWVv25URxTGv+/M3AWKGIyMkyYFyoqgxXcxXiGl8BPk"
        "jwKWpoxAFEHiCdy5QMi8AUUUBVHmFimShhCJF8BBXtYbGSVSIgqwBVLCP7HcmXModi9avDYQ7ylnzvndmW/O+S6wTYQQ3Na1PM8n"
        "G43PDi4tLcm7cgGA22AdUKRWq5WVpS6YyRcAjgP2oRlI4iHJNQDXe72nP66vrz8BIAB0R3AIwRVFkWZmWqdEcElEGgBgZjCzfgEJ"
        "kgAI1fQPgIvt9sr3Qyx7A1xB8/zEsnN+0cyQUop91oA0KLT+V0xEvIhDjOXVTuf2uUFOf28YeuzYiWXvs8UYY1RNStKTdIOrVnAh"
        "6Uh6M9MYyzLLamfzfO4aAA0hCACwgjabc1+KuJ9jjCVJv73+O8ZL730tpXSh3V65EkJwBMB6vV7bt2+iIyKfpJR0cMr/E0oSZvqk"
        "15P63bsrDwWA7d078bVzvr5LKACIqqr32f49e/QcBtqBxOlKdOw+aP1n/aoC0wy5mZKk7JpKiqoS4JE8n5+UPJ8/AODQoE85xolh"
        "ZiBxQPXZR5JS5LjALXCqqki3+/F/pD3qz8BYGlcT+TglvyFAkQD8QdLMTMfgKkkD8FfVbjDDLwDH1ddEhCSvv+6KsnxepFQ+EJER"
        "l3pfLknGGF+o8jsAkBCC9K1PFkWcmFnaBbj03jszXF5bu3UvhOBct9u1EIK7efO321NT04ezrDaXUioHPc33UCBmWVaLMd7odH7/"
        "NoQgRVEoh3xZAFiez1313n+TUoKqRhIERgbHrD9R3nuPGNOvZLnQbrefV/sjvrC5ef+nqanpRyRPeu8/AGTYMkmSIkLnvAD2VNWW"
        "79xZOb+xsdEb8uORq1YAbTab02b+DIDPAX4K2EEzE5L/kvzTDDdE4g+rq6t/D9W+fQ62/iDzfH5yZqZ1tNGYbczOzh7aJnfkLV4B"
        "RN5RnqC4qkwAAAAASUVORK5CYII="
    ),
    "dot_d_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAAByklEQVR42pWTsWtUQRDGfzO774lcuIgQBEtTebkDnzY2gn+EhwiC"
        "pDLY2KRPr72VCIJI4DprC7W65gzkMGoZDQipjETueO/tjIUvxxk5xIHtvm9/O9/sCH9UP8AgAXQ6nbzdbi8Bk+FwOGkECnhzkDmn"
        "AL62du2mqqyDXRdhGfgJOnJPL8bjnVfzWgGk3+/rYDCwXq94pBo3RcBsBkBVATCz50dHSxv7+29LwGNjTN1u8TjL8s2yLBPgIqIn"
        "hLquHbA8z++12z/OAre3trZUAHq9qzdUw7uU6kpE4ql25quMMeYpVXd2d3e2FcDdN0TEG9MiI+4e3N3MeAAgnU4nD+HMR9Vwycys"
        "SXShX0TEzI7qWi9rWZ5fdmfZ/a/0F9EBWjHaik6n9THIMf9RIjI10+96cDCciPiOqrq7p39QTVUN+LS3N/raBKZPQWQ22MXEpBpU"
        "RJ4BHoBwePjt88rKhdUsy4uUUtUIZZ4JUsUY87qu3ozHqw9hTxQwQFut/H5dV9sxZlkIMTRmERFRDfp7vul1VcVbMLD5dGdP7naL"
        "uyK6Dn4FWAKZiPDB3V+Ox++fNLrZ355fDE4uKYriont2LoR0PBqNvpxeIIBfOFTKMsuMba0AAAAASUVORK5CYII="
    ),
    "dot_g_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAABYAAAAWCAYAAADEtGw7AAADPElEQVR42qWVT2hcVRTGv++8N28ySXCSaFLBhailfwKlC12J2wzF"
        "KGphZiGUggsXIm5cdLJxCEXSUu3WhUq7cDVvIWhAk+zVhaALkypUMHWjJCH/mpnk3Xfv52IyNaap0vEsL/f+zrnn3wccYVVVo8Nn"
        "k8v14cqdxkhDDfvn3WZ0FIP3QZvVKK2l/tnv3yyMlUfPyzQZcpxF8McAEoZVi6JFEHNbWdb85vS17YYaNs3p8EBwF1pZnHqVffZ+"
        "XCqMA0DIPJR33jEimMSgEb7llr3zlxdOzXwKiQABQgBgB7+U1lI/cas+E5eTz2kcdxvtPNto+7yVhZDlClmuvO2C22x7t97KIT2Z"
        "lPs+qfw8dQMAGmgQ6gTLbk5Tpn5i8dJMcXSwnq3t5JKMpOFfTFIg6ZPHBgrZys5n8+NXLnRZrKoZpaz5ylL9pUK570u3vesQEIP3"
        "5/+BDqCsODKQZOs7b82fuvpRVc2IkHjuq3cS/1T/T1Ff4RnfzgOJCA9lCowjyIft5G52fPa566sGUnq69EpSLh33LdcDFABocj4U"
        "hvrLe4PxG/eKJ9lrAETrVLQXE0i5XJC93AFLFHAmZJ4SrFcwIQt7ngROTC7Xh23yztQQpVHlodOFPZOJkAcAGtJW/Lg5Fqn/AzzC"
        "g88zs/J3S5sg1xgZhN5zDAkWGQBtFcZKf1paSz2BW0wikQw9c8nAYiSBv84+Mb26XyzN0kio94ApyZKYhOb2uwLsWwup22j9YcXY"
        "JIUeek2II+ab7V3k7mMAsCqa9sUL17Yl1uOBxEj6h0+DXDJUiuT8lfkz13/vjPSBJVRZvHQzGR28uLd61xGIQfK/IhWUFx8dKOyt"
        "txaeP1k8t5QuMa2mgd2xqaZVG18c17evZzeTodIFt7kL5T4XSUqGrg91eAQCzOJkuAS3tTsfdvbOL5z9oLXfceLBmQQEkKr8Un+b"
        "hfi9uL8wqsx3Fr0PkDqL3pIYVozgd7K7CuHDR364fTmtpR4SQeooaWJDDU5zOkz8+O6YDZYuCuFFBJ2U1wgBA7EBs9uMbAGZuzF3"
        "+upvIIAAdtXjSM27pyas+b+FdGbYtbeOmcEArHx9Ymbl0N2AQ8P1FyUlrXLHzWHWAAAAAElFTkSuQmCC"
    ),
    "dot_g_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAACFElEQVR42oVTz0tUURg95973Y8YfTUguahFRtNA2LdsELgr7B14Z"
        "BOFOWhtSm6er1JB2LSKEKCJ0F7UYMohWbaJNohEE6aqomHTUN2/evafFjCahdlbfd7mH757znQvsQjKX2J1aaZRopidZmSlvn6VK"
        "DQRu9zsFJILU4NLYAKNgWE7nAFQAbDAw79UonlT7Jp+37oIgRAhMMGfmkfjBT7enbUc4ysDAZQXkPGgIE4egAYqN/FEWhCMDJ5BP"
        "YFxBgsTM87K7+HHsbnS0ezT7VneEBMJApCi5RiGSPu7tuu6/r5cnOHUlFQwBYHDx5nnbXX5bbOZNeAUgiT0gKI97OqPGz/rVV/3T"
        "zwwAeNoRhlbw4n7EFpvWN70HzQ0AYKI0qi01lmwpOOmypidp9idLDCxV+N/sMH1m/XNeIVWBE7jb/b1AQl4A0ck19ZpaKasLrLfl"
        "/xdtVVlhfM28O35vC9IHUwoEwh1EFOBNOfASlhfOTK4aADDAQ5IEqAPHSs6WQkNpFqRMMpfYav/Uy7y2+Tju7QolNSU4CGptB5Lk"
        "JeXxkc6o8WP9TWXxy4NUqSEkphhndXUtrmTl2fBQPORz10qYF2gAEwew5RDFWrbQzP3Q677JXxhP2zttZxUALi3fuobIDqvpzgrq"
        "IrjF0C7KuafV03fut1/TzvZfNwgIYEv3ha/psSDE4WAL9RenJlb+/UAA8Acf9QDBZiCwfAAAAABJRU5ErkJggg=="
    ),
    "dot_r_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAABYAAAAWCAYAAADEtGw7AAAC5ElEQVR42q1VTW8bVRQ9577xxCVSXcfTBlEIJA5QKkUs+BOID0GR"
        "0h2qlCXiB2TFpkJlw5oFQq0Eq2RJN6XrSl2w5EMtcZqUBYXYil27aWLPu4eFP5qatlRuj+ZJo6c7R2/OPfc84BEQEMb3tktz5ebR"
        "0zMC7P9qASAZ31gDAoH4M94pnMyanwB8P0JvR2G2hQO2s2r9L/JXCFeaCmts3GgLMAJ+mIfjpGeBeKtS/fgI8WWRdhoAuhBy9WsC"
        "gRREILHnvt0Fzs/VN77TgIuAHiIWlgOxHreyhQtHGVZ7EO7Lc4Ac1PHB30OANEVLpmFoKV56uV5bGdSI/dXXiUDczBYuzFqyWveY"
        "O2A2pucjeuGEYmZJ4R/Pf5ivb3465OLwZSub/6DE5Me2Ys/BhGMyPRnqVixJGzH/7NXG5jcCAgXwDyymacV/OWJWvS85H9PpJ8AT"
        "EBFq7+2HxVOdm3UjoKlMH5UtLO7JJyEFAOvBvWyhVJzKV4CBhhLOCJQNOjoZyANJID8EABNAUEtdOAXa5MSwrkQKb2yXlsp2u7R0"
        "DOLxgU858XkB5BBAHfOw/6JRcWS75wTmcrPrd39rkWwEjsw/EQQggJBw94Ve+NvOAlHA7ykoQv4MUnhKimTtZOdm3frW8MsB5DNY"
        "AoJUBAnhysgV95Su73q8U4SZxlLqKWVQArKluN91fDvw8bK91bjRhml1mmaE4gTn7ZUthC701eu7tT8HMfEghG5l1UsnLJzb8byH"
        "p8gL9Z+8Yklh1+PVV+q1d9cBLgM+HAhfA8Jr9dpKw/PvK5YUCiAF5eg3V8O4VH+5oNwAZpYUWh5/KoTOGQBaBvwh/x4O6tsz1c9T"
        "wxfTFo53JRxIiNDIUimJIomOx44LX19r1M4P3MX/BP0hchLwjdmFE9M5zjntPUlvOjUjwAxsGrhh0tX9PL8439reGn7LQ3PAx12m"
        "BEZNbJbmyveS4mxPbmmKnZfubOyM1fr4cP0LTLZgYC/yzVYAAAAASUVORK5CYII="
    ),
    "dot_r_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAAB4UlEQVR42o2TT2tTQRTFf/fmvaSxxUrTKtpQaxTErFy6EfwSYgU3"
        "3RXX/QCude9CpCCKSN0J7lyIWxFXYkEarSlSaNNaTEmavpnj4iWaikUPDMzcmXPun7kXhrAMhcFe9XpR1fqEqtXyLxu4wAZnG7ow"
        "AzUr56+lZvNBuiIYx9hLzN7tRz0521p9MfzWcqXrDs/j+mTtbtkKiynQQQSBG4xgONBWfNQbzRZm19Z69MkFg/B5snbvtKeLGzEL"
        "IBnmAw9CMognPUk3QrZ8rtW40deFtclzV8csebOncBCxxIbSOQz1Jjwp7sTs5sxW45nnRl9IMMXc0xFEEFY4kGKU3QYwUS9+qXQ/"
        "lt1rXSka+NFklIAF2BXpJf801hs3GA86XP2/wYCYy4yGbH/KR9rdtpm1nf+D5SF0MfvuM6x3hN6PmMlQ+Ac3ls2jzFZqO43mwOFD"
        "xyxP62gIhbKZS1oykC9DYXar8XJb2eNTnqZCB4KgXEjKVxTqTXlS3IzZ67etxgOB9zsMa1arpUKntHTcC3M9REciIhwomXPMjN0Y"
        "XsViOjf9bWX7Tv6tv3sVoFm5cCs15jN0WTBm0EmwD5n0tNpavd+PJu/t4cHoV1MAm5WLZ0ppOPFjP7andxpf/xwggJ+MweCrqxZY"
        "GQAAAABJRU5ErkJggg=="
    ),
    "led_a_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAACBUlEQVR42n2TPWhUQRSFz7lv3u7Lz7o/kkbEwiY/lWUaIYUWAVMm"
        "RhAkXbBOH2vtLUQCoohkqyhGEAuxsBObmKydJoKNrLtms5u8fTPHYpOYCNlT3ZnhO9w7nAuckFYRHdcbEzltTFT0cXLg+G4ZJoFH"
        "5+NCAklo983olItsIfOYDFLRgD3n7FPq/bPi9NeXACCABEQJRHXWMFsNu+tj9wcTW4oi4iAN8AEwAknOAAKtTngynLQXMfU9BSCH"
        "6qxxrurra2MPyiNuqVHPPCSRtKNuOmkmEqFUie/8/pUMVIib0rIRAOqvxq8WBvmhve+7IdCR/8Y5LaXFoss1G/5Waab2wnqDa9E5"
        "KgTwbBAQGIWuAoi7AEBtTOSa38JWEvNyp6tAwM6GoTgiM6+mizBuP7fToqRipp41+ogAQhAEDUluxLLWfouGVtQXO2FAgMB+NwsN"
        "uzT3oxMCPic5EyDfDxQQBvIWJNbKM5s7dmj3GAb23vvR8lHeTIErJGSrq4gqN2qvG3+yp6XzcSypK8BLUC94kIQgKS2V41yznr0v"
        "H2w9kmA8zCp3qhfzpUJhpTBk874rdFIhBMFIJDnC5Yl227/LDPPnrtXquAfyZFYBoLk+fjt2WPCZrnhhOCI6zvFL5vW8MF17iF4n"
        "JKFTi3H4mwKAvbejF6IkKoUDtAavb27/v0AA8BcPTwPf4BZv1AAAAABJRU5ErkJggg=="
    ),
    "led_a_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAAoAAAAKCAYAAACNMs+9AAABLklEQVR42mWQPS8EURiFz3nvDnaW9RHFKsW3jUqrIVGJUPkrGsmi"
        "UPsfEtEQopBINJKlw0roRTFmzazZuTP3VbAiPN3JOcXJAwDQGgTfvB5N9en5fH8nq351hVoNwh24l8PxsXKft5tluhDZ2HyczdTf"
        "I90hH260BqEqGB5PjHYVzFWxZCqt2AEA/KKgnbpWlHBxePXuWkioquwVS6YSBHk7taqpVQ2aWdrtiW+Q76uC1IvZ3jB2Da/AkdQq"
        "SLBzTwjkDm3Sq0qQJUYBA8U/FAAIkrYgQ8vPIaB13xcq1HZGTjXze4QEGuV47klUQWSylSTuY7DXdJEACZR94wEAcrfJjYNcsA0O"
        "rt/fhpEuta27FCISomVzrTebdmVg7fH0x/Nv4W8n1bHkfHryr/BPA4SNqlMrGgwAAAAASUVORK5CYII="
    ),
    "led_d_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAAByklEQVR42pWTsWtUQRDGfzO774lcuIgQBEtTebkDnzY2gn+EhwiC"
        "pDLY2KRPr72VCIJI4DprC7W65gzkMGoZDQipjETueO/tjIUvxxk5xIHtvm9/O9/sCH9UP8AgAXQ6nbzdbi8Bk+FwOGkECnhzkDmn"
        "AL62du2mqqyDXRdhGfgJOnJPL8bjnVfzWgGk3+/rYDCwXq94pBo3RcBsBkBVATCz50dHSxv7+29LwGNjTN1u8TjL8s2yLBPgIqIn"
        "hLquHbA8z++12z/OAre3trZUAHq9qzdUw7uU6kpE4ql25quMMeYpVXd2d3e2FcDdN0TEG9MiI+4e3N3MeAAgnU4nD+HMR9Vwycys"
        "SXShX0TEzI7qWi9rWZ5fdmfZ/a/0F9EBWjHaik6n9THIMf9RIjI10+96cDCciPiOqrq7p39QTVUN+LS3N/raBKZPQWQ22MXEpBpU"
        "RJ4BHoBwePjt88rKhdUsy4uUUtUIZZ4JUsUY87qu3ozHqw9hTxQwQFut/H5dV9sxZlkIMTRmERFRDfp7vul1VcVbMLD5dGdP7naL"
        "uyK6Dn4FWAKZiPDB3V+Ox++fNLrZ355fDE4uKYriont2LoR0PBqNvpxeIIBfOFTKMsuMba0AAAAASUVORK5CYII="
    ),
    "led_d_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAAoAAAAKCAYAAACNMs+9AAABB0lEQVR42nWQsUrDYBSFz7k3OojiIJR2lEIDDekSXUQQH8ZncHHR"
        "wdn3yAM4OboIEWOmDnZUOoqibf/8/3VIoiL4LfcM5xwuB2iQ9iKOD7ayLNvGDwIAbEVIkmyoygszOwRMSRZmq/Oqqu4BCAEwTfd2"
        "yXCrGvW9902NKEIIH6Q7LsvyTgAYEC5Vo75zbmkt3tcrEW6EoFcAyPH4aFPkbSrCgZl176ApAMxsSWoii8W7klD8A0k6t4pkNite"
        "ARSqSsBcZzCzWkQJYJqm8ZM0ITnz3n+qRuudUVXXmkY7zfPcKwCZz59fer3BDYARiR2ANYDHEOqTqnq4/r3zt0iSbDiZ7I/+Dv4F"
        "qOxnIkdqZc0AAAAASUVORK5CYII="
    ),
    "led_g_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAACFElEQVR42oVTz0tUURg95973Y8YfTUguahFRtNA2LdsELgr7B14Z"
        "BOFOWhtSm6er1JB2LSKEKCJ0F7UYMohWbaJNohEE6aqomHTUN2/evafFjCahdlbfd7mH757znQvsQjKX2J1aaZRopidZmSlvn6VK"
        "DQRu9zsFJILU4NLYAKNgWE7nAFQAbDAw79UonlT7Jp+37oIgRAhMMGfmkfjBT7enbUc4ysDAZQXkPGgIE4egAYqN/FEWhCMDJ5BP"
        "YFxBgsTM87K7+HHsbnS0ezT7VneEBMJApCi5RiGSPu7tuu6/r5cnOHUlFQwBYHDx5nnbXX5bbOZNeAUgiT0gKI97OqPGz/rVV/3T"
        "zwwAeNoRhlbw4n7EFpvWN70HzQ0AYKI0qi01lmwpOOmypidp9idLDCxV+N/sMH1m/XNeIVWBE7jb/b1AQl4A0ck19ZpaKasLrLfl"
        "/xdtVVlhfM28O35vC9IHUwoEwh1EFOBNOfASlhfOTK4aADDAQ5IEqAPHSs6WQkNpFqRMMpfYav/Uy7y2+Tju7QolNSU4CGptB5Lk"
        "JeXxkc6o8WP9TWXxy4NUqSEkphhndXUtrmTl2fBQPORz10qYF2gAEwew5RDFWrbQzP3Q677JXxhP2zttZxUALi3fuobIDqvpzgrq"
        "IrjF0C7KuafV03fut1/TzvZfNwgIYEv3ha/psSDE4WAL9RenJlb+/UAA8Acf9QDBZiCwfAAAAABJRU5ErkJggg=="
    ),
    "led_g_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAAoAAAAKCAYAAACNMs+9AAABNUlEQVR42m2QPUtCYRzFz3mee69mmtBkYwhBKATNQfQyFEFjn6So"
        "KHiwIbSWvkdfIKQagpbIGhrCwA8QVFip1/v2/BtSh+i3Hc4ZDj8AAIxRGLD5vJNb/ajmh9nIb0cYo1Cp2KX77WJqMnUksSwAoqlV"
        "I+yEleu50wcjRhEiXHnan3Yy6tbNpQvRVwBA4Ix7SIK4Z7vhUr18cqdAinLl2J1IF4K3biBRLBJZCdt+qD0nI5pnEJCLryabeg+a"
        "ytNTNowBkoN7AhKwNnA1S47b6WsBNAT/IiBtAkddFmufpGrorEcBotFAJHYyLkE0s7PzLQUBE2sPEz/y3fyYBxIg4WRTLgAwwe45"
        "txIFGF6Vao/xd3fZ9uMbKnRA9CROGmHb36iXqxdDlyOpALD2clBcb+3N/BX+A2Poh8yINAsxAAAAAElFTkSuQmCC"
    ),
    "led_r_fhd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAA8AAAAPCAYAAAA71pVKAAAB4UlEQVR42o2TT2tTQRTFf/fmvaSxxUrTKtpQaxTErFy6EfwSYgU3"
        "3RXX/QCude9CpCCKSN0J7lyIWxFXYkEarSlSaNNaTEmavpnj4iWaikUPDMzcmXPun7kXhrAMhcFe9XpR1fqEqtXyLxu4wAZnG7ow"
        "AzUr56+lZvNBuiIYx9hLzN7tRz0521p9MfzWcqXrDs/j+mTtbtkKiynQQQSBG4xgONBWfNQbzRZm19Z69MkFg/B5snbvtKeLGzEL"
        "IBnmAw9CMognPUk3QrZ8rtW40deFtclzV8csebOncBCxxIbSOQz1Jjwp7sTs5sxW45nnRl9IMMXc0xFEEFY4kGKU3QYwUS9+qXQ/"
        "lt1rXSka+NFklIAF2BXpJf801hs3GA86XP2/wYCYy4yGbH/KR9rdtpm1nf+D5SF0MfvuM6x3hN6PmMlQ+Ac3ls2jzFZqO43mwOFD"
        "xyxP62gIhbKZS1oykC9DYXar8XJb2eNTnqZCB4KgXEjKVxTqTXlS3IzZ67etxgOB9zsMa1arpUKntHTcC3M9REciIhwomXPMjN0Y"
        "XsViOjf9bWX7Tv6tv3sVoFm5cCs15jN0WTBm0EmwD5n0tNpavd+PJu/t4cHoV1MAm5WLZ0ppOPFjP7andxpf/xwggJ+MweCrqxZY"
        "GQAAAABJRU5ErkJggg=="
    ),
    "led_r_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAAoAAAAKCAYAAACNMs+9AAABGElEQVR42nWQsS9DcRzE774/7dA8bUQrFdPzioRY/Aes/iCLxGb2"
        "T5hMNrPEImkMGBpKWKQ0bUrT9vW99ztDFZG47XLD3X0AAAIMX3qbX5vtzC2Xpn6a2QFgBPx1pRa9lKPjmOnNwPG2Va6d3pWjLQJe"
        "gFEAnxdWwpzXRdGs+i4PCQiMiL0GHz7bjjqPl0ZAyrLDolm17dN4LCmB1PXZOE8WnPFIANmqrAdDjRp52OIYAgFO53GyMUZiG9ZP"
        "Rw6iE/6T6HJuxqLuQ49APaARUPLzVmmBRoiNpfZm0wTQk/sj+WGJLk9MugO6HAF4wx5xkhkAhu37q55PdmL4cwp9AoNUqneV7YZv"
        "zbNvzr+BP1Vq0Ws5XP0L/BMRLH3bOX4f4AAAAABJRU5ErkJggg=="
    ),
    "pill_a_fhd.png": (
        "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"
    ),
    "pill_a_hd.png": (
        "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"
        "fBi+l5d6AAAAAElFTkSuQmCC"
    ),
    "pill_d_fhd.png": (
        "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"
    ),
    "pill_d_hd.png": (
        "iVBORw0KGgoAAAANSUhEUgAAAPAAAAAoCAYAAADAOHfQAAAKtElEQVR42u2dTWxTVxqG3++cY187jp1gggmEDJTgJB3RTOkQfke0"
        "iJbpSK1mU7uLrqeLDtJQIaBIIBMFSghiimYxqmDdRW02QyuNIAuIRMuirSpNS0hIExKFn4lDEmLnxr6+954zC+OIaYsSm3YqDefZ"
        "RIoVO5L13vd8f+cjLAKlFMXjcZZKpVwAiMVifO3a5u0A262UameMrWaMmpUCEUGj0TxWSwARlJTqppRylIi+AOSl4eGbnz2qr2Qy"
        "KYlILfR+C8otmUzyeDzuAsD+/YdbhKA3idgbnPP1Pp+fXNeB4zgwTRNKKf0NaTQLiY4IgUAAQghwLpDP55Trut8qJc87jvr41Klj"
        "A9/XXkUCjsWSPJWKu/v27YsIETgiBH87EAh4LctCOj2Ou3fvuOl0mizLomw2S1LKxTwTNJqn2YPBGEMwGFSGYahIJKJWrmzgkchy"
        "GIYB0zQLjuOedRyz8/Tp0+mSBssVMCUSCero6JAHDhyOCyE+CAQCK7PZLIaGBp3BwUE2NTXFLMsCYwxEAGMcRKRdWKNZwH2VUpDS"
        "hVKAlBKGYSAcDstoNCqbmqIiGAzCNM27juO82919LJlIJFhHR4cCoBYUsFKKjh49Sh0dHfLgwcMf+Hz+vURAf3+/8803/+KTk5PE"
        "GIMQAoyxecFq4Wo05Qm59FNKCcdxIKXE0qVL1XPPtbmtra1CKSCfz505efLYu4lEgh09elR9Py7mPyLoknjP1tTU/Nk0Z92rV6/i"
        "q6++5IVCgQzDAGNMi1aj+UmSWkUNcc7h8XgwNzdHt24Ns2x2VtbX18uampptGzdubjh+vPMCANbb24vHCZgSiQTv6OhwDx48fDYY"
        "DP5pcnLS7um5JG7dukU+n++/HFej0fz0YuacQwiBe/fu0fj4v1l9fb1dW1vb3t6+peH48c4LiURC9Pb2qh8coUsZr/37D32wZEl4"
        "7/379+1PP/3Ek81mYRgGigkqjUbzv4AxBsuyEAwG8dprr9t1dXWe6empM6dOnXj30ew0B4p1p46ODvfAgUNvBALVf52dNe2enoti"
        "enqatHg1ml/GjR8eqZFOj7PGxl85VVVV2zdt2nx9796/XI/FYryvr0+RUooA4NChQ7VKeQb8fl/d5cuX1Y0bfayqqkqLV6P5hZ14"
        "bm4Ozz77a7lz507K5fL3ieyWEydOPAAAlkqlGBEp12WdNTWhZQMD/XJgoL9i8RLRfJJLSjn/HkSk27Q0mjKRUqKqqgoDA/1sYKBf"
        "1tSElrku6yQilUqlGAHAe++9t5Yx300pJX3yyT/owYMHJIQoO2FFRHCcYmeW1+uFYRgAANu2YVkWiAher1dnsDWaCnRVW1urXn/9"
        "j4oxpqTMN3d1dQ2LosrZW6FQNf/666+cyclJ4fP5KnJfy7JQV1eHdevWIRJZjmCwGgAhn89jYmICIyO3MDY29oMaskajWTgenpyc"
        "pKGhQXfDht+KBw8KbwHo5LFYwrtkCf7OGNV9/vlnME2TOOdlf4CULl544QXs2PEiGhoaUFVVBcYYOOfw+/2IRCJoalqHmppa3L17"
        "B7Zto9zP0Wie9uO0ZVmIRqNk2+6KlSt3nmNr1hS2+nzeaDo9rqamppjH4ynbGaV0sW3bdmzatBlKKeRyOdi2DaUUlFJwHAeWZaFQ"
        "KKC5uRm7d/8ehmHAdV0dF2s0Zbjw1NQUS6fHlc/nja5ZU9jKALzi8/n57dt3ZKm3GWVkyAqFAp5/fgPWr38OpmnO//5RYZYSWESE"
        "uTkT9fX12LHjxXmBazSaxdeGb9++I30+PwfwCmMMGx3HxcREmsoZRiAi2LaNuro6tLX9BrlcblHiZ4wjl8th9erViEabUSgUtAtr"
        "NIt0YSLCxESaHMcFY9jIAL7u4RGXyhFSKTO2bl0UXq+3rKQXEcF1XUSjUR0HazQoLyNtWRY5jgOAr2NCiCbTzCKTyRLnfNEOLKWE"
        "1+tFJBIpO5YtCbi2thahUAjFf0aj0SymVzqTyZJpZiGEaGJKKaUUKkhcFecYq6urIaUs+xj8pH+v0TzNQn6oWcXwhHb+pMLTwtVo"
        "KocRFUPfcoVERCgUCsjn8xWJsBRD53I5fZOHRlO2cQJERMxxnKFAIIhQKKjKiWU557AsCxMT98E5L7tzi3OObDaLmZkZCCH0t6LR"
        "LDJ3FAoFVSAQhOM4QwxwvxNCwDAMVY4LllLaIyPDFcXPQgiMjo6g3NqzRvO0x7+GYaii6bnfMSnxpRAcy5ZFlCrjYmelFLxeL8bG"
        "xjA0NISqqiq4rrvo7PX09DSuX79edglKo3naL8RbtiyihOCQEl8yAD35fM5dtaqBVTK8z7nAtWuf4969eyiNIP6YIxf7pYvitSwL"
        "V65c0e6r0VRQuVm1qoHl8zkXQA8bGfFey+cLg5HIcgqHw9K27bJcmPNiO2VPzyWMjo7C7/fD4/HMPy1KYhZCwO/3I5PJ4OLFi0in"
        "x1FJ37VG87S6r23bCIfDMhJZTvl8YXBkxHuN9/X1utu3/y4cCAR3FgqWOzo6WvZAA+ccjuNgaGgI2ewsDMOA1+uF1+udT3BlMjO4"
        "ceMGrl69imw2A8MwtHg1Giy+D9pxHGzYsMFdtaqR5fNzfzt37thlUXxRfjQ7O5toaoqyvr4+Ve5Af6lDRCmF/v4bGBy8iVAohGAw"
        "CADI5XKYmZlBoVCAx+OBx+PRca9GU6b7Ll26VDU1Rdns7KzLmPwIAFgymeRdXV3Dtl34MBQKsra2NlnJmF9J7IZhQAiBTCaDsbEx"
        "jI2NYWpqav41XfPVaCorH7W1tclQKMhsu/BhV1fXcDKZ5CwWi0mlFHEuj8zMZCZaWlpZS0urnJubqyjBVIp7hRDzx+hSnVcLV6Op"
        "7FK7lpZW2dLSymZmMhOcyyNKKYrFYpIRkYrH46yrq2taKecdALRly1Z3xYoV6kmyxCUh65lfjebJ5n9XrFihtmzZ6gIgpZx3urq6"
        "puPxOCOiYi90KpVyk8kk7+4+cd40Z8/U1IQ8u3a97ASDQV3q0Wh+4Yvdd+162ampCXlMc/ZMd/eJ88lkkpd2Cc8P46ZSKSQSCfH+"
        "+8f+uXHj5oba2tr2xsZf2en0OJ+enp4vDWk0mp+7z5mQy+VQX1+PV1/9gx0Ohz2ZTOZcd/f7exKJhNizZ4/80eVmvb29KpFIsOPH"
        "Oy+0t29pCIfD7Y2Nja5lWRgfHycAum9Zo/mZhFsqFdm2jdbWZ+VLL+2U4XBYZDKZcydPHnv74ZpR+eia0R9ch3HlyhUAYMePd17Y"
        "uHFzrc/n3/bMM89QdXXQyWRmKJvNklLFJcWlo7V2Zo2mMqctXa9cEm44HFabN29x29vbuRAeZpqzZ06ePLantF704Z5gveBbo/m/"
        "XPD9KLFYkqdScXffvn0RIQJHhOBvBwIBr2VZSKfHcffuHTedTpNlWZTNZqnYnKHdWKN5PMXTazAYVIZhqEgkolaubOCRyHIYhgHT"
        "NAuO4551HLPz9OnT6ZIGH/tAWOjjHl1luH//4RYh6E0i9gbnfL3P5yfXLa5SMU1Tu69Gs0gXDgQCEEKAc4F8Pqdc1/1WKXnecdTH"
        "p04dG/i+9ioW8MOaLsXjcVZKXcdiMb52bfN2gO1WSrUzxlYzRs1lTCNqNE/pPC9ABCWluimlHCWiLwB5aXj45meP6iuZTEoiWtAR"
        "/wP7M9fUlO2p4wAAAABJRU5ErkJggg=="
    ),
    "pill_g_fhd.png": (
        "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"
    ),
    "pill_g_hd.png": (
        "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"
        "pzi6nrIGZmgAAAAASUVORK5CYII="
    ),
    "pill_r_fhd.png": (
        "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"
        "9J8a9RiuL0cAAAAASUVORK5CYII="
    ),
    "pill_r_hd.png": (
        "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"
    ),
}
MS_DATEI_ENDE_13
  mkdir -p "$1/lib/systemd/system"
  cat > "$1/lib/systemd/system/dmxcsa-updater.service" <<'MS_DATEI_ENDE_14'
[Unit]
Description=dmxcsa-Updater: dmxcsa beim Start pruefen und aktuell halten
After=network-online.target enigma2.service

[Service]
Type=oneshot
RemainAfterExit=yes
KillMode=process
ExecStart=/etc/init.d/dmxcsa-updater start
ExecStop=/etc/init.d/dmxcsa-updater stop

[Install]
WantedBy=multi-user.target
MS_DATEI_ENDE_14
}

SUMMEN='f93f27071a14afc45b39a42e977cf08980660e809dafe15f94ac3c5b15549b6a  usr/bin/dmxcsa-update
aec3fe35499705483b1060b89a98acee555e81dd8d8861154c6be18ca1449ddc  usr/bin/dmxcsa
ea52a3c2953b7e911fd0c7179f78dbfa083760f109c04d9df5c6282bb3558241  usr/lib/dmxcsa-installer/dmxcsa-auto
ca7d0300dcd8b7e439282f1d30b92e90224f5167d7dd01434dc76017e35b34d5  usr/lib/dmxcsa-installer/feed.sh
196d001b77fa04ce493c2f7d42061a6e15c53a04aa6141b7e81d3dc0a46f10d0  usr/lib/dmxcsa-installer/tv.sh
ac630b4529f419409f830a1a1d69a272a3177aa6202eb7b63cf172afe3dc9d0f  etc/init.d/dmxcsa-updater
e51a891e4d5a5d8881b654e9c60a9fa5e2f04b8d84d9f02c0350cd26f8c8ad84  etc/init.d/dmxcsa-depmod
f7fcf17478fd4104b872d64561a8c1257e757692b8cf7488ce16e7f937788c31  etc/init.d/dmxcsa-meldung
86f374ac990e9c86bfb7fd1fdd317b7a8f1714a17abf2c5499ce4f1d5a10acbb  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/__init__.py
935a13aa9244700d9a2134576cf16ec2bbc134142a51d55269d8b5d2e415f0af  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py
b77bfd1ea1f1aed3bd26647cbacf40b1ec2a062a846c662b65062d3633c7792b  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/layout.py
7dc948735c38f2e8f1881ff358b8d0accc801c51f0d89318731830f4f2431640  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/monitor.py
a611e3a7be878e95ed8b733616fc8841ed48957edd6bc8955a5e5ab38f754a35  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/bilder.py
fb7632320bb1dca72f3bee1712b06da3aa4f76c7c6509c6ee15f3f3bc451f078  lib/systemd/system/dmxcsa-updater.service'

main() {
  echo ""
  echo "  dmxcsa-Updater $VERSION"
  echo "  ----------------------"
  [ "$(id -u)" = 0 ] || fail "Bitte als root ausfuehren."
  if [ "$1" = remove ] || [ "$1" = --remove ]; then entfernen; exit 0; fi

  if [ -x /usr/bin/ms-dmxcsa-update ]; then
    say "Ms ist installiert - Ms enthaelt den dmxcsa-Updater bereits. Nichts zu tun."
    echo ""; exit 0
  fi
  command -v wget >/dev/null 2>&1 || fail "wget fehlt."

  tmp=$(mktemp -d /tmp/dmxup.XXXXXX) || fail "/tmp ist voll."
  schreibe_dateien "$tmp" || { rm -rf "$tmp"; fail "/tmp ist voll."; }
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s\n' "$SUMMEN" > "$tmp/SHA256SUMS"
    ( cd "$tmp" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ) || { rm -rf "$tmp"; fail "Datei unvollstaendig geladen - bitte erneut ausfuehren."; }
    say "Pruefsummen OK"
  fi

  alte_pakete_weg
  PD=/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater
  GUI_NEU=0
  for pf in plugin.py layout.py monitor.py bilder.py; do
    [ -f "$PD/$pf" ] && cmp -s "$tmp$PD/$pf" "$PD/$pf" || GUI_NEU=1
  done
  rm -rf /tmp/dmxcsa-monitor-img
  for f in $FILES; do
    mkdir -p "$ROOT/$(dirname "$f")"
    cp "$tmp/$f" "$ROOT/$f.neu" && mv -f "$ROOT/$f.neu" "$ROOT/$f"
    case "$f" in *.py|*.service|*/tv.sh) chmod 644 "$ROOT/$f" ;; *) chmod 755 "$ROOT/$f" ;; esac
  done
  rm -f /usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/*.pyc /usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/*.pyo
  rm -rf "$tmp"
  mkdir -p /etc/dmxcsa-updater
  echo "$VERSION" > /etc/dmxcsa-updater/version
  say "Dateien installiert"

  rc_add dmxcsa-depmod 65 S
  if [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload >/dev/null 2>&1
    systemctl enable dmxcsa-updater.service >/dev/null 2>&1 && say "Start beim Booten: systemd"
  else
    rm -f /lib/systemd/system/dmxcsa-updater.service
    rc_add dmxcsa-updater 99 D
  fi
  /usr/bin/dmxcsa-update --setup-cron </dev/null 2>/dev/null | sed 's/^/  /'

  # Ohne cron: Stunden-Schleife sofort starten
  if grep -q '^CRON=loop' /etc/dmxcsa-updater/state 2>/dev/null; then
    /etc/init.d/dmxcsa-updater loop
    say "Stuendliche Pruefung gestartet (ohne cron)"
  fi

  # Erste Pruefung im Hintergrund. Neues Plugin -> GUI einmal neu starten, damit die Versionsliste geht.
  ( trap '' HUP
    if [ "$GUI_NEU" = 1 ]; then
      sleep 2
      if [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
        systemctl restart enigma2
      else
        init 4; sleep 4; init 3
      fi
      i=0; while [ ! -f /tmp/dmxcsa-wahl.lebt ] && [ "$i" -lt 120 ]; do sleep 2; i=$((i+2)); done
      sleep 5
    fi
    /usr/bin/dmxcsa-update --first ) </dev/null >/tmp/dmxcsa-updater.out 2>&1 &
  echo ""
  [ "$GUI_NEU" = 1 ] && say "Die Bedienoberflaeche startet gleich EINMAL neu (ca. 20 s) - fuer Monitor und Versionsauswahl."
  say "Fertig. Die erste Pruefung laeuft, das Ergebnis kommt als Meldung am Fernseher."
  say "Danach prueft der Updater jede Stunde und bei jedem Start."
  say "Status:      dmxcsa-update --status"
  say "Protokoll:   /etc/dmxcsa-updater/update.log"
  say "Monitor:     Menue Erweiterungen -> dmxcsa Monitor (auch blaue Taste)"
  say "Version waehlen: Menue Erweiterungen -> dmxcsa Version  oder  dmxcsa-update wahl"
  say "Entfernen:   sh /tmp/i.sh remove"
  echo ""
}

main "$@"

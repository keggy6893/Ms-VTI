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

VERSION=1.0.14
FILES="usr/bin/dmxcsa-update usr/bin/dmxcsa usr/lib/dmxcsa-installer/dmxcsa-auto usr/lib/dmxcsa-installer/feed.sh usr/lib/dmxcsa-installer/tv.sh etc/init.d/dmxcsa-updater etc/init.d/dmxcsa-depmod etc/init.d/dmxcsa-meldung usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/__init__.py usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py lib/systemd/system/dmxcsa-updater.service"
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
  rm -f /tmp/dmxcsa-wahl.*
  say "Fertig. Das dmxcsa-Modul bleibt installiert und laeuft weiter."
  say "Modul entfernen:  dmxcsa --remove"
  echo ""
}

# Alle Programmdateien (unveraendert, Pruefsummen in SUMMEN)
schreibe_dateien() { # zielverzeichnis
  mkdir -p "$1/usr/bin"
  cat > "$1/usr/bin/dmxcsa-update" <<'MS_DATEI_ENDE_1'
#!/bin/sh
# dmxcsa-Updater 1.0.14: dmxcsa automatisch installieren und aktuell halten (OSCam wird nicht angefasst)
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
# dmxcsa-Updater: zeigt die Versionsauswahl am Fernseher (Skin der Box, ChoiceBox).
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


def Plugins(**kwargs):
    return [
        PluginDescriptor(where=PluginDescriptor.WHERE_SESSIONSTART, fnc=sessionstart),
        PluginDescriptor(name="dmxcsa Version", description="dmxcsa-Version waehlen (Downgrade / neueste)",
                         where=PluginDescriptor.WHERE_PLUGINMENU, fnc=menue),
    ]
MS_DATEI_ENDE_10
  mkdir -p "$1/lib/systemd/system"
  cat > "$1/lib/systemd/system/dmxcsa-updater.service" <<'MS_DATEI_ENDE_11'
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
MS_DATEI_ENDE_11
}

SUMMEN='34908e7c099e1221837cb0ed561d82018974b00c47c2039e7b30678c9fe7402a  usr/bin/dmxcsa-update
aec3fe35499705483b1060b89a98acee555e81dd8d8861154c6be18ca1449ddc  usr/bin/dmxcsa
ea52a3c2953b7e911fd0c7179f78dbfa083760f109c04d9df5c6282bb3558241  usr/lib/dmxcsa-installer/dmxcsa-auto
ca7d0300dcd8b7e439282f1d30b92e90224f5167d7dd01434dc76017e35b34d5  usr/lib/dmxcsa-installer/feed.sh
196d001b77fa04ce493c2f7d42061a6e15c53a04aa6141b7e81d3dc0a46f10d0  usr/lib/dmxcsa-installer/tv.sh
ac630b4529f419409f830a1a1d69a272a3177aa6202eb7b63cf172afe3dc9d0f  etc/init.d/dmxcsa-updater
e51a891e4d5a5d8881b654e9c60a9fa5e2f04b8d84d9f02c0350cd26f8c8ad84  etc/init.d/dmxcsa-depmod
f7fcf17478fd4104b872d64561a8c1257e757692b8cf7488ce16e7f937788c31  etc/init.d/dmxcsa-meldung
86f374ac990e9c86bfb7fd1fdd317b7a8f1714a17abf2c5499ce4f1d5a10acbb  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/__init__.py
5c447c7a310d7863dfb22c5cb8d00bec350b4c6be8e3dd10a2e10dd8b9cacc85  usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py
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
  PLUGIN=/usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py
  if [ -f "$PLUGIN" ] && cmp -s "$tmp$PLUGIN" "$PLUGIN"; then GUI_NEU=0; else GUI_NEU=1; fi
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
  [ "$GUI_NEU" = 1 ] && say "Die Bedienoberflaeche startet gleich EINMAL neu (ca. 20 s) - fuer die Versionsauswahl."
  say "Fertig. Die erste Pruefung laeuft, das Ergebnis kommt als Meldung am Fernseher."
  say "Danach prueft der Updater jede Stunde und bei jedem Start."
  say "Status:      dmxcsa-update --status"
  say "Protokoll:   /etc/dmxcsa-updater/update.log"
  say "Version waehlen: Menue Erweiterungen -> dmxcsa Version  oder  dmxcsa-update wahl"
  say "Entfernen:   sh /tmp/i.sh remove"
  echo ""
}

main "$@"

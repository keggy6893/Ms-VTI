#!/bin/sh
# dmxcsa-Updater - Installation ohne ipk (nur wget noetig)
#
#   Installieren / aktualisieren:
#     wget -O /tmp/i.sh https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/dmxcsa-updater/install.sh && sh /tmp/i.sh
#   Entfernen:
#     wget -O /tmp/i.sh https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/dmxcsa-updater/install.sh && sh /tmp/i.sh remove
#
# Haelt dmxcsa automatisch aktuell (stuendlich + beim Start). OSCam wird nicht angefasst.
# Alles steht in main(): so wird das ganze Skript gelesen, bevor etwas laeuft (wichtig bei "| sh").

VERSION=1.0.4
BASE=${DMXUP_BASE:-https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/dmxcsa-updater}
# Ersatzquelle (anderes Netz), falls einzelne GitHub-Adressen nicht antworten
CDN=${DMXUP_CDN:-https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@main/dmxcsa-updater}
WLOG=/tmp/dmxup-wget.log
FILES="usr/bin/dmxcsa-update usr/bin/dmxcsa usr/lib/dmxcsa-installer/dmxcsa-auto usr/lib/dmxcsa-installer/feed.sh usr/lib/dmxcsa-installer/tv.sh etc/init.d/dmxcsa-updater etc/init.d/dmxcsa-depmod etc/init.d/dmxcsa-meldung"
ROOT=${DMXUP_ROOT:-}

say() { echo "  $*"; }
fail() { echo ""; echo "  FEHLER: $*"; echo ""; exit 1; }

# wget mit Zeitlimit; GNU-wget versucht sonst 20 Mal
wopts() {
  if wget --version 2>/dev/null | grep -q 'GNU Wget'; then echo "-t 1 -T 15"; else echo "-T 15"; fi
}
w1() { # url ziel
  if command -v timeout >/dev/null 2>&1; then
    timeout 40 wget $WOPT -O "$2" "$1" </dev/null >>"$WLOG" 2>&1
  else
    wget $WOPT -O "$2" "$1" </dev/null >>"$WLOG" 2>&1
  fi
}
# Datei laden: GitHub (2 Versuche), dann Ersatzquelle (2 Versuche). 0 = ok
# Hat GitHub einmal nicht geantwortet, kommen alle weiteren Dateien zuerst von der Ersatzquelle.
CDN_ZUERST=0
hole() { # pfad ziel
  if [ "$CDN_ZUERST" = 1 ]; then quellen="$CDN $BASE"; else quellen="$BASE $CDN"; fi
  for q in $quellen; do
    for t in 1 2; do
      : > "$2"
      if w1 "$q/$1" "$2" && [ -s "$2" ]; then
        [ "$q" = "$CDN" ] && QUELLE=Ersatzquelle
        return 0
      fi
      sleep 1
    done
    [ "$q" = "$BASE" ] && CDN_ZUERST=1
  done
  return 1
}
grund() { grep -iE 'error|fehl|failed|timed out|refused|unable|cannot|bad|ERROR' "$WLOG" | tail -n 1 | cut -c1-90; }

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
  rm -f /usr/bin/dmxcsa-update /etc/init.d/dmxcsa-updater /etc/dmxcsa-pruefen
  rm -rf /etc/dmxcsa-updater
  say "Fertig. Das dmxcsa-Modul bleibt installiert und laeuft weiter."
  say "Modul entfernen:  dmxcsa --remove"
  echo ""
}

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
  WOPT=$(wopts); : > "$WLOG"; QUELLE=GitHub
  tmp=$(mktemp -d /tmp/dmxup.XXXXXX) || fail "/tmp ist voll."
  say "Lade Dateien ..."
  if ! hole SHA256SUMS "$tmp/SHA256SUMS"; then
    rm -rf "$tmp"
    if ! nslookup github.com >/dev/null 2>&1 && ! ping -c 1 -W 3 github.com >/dev/null 2>&1; then
      fail "Kein DNS: github.com nicht gefunden. Im Netzwerk-Menue einen Nameserver eintragen."
    fi
    fail "GitHub nicht erreichbar. $(grund)"
  fi
  say "OK  SHA256SUMS"
  for f in $FILES; do
    mkdir -p "$tmp/$(dirname "$f")"
    if hole "$f" "$tmp/$f"; then
      say "OK  $(basename "$f")"
    else
      rm -rf "$tmp"; fail "Download fehlgeschlagen: $(basename "$f"). $(grund)"
    fi
  done
  [ "$QUELLE" = GitHub ] || say "Hinweis: Teile kamen ueber die Ersatzquelle (jsDelivr)."
  if command -v sha256sum >/dev/null 2>&1; then
    ( cd "$tmp" && sha256sum -c SHA256SUMS >/dev/null 2>&1 ) || { rm -rf "$tmp"; fail "Pruefsumme falsch - nichts installiert. Bitte in einigen Minuten erneut versuchen."; }
    say "Pruefsummen OK"
  else
    say "Hinweis: sha256sum fehlt, Pruefsummen nicht geprueft."
  fi

  alte_pakete_weg
  for f in $FILES; do
    mkdir -p "$ROOT/$(dirname "$f")"
    cp "$tmp/$f" "$ROOT/$f.neu" && mv -f "$ROOT/$f.neu" "$ROOT/$f" && chmod 755 "$ROOT/$f"
  done
  chmod 644 "$ROOT/usr/lib/dmxcsa-installer/tv.sh"
  rm -rf "$tmp"
  mkdir -p /etc/dmxcsa-updater
  echo "$VERSION" > /etc/dmxcsa-updater/version
  say "Dateien installiert"

  rc_add dmxcsa-depmod 65 S
  rc_add dmxcsa-updater 99 D
  /usr/bin/dmxcsa-update --setup-cron </dev/null 2>/dev/null | sed 's/^/  /'

  # Ohne cron: Stunden-Schleife sofort starten (erste Schleifen-Pruefung in 1 Stunde)
  if grep -q '^CRON=loop' /etc/dmxcsa-updater/state 2>/dev/null; then
    /etc/init.d/dmxcsa-updater loop
    say "Stuendliche Pruefung gestartet (ohne cron)"
  fi

  # Erste Pruefung im Hintergrund (Ergebnis als Meldung am Fernseher)
  ( trap '' HUP; /usr/bin/dmxcsa-update --first ) </dev/null >/tmp/dmxcsa-updater.out 2>&1 &
  echo ""
  say "Fertig. Die erste Pruefung laeuft, das Ergebnis kommt als Meldung am Fernseher."
  say "Danach prueft der Updater jede Stunde und bei jedem Start."
  say "Status:      dmxcsa-update --status"
  say "Protokoll:   /etc/dmxcsa-updater/update.log"
  say "Entfernen:   sh /tmp/i.sh remove   (vorher install.sh wie oben laden)"
  echo ""
}

main "$@"

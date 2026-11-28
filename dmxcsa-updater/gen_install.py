import hashlib, os, re
SRC=os.environ.get('MS_SRC','/home/claude/dmxup/pkg')
FILES=["usr/bin/dmxcsa-update","usr/bin/dmxcsa","usr/lib/dmxcsa-installer/dmxcsa-auto","usr/lib/dmxcsa-installer/feed.sh",
       "usr/lib/dmxcsa-installer/tv.sh","etc/init.d/dmxcsa-updater","etc/init.d/dmxcsa-depmod","etc/init.d/dmxcsa-meldung",
       "usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/__init__.py",
       "usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/plugin.py",
       "usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/layout.py",
       "usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/monitor.py",
       "usr/lib/enigma2/python/Plugins/Extensions/DmxcsaUpdater/bilder.py",
       "lib/systemd/system/dmxcsa-updater.service"]
old=open('/home/claude/dmxup/install.sh').read()
# Teile aus dem bisherigen install.sh uebernehmen: say/fail, rc_add, rc_del, alte_pakete_weg, entfernen
def block(name):
    i=old.index(name+'() {'); j=old.index('\n}\n',i)+3; return old[i:j]
parts=[block(n) for n in ('rc_add','rc_del','alte_pakete_weg','entfernen')]
emb=[]; sums=[]
for n,f in enumerate(FILES,1):
    data=open(os.path.join(SRC,f),'rb').read()
    assert data.endswith(b'\n'), f
    txt=data.decode('utf-8')
    tag='MS_DATEI_ENDE_%d' % n
    assert tag not in txt
    emb.append('  mkdir -p "$1/%s"\n  cat > "$1/%s" <<\'%s\'\n%s%s\n' % (os.path.dirname(f), f, tag, txt, tag))
    sums.append('%s  %s' % (hashlib.sha256(data).hexdigest(), f))
head='''#!/bin/sh
# dmxcsa-Updater - Installation ohne ipk, alles in EINER Datei (nur wget noetig)
#
#   Installieren / aktualisieren:
#     wget -T 15 -O /tmp/i.sh https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@<stand>/dmxcsa-updater/install.sh && sh /tmp/i.sh
#   Entfernen:
#     sh /tmp/i.sh remove
#
# Haelt dmxcsa automatisch aktuell (stuendlich + beim Start). OSCam wird nicht angefasst.
# Diese Datei ist automatisch erzeugt (gen_install.py) - alle Programmdateien stehen unten in schreibe_dateien().

VERSION=1.0.15
FILES="%s"
ROOT=${DMXUP_ROOT:-}

say() { echo "  $*"; }
fail() { echo ""; echo "  FEHLER: $*"; echo ""; exit 1; }

''' % " ".join(FILES)
body='\n'.join(parts)
schreibe='\n# Alle Programmdateien (unveraendert, Pruefsummen in SUMMEN)\nschreibe_dateien() { # zielverzeichnis\n' + ''.join(emb) + '}\n'
summen="\nSUMMEN='%s'\n" % "\n".join(sums)
main='''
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
    printf '%s\\n' "$SUMMEN" > "$tmp/SHA256SUMS"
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
'''
open(os.environ.get('MS_OUT','/home/claude/dmxup/install-1.0.9.sh'),'w').write(head+body+schreibe+summen+main)
print("ok", len(head+body+schreibe+summen+main), "Bytes")

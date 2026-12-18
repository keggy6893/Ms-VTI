#!/bin/sh
set -e

config=/etc/tuxbox/config/oscam-roland/oscam.conf
launcher=/etc/init.d/softcam.oscam-roland

if [ ! -s "$config" ] || [ ! -x "$launcher" ]; then
    printf '%s\n' 'OSCam-Konfiguration oder Startskript fehlt.' >&2
    exit 1
fi

if grep -Eiq '^[[:space:]]*\[webif\]' "$config"; then
    printf '%s\n' 'Ein WebIF-Abschnitt ist bereits vorhanden. Die Einstellungen wurden beibehalten.'
    exit 0
fi

client=${SSH_CONNECTION%% *}
if ! printf '%s\n' "$client" | awk -F. 'NF == 4 { for (i=1; i<=4; i++) if ($i !~ /^[0-9]+$/ || length($i) > 3 || $i > 255) exit 1; valid=1 } END { if (!valid) exit 1 }'; then
    printf '%s\n' 'Bitte das Skript per IPv4-SSH vom PC aus starten, der das WebIF öffnen soll.' >&2
    exit 1
fi

password=$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')
if [ "${#password}" -ne 24 ]; then
    printf '%s\n' 'Es konnte kein Passwort erzeugt werden.' >&2
    exit 1
fi

printf '\n[webif]\nhttpport = 8888\nhttpuser = oscam\nhttppwd = %s\nhttpallowed = 127.0.0.1,%s\n' "$password" "$client" >> "$config"
printf 'Benutzer: oscam\nPasswort: %s\n' "$password"

if ! "$launcher" restart; then
    printf '%s\n' 'WebIF gespeichert. Der OSCam-Neustart ist fehlgeschlagen.' >&2
    exit 1
fi

printf '%s\n' 'OSCam läuft. WebIF am selben PC über die Box-Adresse auf Port 8888 öffnen.'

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

valid_ipv4() {
    printf '%s\n' "$1" | awk -F. '
        NF == 4 && $1 != 0 && $1 != 127 && $1 < 224 {
            for (i=1; i<=4; i++) {
                if ($i !~ /^[0-9]+$/ || length($i) > 3 || $i > 255) exit 1
            }
            valid=1
        }
        END { if (!valid) exit 1 }
    '
}

client=${1:-${SSH_CONNECTION%% *}}
if ! valid_ipv4 "$client"; then
    printf '%s' 'IPv4-Adresse des PCs eingeben, auf dem der Browser läuft: '
    if ! IFS= read -r client || ! valid_ipv4 "$client"; then
        printf '%s\n' 'Keine gültige IPv4-Adresse eingegeben. Die Konfiguration wurde beibehalten.' >&2
        exit 1
    fi
fi

password=$(dd if=/dev/urandom bs=1 count=12 2>/dev/null | od -v -b | awk '
    {
        for (i=2; i<=NF; i++) {
            byte=$i
            printf "%02x", substr(byte,1,1)*64 + substr(byte,2,1)*8 + substr(byte,3,1)
        }
    }
')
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

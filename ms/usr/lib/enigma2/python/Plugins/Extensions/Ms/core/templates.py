# -*- coding: utf-8 -*-
# Vorlagen fuer Skripte und Konfigurationsdateien.
# Platzhalter: @BIN@ @CONF@ @NAME@ @RUN@ @STATEDIR@ @CTL@ @PLUGIN@ @WDINT@
from __future__ import absolute_import

# ---------------------------------------------------------------------------
# Zentrales Steuerskript (alle Images) inkl. Watchdog
# ---------------------------------------------------------------------------
CTL = r'''#!/bin/sh
# OSCam StreamRelay - Steuerskript
# erzeugt von Ms (OSCam + dmxcsa)
BIN="@BIN@"
CONF="@CONF@"
NAME="@NAME@"
RUN="@RUN@"
PIDFILE="$RUN/$NAME.pid"
WDPIDFILE="$RUN/$NAME.watchdog.pid"
STOPFLAG="$RUN/$NAME.stopped"
WDFLAG="@STATEDIR@/watchdog.enabled"
WDINT=@WDINT@
LOG=/tmp/ms.log

mkdir -p "$RUN"

is_running() {
    [ -f "$PIDFILE" ] || return 1
    P=$(cat "$PIDFILE" 2>/dev/null)
    [ -n "$P" ] && kill -0 "$P" 2>/dev/null
}

wd_running() {
    [ -f "$WDPIDFILE" ] || return 1
    P=$(cat "$WDPIDFILE" 2>/dev/null)
    [ -n "$P" ] && kill -0 "$P" 2>/dev/null
}

start_bin() {
    if is_running; then
        return 0
    fi
    rm -f "$PIDFILE"
    "$BIN" -b -r 2 -c "$CONF" -B "$PIDFILE" >/dev/null 2>&1
    i=0
    while [ $i -lt 20 ]; do
        is_running && return 0
        sleep 0.5 2>/dev/null || sleep 1
        i=$((i+1))
    done
    return 1
}

watchdog_loop() {
    while true; do
        sleep $WDINT
        [ -f "$STOPFLAG" ] && exit 0
        [ -f "$WDFLAG" ] || exit 0
        if ! is_running; then
            echo "$(date '+%Y-%m-%d %H:%M:%S')  Watchdog: $NAME war beendet -> Neustart" >> $LOG
            start_bin
        fi
    done
}

start_wd() {
    [ -f "$WDFLAG" ] || return 0
    wd_running && return 0
    # eigener Prozess (exec) -> keine geerbten Datei-Deskriptoren des Aufrufers
    sh "$0" __watchdog </dev/null >/dev/null 2>&1 &
    echo $! > "$WDPIDFILE"
}

stop_all() {
    touch "$STOPFLAG"
    if wd_running; then
        kill $(cat "$WDPIDFILE") 2>/dev/null
    fi
    rm -f "$WDPIDFILE"
    if is_running; then
        P=$(cat "$PIDFILE")
        kill "$P" 2>/dev/null
        i=0
        while [ $i -lt 10 ] && kill -0 "$P" 2>/dev/null; do
            sleep 0.5 2>/dev/null || sleep 1
            i=$((i+1))
        done
        kill -9 "$P" 2>/dev/null
    fi
    rm -f "$PIDFILE"
}

case "$1" in
    start)
        rm -f "$STOPFLAG"
        if start_bin; then
            start_wd
            echo "$NAME gestartet (PID $(cat $PIDFILE))"
        else
            echo "$NAME konnte nicht gestartet werden"
            exit 1
        fi
        ;;
    stop)
        stop_all
        echo "$NAME gestoppt"
        ;;
    restart|reload)
        stop_all
        sleep 1
        rm -f "$STOPFLAG"
        start_bin && start_wd
        ;;
    status)
        if is_running; then
            echo "$NAME laeuft (PID $(cat $PIDFILE))"
            wd_running && echo "Watchdog aktiv (PID $(cat $WDPIDFILE))" || echo "Watchdog inaktiv"
            exit 0
        fi
        echo "$NAME laeuft nicht"
        exit 3
        ;;
    __watchdog)
        watchdog_loop
        ;;
    version)
        "$BIN" -V 2>/dev/null | grep -i -E "version|relay"
        ;;
    *)
        echo "Benutzung: $0 {start|stop|restart|status|version}"
        exit 1
        ;;
esac
exit 0
'''

# OpenATV / OpenPLi / Egami: /etc/init.d/softcam.<name>
SOFTCAM_OEA = r'''#!/bin/sh
### BEGIN INIT INFO
# Provides:          softcam.@NAME@
# Short-Description: Ms OSCam (OSCam + dmxcsa)
### END INIT INFO
# Softcam-Skript fuer OpenATV / OpenPLi / Egami
case "$1" in
    start|stop|restart|reload|status|version)
        exec "@CTL@" "$1"
        ;;
    *)
        echo "Benutzung: $0 {start|stop|restart|status}"
        exit 1
        ;;
esac
'''

# VTI: /usr/script/<name>_cam.sh (wird vom VTI CamManager erkannt)
VTI_CAM = r'''#!/bin/sh
# VTI Cam-Skript: Ms OSCam (OSCam + dmxcsa)
CAMNAME="Ms OSCam (dmxcsa)"
case "$1" in
    start|stop|restart|status)
        exec "@CTL@" "$1"
        ;;
    *)
        echo "Benutzung: $0 {start|stop|restart|status}"
        ;;
esac
exit 0
'''

# Generisches SysV-Init (VTI-Autostart und DreamOS ohne systemd)
INIT_GENERIC = r'''#!/bin/sh
### BEGIN INIT INFO
# Provides:          @NAME@
# Required-Start:    $network
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: OSCam StreamRelay Autostart
### END INIT INFO
case "$1" in
    start|stop|restart|status) exec "@CTL@" "$1" ;;
    *) echo "Benutzung: $0 {start|stop|restart|status}"; exit 1 ;;
esac
'''

# DreamOS (systemd)
SYSTEMD_UNIT = r'''[Unit]
Description=OSCam StreamRelay (OSCam-Installationsassistent)
After=network.target

[Service]
Type=oneshot
RemainAfterExit=yes
KillMode=process
ExecStart=@CTL@ start
ExecStop=@CTL@ stop

[Install]
WantedBy=multi-user.target
'''

# Skriptverwaltung / ScriptRunner (/usr/script)
SCRIPT_INSTALL = r'''#!/bin/sh
# OSCam StreamRelay - Installation / Neuinstallation
# (OSCam-Installationsassistent, laeuft auch ohne GUI)
PY=$(command -v python3 || command -v python)
exec $PY "@PLUGIN@/core/cli.py" install --auto
'''

SCRIPT_UPDATE = r'''#!/bin/sh
# OSCam StreamRelay - Update, Sicherung und Neustart
PY=$(command -v python3 || command -v python)
exec $PY "@PLUGIN@/core/cli.py" update
'''

# ---------------------------------------------------------------------------
# Konfiguration (nur wenn noch keine vorhanden ist!)
# ---------------------------------------------------------------------------
OSCAM_CONF = '''# oscam.conf - erzeugt von Ms (OSCam + dmxcsa)
[global]
logfile                       = /tmp/oscam.log
maxlogsize                    = 1024
nice                          = -1
clienttimeout                 = 5000
fallbacktimeout               = 2500
waitforcards                  = 1
preferlocalcards              = 1

[streamrelay]
stream_relay_enabled          = 0
stream_relay_port             = @SRPORT@
stream_relay_ctab             = 098C,098D,09C4,09C7,09CD

[dvbapi]
enabled                       = 1
au                            = 1
pmt_mode                      = 0
request_mode                  = 1
delayer                       = 60
user                          = dvbapiau
boxtype                       = dreambox
extended_cw_api               = 1

[webif]
httpport                      = @WEBPORT@
httpallowed                   = 127.0.0.1,192.168.0.0-192.168.255.255,10.0.0.0-10.255.255.255,172.16.0.0-172.31.255.255
httprefresh                   = 10
'''

OSCAM_USER = '''[account]
user                          = dvbapiau
au                            = 1
group                         = 1,2,3,4,5,6,7,8,9
'''

OSCAM_SERVER = '''# oscam.server
# Hier deinen Kartenleser eintragen, z.B. internen Leser:
#
# [reader]
# label                         = sky
# protocol                      = internal
# device                        = /dev/sci0
# caid                          = 098C
# detect                        = cd
# mhz                           = 500
# cardmhz                       = 500
# group                         = 1
# emmcache                      = 1,3,2,0
'''

OSCAM_DVBAPI = '''# oscam.dvbapi
# Prioritaeten, z.B.:
# P: 098C
'''

STREAMRELAY_SECTION = '''
[streamrelay]
stream_relay_enabled          = 1
stream_relay_port             = @SRPORT@
stream_relay_ctab             = 098C,098D,09C4,09C7,09CD
'''


def fill(tpl, **kw):
    for k, v in kw.items():
        tpl = tpl.replace("@%s@" % k.upper(), str(v))
    return tpl

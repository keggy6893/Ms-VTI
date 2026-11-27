#!/bin/sh
########################################
###### Ms VTI  OSCam 11991 + dmxcsa  ###
########################################

CAMNAME="Ms VTI OScam 2 rev: 11991"
BIN=oscam-tj-11991

remove_tmp () {
	rm -rf /tmp/cainfo.* /tmp/camd.* /tmp/sc.* /tmp/*.info* /tmp/*.tmp* /tmp/oscam*
	[ -e /tmp/.oscam ] && rm -rf /tmp/.oscam
	[ -e /tmp/.emu.info ] && rm -rf /tmp/.emu.info
	[ -e /tmp/oscam.mem ] && rm -rf /tmp/oscam.mem
}

case "$1" in
	start)
		echo "[SCRIPT] $1: $CAMNAME"
		remove_tmp
		touch /tmp/.emu.info
		echo "$CAMNAME" > /tmp/.emu.info
		/usr/bin/$BIN -b -r 2 -c /etc/tuxbox/config
	;;
	stop)
		echo "[SCRIPT] $1: $CAMNAME"
		pid=$(pidof $BIN)
		[ -n "$pid" ] && kill $pid
		remove_tmp
	;;
	restart)
		$0 stop
		sleep 2
		$0 start
		exit
	;;
	*)
		$0 stop
		exit 0
	;;
esac

exit 0

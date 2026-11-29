#!/bin/sh
# dmxcsa - kurzer Starter: laedt den aktuellen Installer (frisch) und fuehrt ihn aus.
# Kurzlink: wget -qO- https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI/i.sh | sh
cd /tmp && rm -f dmxcsa_install.sh
if wget -q https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/dmxcsa-updater/install.sh -O dmxcsa_install.sh && [ -s dmxcsa_install.sh ]; then
  :
else
  wget -q https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI/dmxcsa-updater/install.sh -O dmxcsa_install.sh
fi
[ -s dmxcsa_install.sh ] && head -n1 dmxcsa_install.sh | grep -q '^#!' || { echo "Download fehlgeschlagen - Internet/DNS der Box pruefen."; exit 1; }
sh dmxcsa_install.sh "$@"

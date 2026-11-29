#!/bin/sh
# dmxcsa - kurzer Starter: laedt die aktuelle install.sh ueber mehrere CDNs
# (Erreichbarkeit, falls ein Netz gesperrt ist) und fuehrt sie aus.
cd /tmp && rm -f dmxcsa_install.sh
for u in \
  "https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/dmxcsa-updater/install.sh" \
  "https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI/dmxcsa-updater/install.sh" \
  "https://cdn.statically.io/gh/keggy6893/Ms-VTI/main/dmxcsa-updater/install.sh" \
  "https://rawcdn.githack.com/keggy6893/Ms-VTI/main/dmxcsa-updater/install.sh" ; do
  if wget -q "$u" -O dmxcsa_install.sh && [ -s dmxcsa_install.sh ] && head -n 1 dmxcsa_install.sh | grep -q '^#!'; then
    sh dmxcsa_install.sh "$@"
    exit $?
  fi
  rm -f dmxcsa_install.sh
done
echo "Download fehlgeschlagen - Internet/DNS der Box pruefen."
exit 1

# EPGFlow – Programmführer automatisch laden (Testversion 1.5.23)

EPG für Satellit, Kabel, Antenne und IPTV, dazu die Senderlogos in 220x132. Installieren, starten, fertig.

**VTi 15/16** (noch auf keiner echten Box getestet):
```
curl -s https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/epgflow/install.sh | sh
```
**OpenATV und OpenPLi:**
```
wget -qO- https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/epgflow/install.sh | sh
```
Derselbe Befehl holt später auch die neueste Version. Das Skript erkennt das Image selbst und startet die Oberfläche einmal neu.

**Neue Testversion 1.5.28 RC12 (für Tester).** OpenATV und OpenPLi:
```
wget -qO- https://raw.githubusercontent.com/keggy6893/Ms-VTI/main/epgflow/test.sh | sh
```
VTi 15/16:
```
curl -sL https://cdn.jsdelivr.net/gh/keggy6893/Ms-VTI@8325c73d31ec0e81eb0fe6023c14b5a95dd25b21/epgflow/test.sh | sh
```

Die Programmdaten kommen von öffentlichen EPG-Anbietern, die Senderlogos vom Logo-Paket der OE-Alliance (https://github.com/oe-alliance/picons-feed). Beides ist nicht im Paket enthalten.

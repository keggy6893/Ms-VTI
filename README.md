# Ms VTI

OSCam 2 rev 11991 + dmxcsa für alle VU+ Boxen (ARM und MIPS) unter VTI.

**Download ipk:** https://github.com/keggy6893/Ms-VTI/raw/main/release/enigma2-plugin-cams-ms-vti_11991-1_all.ipk

Die ipk `enigma2-plugin-cams-ms-vti_11991-1_all.ipk` erkennt Box, CPU, Kernel und Netzwerk selbst,
lädt die passende OSCam aus dem Ordner `release/` dieses Repos (mit Prüfsumme) oder nimmt die
eingebaute, setzt OSCam als aktive Cam und installiert dmxcsa automatisch.

## Dateien im Ordner release/
- `oscam-arm`  – OSCam 11991 für VU+ 4K (ARM)
- `oscam-mips` – OSCam 11991 für VU+ MIPS (statisch)
- `SHA256SUMS` – Prüfsummen, die Box installiert nur bei passender Summe
- `enigma2-plugin-cams-ms-vti_11991-1_all.ipk`

## Update von OSCam
Im Ordner `release/` `oscam-arm` / `oscam-mips` ersetzen und `SHA256SUMS` neu erzeugen (`sha256sum oscam-arm oscam-mips > SHA256SUMS`).
Wer die ipk neu installiert, bekommt automatisch die neue OSCam.

## Lizenz
OSCam ist GPLv3. Quellcode: https://git.streamboard.tv/common/oscam
dmxcsa: https://github.com/oe-alliance-kernels/dmxcsa-modules

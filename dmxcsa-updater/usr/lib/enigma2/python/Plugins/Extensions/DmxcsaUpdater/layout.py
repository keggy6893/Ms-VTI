# -*- coding: utf-8 -*-
# Layout des dmxcsa-Monitors in 1280x720-Einheiten (FHD = x1.5).
# Wird vom Plugin (Widgets) und beim Bauen (Hintergrundgrafik) gleich benutzt.

PANEL = (40, 40, 1240, 680)

PILL = (980, 60, 240, 40)            # x, y, w, h  Statuspille
BOXINFO = (760, 108, 460, 22)        # Box + Updater-Version (rechtsbuendig)

RING_C = (230, 300)                  # Mittelpunkt
RING_R = 125                         # Radius der Punkte
RING_N = 48                          # Anzahl Punkte
RING_DOT = 15                        # Punktgroesse
PCT = (115, 255, 230, 60)            # grosse Prozentzahl
PKTS = (95, 343, 270, 24)            # x / y Pakete
LIVE = (60, 458, 340, 30)            # Live 2 s

SENDER = (420, 146, 800, 40)
SUBLINE = (420, 186, 800, 26)

CHAIN_Y = 228; CHAIN_W = 165; CHAIN_H = 70; CHAIN_GAP = 40; CHAIN_X = 420
CHAIN_HOT = 1                        # Knoten 1 (dmxcsa) rot hervorgehoben
CHAIN_SUB = ("Tuner", "dmxcsa", "Shadow", "Bild/Ton")

ROWS_X = 420; ROWS_Y = 330; ROWS_DX = 410; ROWS_DY = 56
ROW_TITEL = ("Ohne Schlüssel", "PES fehlerhaft", "Schreibfehler", "Überläufe (Decoder)", "Daten", "Verzögerung")

HIST_Y = 520; HIST_X0 = 70; HIST_X1 = 1220; HIST_N = 30; HIST_H = 38
UPDLINE = (70, 603, 1150, 26)
KEYS_Y = 642
KEYS = ("Schließen", "Version / Update", "Fehlerprotokoll", "Updater-Status")


def chain_x(i):
    return CHAIN_X + i * (CHAIN_W + CHAIN_GAP)


def row_xy(i):
    return ROWS_X + (i % 2) * ROWS_DX, ROWS_Y + (i // 2) * ROWS_DY


def hist_x(i):
    w = (HIST_X1 - HIST_X0) / float(HIST_N)
    return HIST_X0 + i * w, w


def ring_xy(i):
    import math
    t = math.radians(i * 360.0 / RING_N - 90)
    return RING_C[0] + RING_R * math.cos(t), RING_C[1] + RING_R * math.sin(t)

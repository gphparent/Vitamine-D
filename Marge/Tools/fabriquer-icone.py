"""Icône : une page, sa marge, et une note dictée dans la marge.

La page porte des lignes de texte ; un trait vertical délimite la marge, où une
pastille orange — la note — fait face à la ligne surlignée qu'elle commente.

    python Tools/fabriquer-icone.py
"""
import struct
import zlib

SIZE = 1024
SAMPLES = 2
SORTIE = "Marge/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"

FOND_HAUT = (34, 40, 58)
FOND_BAS = (22, 24, 38)
PAGE = (250, 246, 236)
LIGNE = (196, 188, 172)
SURLIGNE = (250, 214, 110)
TRAIT = (214, 120, 110)
NOTE = (226, 110, 48)
BLANC = (255, 252, 246)

PX0, PY0, PX1, PY1, PR = 212.0, 150.0, 812.0, 874.0, 44.0
MARGE_X = 372.0
LIGNES_Y = [270 + i * 76 for i in range(8)]
SURLIGNEE = 3
NX, NY, NR = 292.0, LIGNES_Y[SURLIGNEE], 46.0


def dans_page(x, y):
    if not (PX0 <= x <= PX1 and PY0 <= y <= PY1):
        return False
    cx = min(max(x, PX0 + PR), PX1 - PR)
    cy = min(max(y, PY0 + PR), PY1 - PR)
    return (x - cx) ** 2 + (y - cy) ** 2 <= PR ** 2


def couleur(x, y):
    t = y / SIZE
    c = tuple(FOND_HAUT[i] + (FOND_BAS[i] - FOND_HAUT[i]) * t for i in range(3))
    if not dans_page(x, y):
        return c
    c = PAGE
    for i, ly in enumerate(LIGNES_Y):
        fin = PX1 - (150 if i == len(LIGNES_Y) - 1 else 64)
        if i == SURLIGNEE and MARGE_X + 26 <= x <= fin + 12 and abs(y - ly) <= 30:
            c = SURLIGNE
        if MARGE_X + 40 <= x <= fin and abs(y - ly) <= 9:
            c = LIGNE
    if abs(x - MARGE_X) <= 4 and PY0 + 40 <= y <= PY1 - 40:
        c = TRAIT
    d2 = (x - NX) ** 2 + (y - NY) ** 2
    if d2 <= NR ** 2:
        c = NOTE
        # Un micro stylisé : capsule et pied.
        if abs(x - NX) <= 10 and NY - 24 <= y <= NY + 6:
            c = BLANC
        if abs(x - NX) <= 3 and NY + 6 <= y <= NY + 24:
            c = BLANC
        if abs(y - (NY + 24)) <= 3 and abs(x - NX) <= 13:
            c = BLANC
    return c


def pixel(px, py):
    total = [0.0, 0.0, 0.0]
    for sx in range(SAMPLES):
        for sy in range(SAMPLES):
            c = couleur(px + (sx + 0.5) / SAMPLES, py + (sy + 0.5) / SAMPLES)
            for i in range(3):
                total[i] += c[i]
    n = SAMPLES * SAMPLES
    return bytes(int(round(v / n)) for v in total)


def png(largeur, hauteur, lignes):
    def bloc(type_, donnees):
        return (struct.pack(">I", len(donnees)) + type_ + donnees
                + struct.pack(">I", zlib.crc32(type_ + donnees) & 0xFFFFFFFF))
    brut = b"".join(b"\x00" + ligne for ligne in lignes)
    return (b"\x89PNG\r\n\x1a\n"
            + bloc(b"IHDR", struct.pack(">IIBBBBB", largeur, hauteur, 8, 2, 0, 0, 0))
            + bloc(b"IDAT", zlib.compress(brut, 9))
            + bloc(b"IEND", b""))


if __name__ == "__main__":
    lignes = [b"".join(pixel(x, y) for x in range(SIZE)) for y in range(SIZE)]
    with open(SORTIE, "wb") as f:
        f.write(png(SIZE, SIZE, lignes))
    print("Icône écrite :", SORTIE)

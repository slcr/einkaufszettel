#!/usr/bin/env python3
"""
Baut aus den Referenzfotos (referenz/<name>.jpg) ein nummeriertes Blatt für Codex. Die Nummer ist
die Zelle des Bogens, zu der das Produkt gehört:
  uv run --with pillow python -I design/icons/referenzblatt.py design/icons/referenz \
      design/icons/referenz-01-pilot.jpg 1=milch 2=eier 4=kaese
"""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ordner, ziel = Path(sys.argv[1]), Path(sys.argv[2])
eintraege = [tuple(e.split("=")) for e in sys.argv[3:]]
z, spalten = 560, 4
zeilen = (len(eintraege) + spalten - 1) // spalten
blatt = Image.new("RGB", (spalten * z, zeilen * z), "white")
zeichner = ImageDraw.Draw(blatt)
schrift = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 54)
for i, (nummer, name) in enumerate(eintraege):
    bild = Image.open(ordner / f"{name}.jpg").convert("RGB")
    bild.thumbnail((z - 40, z - 40))
    x, y = (i % spalten) * z, (i // spalten) * z
    blatt.paste(bild, (x + (z - bild.width) // 2, y + (z - bild.height) // 2))
    zeichner.rectangle((x + 8, y + 8, x + 100, y + 76), fill="black")
    zeichner.text((x + 20, y + 12), nummer, fill="white", font=schrift)
blatt.save(ziel, quality=90)
print(blatt.size)

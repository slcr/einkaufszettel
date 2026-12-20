#!/usr/bin/env python3
"""
Schneidet die Icon-Bögen in einzelne Icons und legt sie als Image Sets in den Asset-Katalog:
  uv run --with pillow python -I design/icons/schneiden.py
Welche Artikel auf welchem Bogen liegen, steht in boegen.py. Nutzt flaechen/ausstanzen aus dem
Schulkompass-Repo (prototypes/knete/schneiden.py).
Jedes Icon wird auf seine Fläche zugeschnitten, mittig auf ein Quadrat gesetzt (GROESSE px) und als
Einkaufszettel/Assets.xcassets/Icons/<Katalog-ID>.imageset/<Katalog-ID>.png gespeichert.
Ein einzelnes Bild design/icons/einzeln/<Katalog-ID>.png (durchsichtiger Grund) ersetzt das Icon
vom Bogen, so lässt sich ein Artikel neu machen, ohne den ganzen Bogen zu erzeugen.
Dazu vorschau.png: alle Icons auf dem Kartenweiß und dem Hintergrund der App, je in Rastergröße.
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path.home() / "workspace/schulkompass/prototypes/knete"))
# Mit -I liegt der eigene Ordner nicht im Suchpfad. Hinten anhängen: vorn fände `import schneiden`
# diese Datei statt der aus dem Schulkompass.
sys.path.append(str(Path(__file__).resolve().parent))
import schneiden as s  # noqa: E402
from PIL import Image  # noqa: E402

from boegen import BOEGEN, RASTER  # noqa: E402

DIR = Path(__file__).resolve().parent
ROOT = DIR.parent.parent
ZIEL = ROOT / "Einkaufszettel" / "Assets.xcassets" / "Icons"
KATALOG = ROOT / "Einkaufszettel" / "Resources" / "Katalog.json"
# In der App höchstens ~64 pt groß, mal 3 fürs Display, mit etwas Reserve.
GROESSE = 256

def quadrat(icon):
    """Mittig auf ein Quadrat mit etwas Rand, dann auf GROESSE verkleinern."""
    seite = int(max(icon.size) * 1.06)
    feld = Image.new("RGBA", (seite, seite), (0, 0, 0, 0))
    feld.paste(icon, ((seite - icon.width) // 2, (seite - icon.height) // 2))
    return feld.resize((GROESSE, GROESSE), Image.LANCZOS)


def image_set(name, icon):
    ordner = ZIEL / f"{name}.imageset"
    ordner.mkdir(parents=True, exist_ok=True)
    icon.save(ordner / f"{name}.png", optimize=True)
    (ordner / "Contents.json").write_text(json.dumps({
        "images": [{"filename": f"{name}.png", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2))


def vorschau(icons):
    """Alle Icons in der Größe des Hinzufügen-Rasters (46 pt × 3) auf Weiß und auf dem App-Grund."""
    spalten, zelle, bild = 8, 168, 138
    zeilen = (len(icons) + spalten - 1) // spalten
    blatt = Image.new("RGBA", (spalten * zelle * 2, zeilen * zelle), (255, 255, 255, 255))
    blatt.paste(Image.new("RGBA", (spalten * zelle, zeilen * zelle), (247, 244, 239, 255)), (spalten * zelle, 0))
    for i, icon in enumerate(icons):
        klein = icon.resize((bild, bild), Image.LANCZOS)
        for seite in (0, 1):
            x = (i % spalten + seite * spalten) * zelle + (zelle - bild) // 2
            blatt.alpha_composite(klein, (x, (i // spalten) * zelle + (zelle - bild) // 2))
    blatt.convert("RGB").save(DIR / "vorschau.png")


def main():
    bekannt = {artikel["id"] for artikel in json.loads(KATALOG.read_text())["items"]}
    ZIEL.mkdir(parents=True, exist_ok=True)
    (ZIEL / "Contents.json").write_text(json.dumps({
        "info": {"author": "xcode", "version": 1},
        "properties": {"provides-namespace": True},
    }, indent=2))
    alle = {}
    for bogen_name, zellen in BOEGEN.items():
        datei, namen = f"bogen-{bogen_name}.png", [artikel for artikel, _ in zellen]
        fremd = [name for name in namen if name and name not in bekannt]
        assert not fremd, f"{datei}: nicht im Katalog: {fremd}"
        pfad = DIR / datei
        if not pfad.exists():
            print("fehlt:", datei)
            continue
        spalten, zeilen = RASTER.get(bogen_name, (4, 4))
        assert len(namen) == spalten * zeilen, datei
        bogen = Image.open(pfad).convert("RGBA")
        for name, punkte in zip(namen, s.flaechen(bogen, spalten=spalten, zeilen=zeilen)):
            if name is None:
                # Zelle gilt nicht mehr, siehe boegen.py.
                continue
            if not punkte:
                print(datei, name, "nichts gefunden")
                continue
            icon = quadrat(s.ausstanzen(bogen, punkte))
            image_set(name, icon)
            alle[name] = icon
        print("ok", datei, bogen.size)
    for pfad in sorted((DIR / "einzeln").glob("*.png")):
        assert pfad.stem in bekannt, f"einzeln/{pfad.name}: nicht im Katalog"
        bild = Image.open(pfad).convert("RGBA")
        sichtbar = bild.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
        icon = quadrat(bild.crop(sichtbar))
        image_set(pfad.stem, icon)
        alle[pfad.stem] = icon
        print("ersetzt", pfad.stem)
    if alle:
        vorschau(list(alle.values()))
    print(len(alle), "Icons")


if __name__ == "__main__":
    main()

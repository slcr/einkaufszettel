#!/usr/bin/env python3
"""
Die Icon-Bögen: welcher Katalog-Artikel in welcher Zelle liegt und wie er aussehen soll.
Einzige Quelle für die Reihenfolge, damit Prompt und Zuschnitt nicht auseinanderlaufen:
  python3 design/icons/boegen.py        schreibt prompt-<bogen>.txt für jeden Bogen ohne Prompt
Erzeugt wird ein Bogen dann im Ordner design/icons mit
  codex exec -i bogen-01-pilot.png -s workspace-write - < prompt-<bogen>.txt
(der Pilot-Bogen dient als Stilvorlage; sein eigener Prompt nutzt die Referenzfotos und ist von
Hand geschrieben). Danach schneiden.py laufen lassen.
"""
from pathlib import Path

DIR = Path(__file__).resolve().parent

KOPF = """Use your image generation tool to create ONE image, a sticker sheet of {anzahl} grocery icons, and save it as the file `bogen-{name}.png` in the current directory (PNG with a real transparent background, square, as large as the tool allows). Do not write any code and do not change any other file.

The attached image is an earlier sheet of the same icon set. Match it exactly in rendering style, lighting, camera angle, level of detail and the size of the objects in their cells. Do not repeat its items.

Style: photo-realistic product pictures like the item images in a premium grocery delivery app. Clean studio product photography, soft even light from the top left, natural true colours, crisp edges. Slightly simplified so every icon still reads at 40 px: packaging has a realistic shape and a clear main label, small print (ingredient lists, barcodes, nutrition tables, seals) is left out.
Text on packs: only the words given in quotes below, spelled exactly like that (they are German). Never invent other text. Where a real brand is named, use its real packaging design as closely as you can.
Store-brand items marked [bio] use the same design as the "bio" packs on the attached sheet: light green pack, round dark green "bio" leaf logo, dark green serif product name.
Camera: every icon is ONE single object (or one tight group where stated), all seen from the same three-quarter view, slightly from above and slightly from the left. Products stand upright where the real product stands.
No shadow, no reflection, no ground plane, no background plate, no outline, no sticker border, no glow.
Layout: a clean grid of {spalten} columns and {zeilen} rows. Every icon is centred in its cell and fills about 80 % of it, with clear transparent space around it so each one can be cut out separately. All icons have roughly the same visual size, nothing overlaps, nothing touches the cell borders. Transparent background, no grid lines, no labels, no numbers.

Icons in reading order, row by row, left to right:
"""

# Name des Bogens → (Katalog-ID, Beschreibung) je Zelle, Zeile für Zeile von links nach rechts.
# Beschreibung None: Prompt von Hand (Pilot).
# Katalog-ID None: die Zelle gilt nicht mehr, der Artikel hat sein Bild auf einem späteren Bogen.
BOEGEN = {
    "01-pilot": [
        ("milch", None), ("eier", None), ("bananen", None), ("kaese", None),
        ("brot", None), ("obst", None), ("aufschnitt", None), ("frischkaese", None),
        ("aepfel", None), ("aufbackbroetchen", None), (None, None), ("toilettenpapier", None),
        ("paprika", None), ("joghurt", None), ("quark", None), ("gemuese", None),
    ],
    "02-gemuese": [
        ("gurke", "cucumber: one long dark green cucumber"),
        ("kartoffeln", "potatoes: a small pile of five yellow-skinned potatoes"),
        ("brokkoli", "broccoli: one whole head of broccoli"),
        ("avocado", "avocado: one whole dark green avocado and one half with the stone"),
        ("moehren", "carrots: a bunch of three orange carrots with green tops"),
        ("tomaten", "tomatoes: three red tomatoes on the vine"),
        ("champignons", "mushrooms: a small group of white button mushrooms"),
        ("zucchini", "zucchini: one green zucchini"),
        ("zitronen", "lemons: one whole lemon and one half"),
        ("knoblauch", "garlic: one garlic bulb and two cloves"),
        ("zwiebeln", "onions: two brown onions"),
        ("blumenkohl", "cauliflower: one cauliflower with its green leaves"),
        ("suesskartoffel", "sweet potato: one orange-skinned sweet potato"),
        ("kirschtomaten", "cherry tomatoes: one vine with many small cherry tomatoes"),
        ("kaki", "persimmon: one orange persimmon with its green calyx"),
        ("rote-beete", "beetroot: two beetroots, one cut in half showing the deep red inside"),
    ],
    "03-obst-backwaren": [
        ("kiwi", "kiwi: one whole kiwi and one half"),
        ("kohlrabi", "kohlrabi: one pale green kohlrabi with leaves"),
        ("schalotten", "shallots: three shallots"),
        ("mandarinen", "mandarins: two mandarins, one with a green leaf"),
        ("granatapfel", "pomegranate: one pomegranate with a cut wedge showing the seeds"),
        ("ananas", "pineapple: one whole pineapple"),
        ("petersilie", "parsley: a bunch of fresh curly parsley"),
        ("weintrauben", "grapes: a bunch of green grapes"),
        ("rucola", "rocket: a small heap of fresh rocket leaves"),
        ("spitzpaprika", "pointed peppers: two long red pointed peppers"),
        ("baguette", "baguette: one golden baguette"),
        ("zwieback", "rusks: the orange pack \"Brandt Zwieback\" with golden rusk slices"),
        ("eis", "ice cream: a round family tub of vanilla ice cream with the lid on, a scoop of vanilla ice cream pictured on it, \"Vanille Eis\""),
        ("pizza", "frozen pizza: a flat square pizza box with a picture of a pizza margherita, \"Pizza Margherita\""),
        ("saft", "juice: a 1 litre carton of orange juice with a screw cap and a picture of oranges, \"Orangensaft\" [bio]"),
        ("traubensaft", "grape juice: a glass bottle of dark red grape juice, \"Traubensaft\""),
    ],
    "04-kuehlregal": [
        ("butter", "butter: a 250 g block of butter in a paper wrapper, \"Butter\" [bio]"),
        ("griechischer-joghurt", "Greek yoghurt: a large white 1 kg bucket tub with a blue lid and a blue Greek key pattern, \"Joghurt griechischer Art\""),
        ("koerniger-frischkaese", "cottage cheese: a round white cup with a light blue lid, \"Milsani Körniger Frischkäse\""),
        ("nachtisch", "dessert: a clear cup of chocolate pudding with a layer of whipped cream on top"),
        ("sahne", "cream: a small 200 g cup of whipping cream with a foil lid, white with red and blue, \"Milsani Schlagsahne\""),
        ("schmand", "sour cream: a 200 g cup, white with a green lid, \"Milsani Schmand\""),
        ("magerquark", "low-fat quark: a small square 250 g tub, \"Speisequark Magerstufe\" [bio]"),
        ("buttermilch", "buttermilk: a tall 500 g cup with a foil lid, white and light blue, \"Milsani Buttermilch\""),
        ("hefe", "yeast: one small cube of fresh yeast in a paper wrapper, \"Hefe\""),
        ("skyr", "skyr: a 450 g cup, white with an icy blue Nordic design, \"Skyr Natur\""),
        ("feta", "feta: a block of white feta cheese in a clear pack with a blue and white label, \"Feta\""),
        ("mozzarella", "mozzarella: a soft bag with a white mozzarella ball, green white and red label, \"Mozzarella\""),
        ("kraeuterquark", "herb quark: a round cup with green herbs pictured on the lid, \"Kräuterquark\""),
        ("babybel", "Mini Babybel: the red net bag with the small round red wax cheeses, \"Mini Babybel\""),
        ("gnocchi", "gnocchi: a clear pack of fresh potato gnocchi with a yellow and green label, \"Gnocchi\""),
        ("tofu", "tofu: a white block of natural tofu in a clear pack with a green label, \"Tofu Natur\" [bio]"),
    ],
    "05-fruehstueck": [
        ("haferflocken", "rolled oats: a 500 g paper bag, \"Haferflocken zart\" [bio]"),
        ("marmelade", "jam: the \"Schwartau Samt\" jar of smooth strawberry jam with a red lid"),
        ("honig", "honey: a glass jar of golden honey with a golden lid, \"Honig\""),
        ("nutella", "Nutella: the Nutella jar with the white lid"),
        ("muesli", "muesli: a bag of crunchy muesli with a clear window, \"Knusper Müsli\" [bio]"),
        ("schmelzflocken", "the dark blue box \"Kölln Schmelzflocken\""),
        ("crunchy-nut", "the cereal box \"Kellogg's Crunchy Nut\""),
        ("mandelmus", "almond butter: a glass jar of light brown almond butter with almonds on the label, \"Mandelmus\""),
        ("corn-flakes", "corn flakes: a cereal box with a bowl of golden corn flakes pictured, \"Corn Flakes\""),
        ("apfelmark", "apple purée: a glass jar with a green lid and apples on the label, \"Apfelmark\" [bio]"),
        ("kakao", "cocoa: a yellow canister of cocoa drink powder with a cup of cocoa pictured, \"Kakao\""),
        ("ovomaltine", "the \"Ovomaltine Crunchy Cream\" spread jar with the orange lid and orange label"),
        ("kindermuesli", "kids muesli: a colourful cereal box with a friendly cartoon animal, \"Kinder Müsli\""),
        ("granola", "granola: a stand-up pouch with a clear window showing crunchy granola clusters, \"Granola\""),
        ("ahornsirup", "maple syrup: a glass bottle of amber maple syrup with a red maple leaf on the label, \"Ahornsirup\""),
        ("tofuhack", "tofu mince: a flat tray pack with a clear window showing crumbled tofu mince, green label, \"Tofu Hack\""),
    ],
    "06-vorrat": [
        ("nudeln", "pasta: a 500 g clear bag of spaghetti with a blue label, \"Spaghetti\""),
        ("mehl", "flour: a 1 kg paper bag, white with golden wheat ears, \"Weizenmehl\""),
        ("zucker", "sugar: a 1 kg paper bag, white and blue, \"Zucker\""),
        ("mayonnaise", "mayonnaise: a white squeeze bottle with a blue and yellow label, \"Mayonnaise\""),
        (None, "tomato sauce: a tall glass jar of red passata with tomatoes on the label, \"Passata\""),
        ("salz", "salt: a blue and white cardboard box of table salt, \"Salz\""),
        ("ketchup", "ketchup: a red squeeze bottle, \"Tomaten Ketchup\""),
        ("senf", "mustard: a yellow tube of mustard, \"Senf mittelscharf\""),
        ("vanillezucker", "vanilla sugar: a fan of three small paper sachets with a vanilla flower, \"Vanillezucker\""),
        ("puderzucker", "icing sugar: a 250 g box, white and light blue, \"Puderzucker\""),
        ("olivenoel", "olive oil: a dark green glass bottle with olives on the label, \"Olivenöl\""),
        ("couscous", "couscous: a box with a clear window showing the fine grains, \"Couscous\""),
        ("mais", "sweet corn: a tin with a yellow and green label and corn pictured, \"Mais\""),
        ("gemuesebruehe", "vegetable stock: a glass jar of stock powder with a green lid and vegetables on the label, \"Gemüsebrühe\""),
        ("kichererbsen", "chickpeas: a tin with chickpeas pictured on the label, \"Kichererbsen\""),
        ("tee", "tea: a box of tea bags with a cup of tea pictured, \"Tee\""),
    ],
    "07-vorrat-getraenke": [
        ("sonnenblumenoel", "sunflower oil: a clear plastic bottle of golden oil, yellow label with a sunflower, \"Sonnenblumenöl\""),
        ("kaiser-natron", "the small green pack \"Kaiser Natron\" (baking soda)"),
        ("tafelessig", "vinegar: a clear bottle of table vinegar with a white label, \"Tafelessig\""),
        ("gurkenhappen", "pickles: a glass jar of sliced pickled gherkins with a green lid, \"Gurkenhappen\""),
        ("remoulade", "remoulade: a glass jar of pale remoulade with herbs, green label, \"Remoulade\""),
        ("kartoffelpueree", "mashed potato: a yellow box with a bowl of mashed potato pictured, \"Kartoffelpüree\""),
        ("essigessenz", "vinegar essence: a small clear bottle with a yellow and red label, \"Essig Essenz\""),
        ("zitronensaft", "lemon juice: a small yellow squeeze bottle shaped like a lemon with a green cap"),
        ("reis", "rice: a box with a clear window showing long white grains, \"Basmati Reis\""),
        ("wurst", "vegetarian salami: the green flat pack \"Rügenwalder Mühle Vegane Mühlen Salami\" with the red windmill logo and dark red salami slices pictured"),
        (None, "salmon: a flat dark pack of smoked salmon slices with a clear window, \"Räucherlachs\""),
        ("wuerstchen", "vegetarian sausages: the green horizontal pack \"Rügenwalder Mühle Vegane Mühlen Würstchen\" with the red windmill logo and small sausages pictured"),
        ("getraenke", "drinks: a blue drinks crate filled with glass bottles of mineral water"),
        ("radler", "shandy: a brown glass beer bottle with a yellow and green label and a lemon, \"Radler\""),
        ("chips", "crisps: a red bag of paprika potato crisps, \"Chips Paprika\""),
        (None, "biscuits: a yellow pack of rectangular butter biscuits with scalloped edges, two biscuits in front, \"Butterkeks\""),
    ],
    "08-haushalt": [
        ("taschentuecher", "tissues: the blue multi-pack of \"Tempo\" pocket tissues"),
        ("kuechenrolle", "kitchen roll: a clear pack with two white kitchen paper rolls, \"Zewa\""),
        ("wc-reiniger", "toilet cleaner: a blue bottle with an angled neck, \"WC Reiniger\""),
        ("muellsaecke", "bin bags: a roll of dark grey bin bags with a paper band, \"60 L\""),
        ("spuelmaschinentabs", "dishwasher tabs: a blue stand-up pouch with a tab pictured, \"Spülmaschinen Tabs\""),
        ("spueli", "washing-up liquid: a clear bottle of green washing-up liquid with a push cap, \"Spülmittel\""),
        ("frischhaltefolie", "cling film: a long box with the roll of clear film partly pulled out, \"Frischhaltefolie\""),
        ("waschpulver", "washing powder: a box of washing powder, white with blue and red, \"Waschpulver\""),
        ("backpapier", "baking paper: a long box with a roll of brown baking paper partly pulled out, \"Backpapier\""),
        ("hygienespueler", "laundry sanitiser: a white bottle with a blue cap, \"Hygienespüler\""),
        ("filtertueten", "coffee filters: a pack of brown paper coffee filters, \"Filtertüten\""),
        ("gelbe-saecke", "a roll of translucent yellow recycling sacks"),
        ("katzenstreu", "cat litter: a large bag with a cat's face pictured, \"Katzenstreu\""),
        ("waschsoda", "washing soda: a blue and white paper bag, \"Wasch Soda\""),
        ("muellbeutel", "small bin liners: a small roll of white bin liners with a red drawstring, \"20 L\""),
        ("zahnstocher", "toothpicks: a small round clear container full of wooden toothpicks"),
    ],
    "09-drogerie": [
        ("zitronensaeure", "citric acid: a white and yellow pouch with a lemon pictured, \"Zitronensäure\""),
        ("klarspueler", "rinse aid: a blue bottle with a narrow neck, \"Klarspüler\""),
        ("katzenfutter", "cat food: a tin of cat food with a cat pictured on the label, \"Katzenfutter\""),
        ("colorwaschmittel", "colour detergent: a pink and purple bottle of liquid detergent with a handle, \"Color Waschmittel\""),
        ("feuchttuecher", "wet wipes: a soft white and light blue pack of baby wipes with a flip lid, \"Feuchttücher\""),
        ("wattepads", "cotton pads: a tall clear bag of round white cotton pads with a drawstring, \"Wattepads\""),
        ("pflaster", "plasters: a small box of plasters with one plaster strip in front of it, \"Pflaster\""),
        ("melatoninspray", "melatonin spray: a small dark blue spray bottle with a moon and stars, \"Melatonin Spray\""),
        ("zahnpasta", "toothpaste: a white tube with red and blue stripes, \"Zahnpasta\""),
        ("feuchtes-toilettenpapier", "moist toilet tissue: a soft blue and white pack with a flip lid and a toilet roll pictured, \"Feuchtes Toilettenpapier\""),
        ("gesichtswasser", "facial toner: the white bottle with the green \"lavera\" logo, \"Gesichtswasser\""),
        ("handseife", "hand soap: a clear pump dispenser of liquid soap, \"Handseife\""),
        ("babyglaeschen", "baby food: a small glass jar of orange vegetable purée with a white lid, \"Karotten\" [bio]"),
        ("ohropax", "the small pink and yellow tin \"OHROPAX Classic\" (wax ear plugs)"),
        ("kaugummis", "chewing gum: a green pack of mint chewing gum, \"Kaugummi\""),
        ("lollis", "lollipops: three round lollipops in orange and yellow on white sticks"),
    ],
    "10-rest": [
        ("snacks", "snacks: a tight group of a small bowl of salted pretzel sticks, a muesli bar and a few peanuts"),
    ],
    # Nachtrag: was anders gekauft wird (Alpro, Becel, Mutti, gemischte Kekse, frischer Lachs) und was fehlte.
    "11-nachtrag": [
        ("hafermilch", "oat drink: a 1-litre Alpro carton with a screw cap, the real Alpro oat drink design in light blue and white with oat ears, \"alpro\", \"Hafer\", \"Ohne Zucker\""),
        ("oatly-barista", "barista oat drink: a 1-litre Oatly carton with a screw cap, the real grey Oatly Barista Edition design with big hand-drawn letters, \"OATLY!\", \"Hafer\", \"Barista Edition\""),
        ("margarine", "margarine: a golden-yellow Becel tub with rounded corners and a lid, the real Becel Gold design, \"Becel\", \"Gold\""),
        ("passierte-tomaten", "canned tomatoes: a 400 g tin can of Mutti finely chopped tomatoes, the real red and white Mutti label with the oval Mutti logo and a ripe tomato, \"Mutti\", \"Polpa\""),
        ("kekse", "biscuits: a tight group of four different biscuits without a pack: a chocolate chip cookie, a rectangular butter biscuit, a round sandwich biscuit with cream filling and a biscuit half coated in chocolate"),
        ("lachs", "salmon: one raw salmon fillet, bright orange with fine white lines, skin side down"),
        ("salat", "lettuce: one whole head of fresh green butterhead lettuce"),
        ("spinat", "spinach: a loose heap of fresh baby spinach leaves"),
        ("erdbeeren", "strawberries: a tight group of five ripe red strawberries with green tops"),
        ("blaubeeren", "blueberries: a small open cardboard punnet filled with blueberries"),
        ("pizzateig", "fresh pizza dough: a long flat chilled pack with a roll of ready-rolled dough on baking paper visible through a window, \"Pizzateig\" [bio]"),
        ("burgerpatties", "burger patties: two round grilled burger patties with dark grill marks, one leaning on the other"),
        ("burgerbroetchen", "burger buns: two golden round burger buns with sesame seeds, one cut open into its two halves"),
        ("tk-erdbeeren", "frozen strawberries: an icy light blue stand-up freezer bag with frosted strawberries and ice crystals pictured, two frosted strawberries in front, \"Erdbeeren\", the small round green \"bio\" leaf logo"),
        ("tk-blaubeeren", "frozen blueberries: an icy light blue stand-up freezer bag with frosted blueberries and ice crystals pictured, a few frosted blueberries in front, \"Blaubeeren\", the small round green \"bio\" leaf logo"),
        ("brotdosen-snacks", "lunch box snacks: an open pastel green Mepal bento lunch box with rounded corners and inner compartments, filled with small snacks: mini crackers, grapes, cheese cubes and cucumber slices"),
    ],
}
# Spalten und Zeilen, wenn ein Bogen nicht 4 × 4 ist.
RASTER = {"10-rest": (1, 1)}


def prompt(name):
    icons = BOEGEN[name]
    spalten, zeilen = RASTER.get(name, (4, 4))
    assert len(icons) == spalten * zeilen, name
    kopf = KOPF.format(anzahl=len(icons), name=name, spalten=spalten, zeilen=zeilen)
    return kopf + "".join(f"{nummer}. {text}\n" for nummer, (_, text) in enumerate(icons, 1))


def main():
    alle = [artikel for icons in BOEGEN.values() for artikel, _ in icons if artikel]
    doppelt = {artikel for artikel in alle if alle.count(artikel) > 1}
    assert not doppelt, f"doppelt: {doppelt}"
    for name, icons in BOEGEN.items():
        if any(text is None for _, text in icons):
            continue
        (DIR / f"prompt-{name}.txt").write_text(prompt(name))
        print("prompt", name)


if __name__ == "__main__":
    main()

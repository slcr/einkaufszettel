# Einkaufszettel

Eine schlanke Einkaufslisten-App für den Haushalt, für iPhone, iPad und Mac. SwiftUI, Core Data mit
CloudKit, optional abgeglichen mit Home Assistant. Gedacht als Ersatz für PON.

<p align="center">
  <img src="docs/screenshots/01-liste.png" width="200" alt="Liste mit Artikeln, gruppiert nach Kategorien">
  <img src="docs/screenshots/02-hinzufuegen-liste.png" width="200" alt="Hinzufügen-Ansicht als Liste, sortiert nach Häufigkeit">
  <img src="docs/screenshots/03-hinzufuegen-raster.png" width="200" alt="Hinzufügen-Ansicht als Raster mit Produktbildern">
</p>

## Was die App kann

- **Mehrere Listen** („Einkauf", „Drogerie", „Baumarkt" …). Jede Liste lässt sich einzeln per Link
  über iCloud teilen; alle Teilnehmer können schreiben.
- **Sortiert nach Laufweg im Laden**: Obst & Gemüse zuerst, Drogerie zuletzt, leere Kategorien
  ausgeblendet.
- **Abhaken, ohne dass etwas verschwindet**: Abgehaktes bleibt ausgegraut stehen, bis man
  „Aufräumen" tippt oder die Liste herunterzieht.
- **Verschieben**: Artikel gedrückt halten (Mac: Rechtsklick) und auf eine andere Liste schicken, samt
  Anzahl, Notiz und Bild.
- **Schnell hinzufügen**: als Liste oder als Raster, sortiert nach dem, was man oft kauft (neuere
  Käufe zählen mehr). Chips für „Häufig", „Zuletzt" und jede Kategorie.
- **Mengen beim Tippen**: „3 Milch" oder „drei Milch" setzt gleich die Anzahl. Unbekanntes wird ein
  eigener Artikel, den sich die Liste samt Kategorie und Bild merkt.
- **157 Katalog-Artikel mit eigenen Produktbildern**, dazu Aliasse für die Suche (Klopapier,
  Karotten …). Eigene Artikel bekommen ein Katalog-Icon oder ein freigestelltes Foto.
- **Angebote der Woche** von ALDI Nord, Lidl und einem EDEKA-Markt, mit einem Tipp auf der Liste
  ([mehr dazu](#angebote)).
- **Siri**: „Hey Siri, Milch auf den Einkaufszettel."
- **Widget** zum Abhaken vom Home-Bildschirm.
- **Home Assistant (optional)**: beidseitiger Abgleich mit einer Local-To-do-Liste, z. B. damit
  per Sprachassistent in Home Assistant angesagte Artikel in der App landen.

<p align="center">
  <img src="docs/screenshots/04-suche.png" width="200" alt="Suche mit Mengenangabe „3 Jog“">
  <img src="docs/screenshots/05-bearbeiten.png" width="200" alt="Artikel bearbeiten: Name, Anzahl, Notiz, Kategorie">
  <img src="docs/screenshots/06-listenmenue.png" width="200" alt="Listenmenü im Titel zum Wechseln und Anlegen von Listen">
</p>

Auf dem Mac gibt es eine Seitenleiste statt des Listenmenüs:

<p align="center">
  <img src="docs/screenshots/07-mac.png" width="660" alt="Mac-Version mit Seitenleiste">
</p>

## Angebote

<p align="center">
  <img src="docs/screenshots/08-angebote.png" width="200" alt="Angebote von EDEKA als Raster mit Produktfoto, Herkunft und Preis">
  <img src="docs/screenshots/09-angebote-suche.png" width="200" alt="Suche nach „käse“ in den Angeboten beider Märkte">
  <img src="docs/screenshots/10-liste-mit-angeboten.png" width="200" alt="Liste mit Angebots-Artikeln, rechts das Abzeichen des Markts">
</p>

Zu finden auf dem iPhone über das Listenmenü im Titel, auf dem Mac über das Etikett unten in der
Seitenleiste (⇧⌘A).

- **Stöbern**: nach den Rubriken des Markts sortiert, mit Produktfoto, Packung und Preis, dazu
  Streichpreis und Rabatt, wenn der Markt sie nennt. „ab Mi" heißt: gilt erst später in der Woche.
- **Einklappen**: Ein Tipp auf den Titel klappt eine Rubrik zu oder auf. Alkohol, Fleisch, Kosmetik und
  Tiernahrung sind beim Öffnen zugeklappt. Ein blaues Abzeichen am Titel zählt, was daraus auf der Liste steht.
- **Suchen**: über alle Märkte zugleich, nach Name, Marke, Packung, Rubrik oder Herkunft.
- **Auf die Liste**: Ein Tipp setzt genau dieses Produkt samt Foto auf die offene Liste, ein zweiter
  nimmt es wieder herunter. In der Liste steht es in seiner Kategorie, mit einem Abzeichen des Markts.
- **Aktualisieren**: Die App lädt beim Öffnen neu, wenn der Stand älter als sechs Stunden oder vom
  Vortag ist; Herunterziehen lädt sofort. Die Angebote selbst bleiben auf dem Gerät und gehen nicht
  durch iCloud.

### Woher die Daten kommen

- **ALDI Nord**: von der öffentlichen Angebotsseite. Aktionen ohne Lebensmittel (Mode, Bad, Küche)
  fallen weg.
- **EDEKA**: der Prospekt eines einzelnen Markts, aus der Schnittstelle, die auch die EDEKA-App
  nutzt. Ohne Zugangsdaten oder bei einem Ausfall liest die App stattdessen die kleinere Auswahl von
  der Website des Markts.
- **Lidl**: vom Prospektportal [marktguru.de](https://www.marktguru.de/r/lidl), weil Lidl seine
  Filialangebote selbst nur als Bilder-Prospekt zeigt. Nur Lebensmittel, Drogerie und Haushalt. „Lidl Plus"
  am Foto heißt: Preis nur mit der Lidl-Plus-App. Abgefragt wird immer Berlin, nicht der eigene Standort;
  einzelne Preise können regional abweichen.

Alles ist inoffiziell und kann jederzeit aufhören zu funktionieren. Dann bleiben die letzten
Angebote stehen, solange sie gelten; der Rest der App läuft weiter.

### Den eigenen EDEKA-Markt einstellen (GLN)

EDEKA-Märkte haben eigene Prospekte, deshalb muss die App wissen, um welchen Markt es geht. Dafür
verlangt die Schnittstelle dessen **GLN** (Global Location Number), eine 13-stellige Nummer, die
einen Standort weltweit eindeutig bezeichnet. Sie ist nicht geheim, verrät aber, wo man einkauft.

Die Marktsuche der Schnittstelle verlangt ein EDEKA-Konto. Darum steht die Nummer fest im Code, und
es gibt keine Auswahl in der App. Für einen anderen Markt braucht es einen eigenen Build:

1. Den Markt auf [edeka.de](https://www.edeka.de) über die Marktsuche öffnen.
2. Den Quelltext der Marktseite anzeigen und nach `market_gln` suchen. Die 13 Ziffern dahinter sind
   die GLN.
3. Sie in `Einkaufszettel/Offers/EdekaAppAPI.swift` bei `marketGLN` eintragen:

   ```swift
   static let marketGLN: String? = "<13-stellige GLN>"
   ```

4. In `Einkaufszettel/Offers/Offer.swift` beim Fall `.edeka` die Website (`pageURL`) des Markts
   anpassen. Sie ist nur die Reserve, und `OfferParser` kennt nur den Aufbau der
   bisherigen: Bei einer anders gebauten Seite gibt es ohne die Schnittstelle keine EDEKA-Angebote.
5. `Config/Secrets.example.xcconfig` nach `Config/Secrets.xcconfig` kopieren und die Zugangsdaten
   eintragen. Woher sie kommen, steht in der Vorlage. Sie weisen die EDEKA-App aus, keinen Kunden;
   `Secrets.xcconfig` wird nicht eingecheckt.

## Installieren

### Per Sideloadly (iPhone/iPad, ohne Xcode)

1. Die aktuelle `Einkaufszettel-x.y.ipa` unter [Releases](../../releases) herunterladen.
2. [Sideloadly](https://sideloadly.io) öffnen, iPhone per Kabel verbinden, die `.ipa` hineinziehen
   und mit der eigenen Apple-ID signieren.
3. Auf dem iPhone unter *Einstellungen → Allgemein → VPN & Geräteverwaltung* dem Entwicklerprofil
   vertrauen. Ab iOS 16 muss außerdem der *Entwicklermodus* an sein
   (*Einstellungen → Datenschutz & Sicherheit*).

Einschränkungen beim Sideloaden:

- Mit einer kostenlosen Apple-ID läuft die App 7 Tage, danach muss Sideloadly sie neu signieren.
- iCloud-Abgleich, Teilen von Listen und das Widget brauchen die Berechtigungen
  (iCloud-Container, App-Gruppe) des Original-Entwicklerkontos. Mit einer fremden Apple-ID
  signiert erkennt die App das und läuft rein lokal auf dem Gerät; der Teilen-Knopf fehlt dann.
  Listen, Hinzufügen, Siri und Home Assistant funktionieren trotzdem.
- Die App braucht iOS 27 oder neuer.

### Mac (ohne Xcode)

1. `Einkaufszettel-x.y-macOS.zip` unter [Releases](../../releases) herunterladen und entpacken.
2. `Einkaufszettel.app` in den Programme-Ordner ziehen.
3. Die App ist nicht von Apple notarisiert, macOS blockiert sie deshalb beim ersten Start
   („Apple konnte nicht überprüfen …“). Einmal freigeben: *Systemeinstellungen →
   Datenschutz & Sicherheit → Trotzdem öffnen*, oder im Terminal
   `xattr -dr com.apple.quarantine /Applications/Einkaufszettel.app`.

Wie beim Sideloaden läuft diese Version ohne iCloud, also ohne Abgleich und ohne Teilen.

### Aus dem Quellcode (Xcode)

Voraussetzungen: Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate        # erzeugt Einkaufszettel.xcodeproj aus project.yml
open Einkaufszettel.xcodeproj
```

Für einen eigenen Build in `project.yml` `DEVELOPMENT_TEAM`, die Bundle-IDs
(`de.chrisjahn.einkaufszettel…`), den iCloud-Container und die App-Gruppe auf das eigene Konto
umstellen.

Im Debug-Build startet die App mit dem Startargument `-demo` mit Beispieldaten im Speicher, ohne
iCloud und Home Assistant; die Angebote lädt er echt aus dem Netz. Daraus stammen auch die Screenshots.

## Release-.ipa bauen

```sh
xcodegen generate
xcodebuild -project Einkaufszettel.xcodeproj -scheme Einkaufszettel \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build/ipa \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
mkdir -p build/ipa/pkg/Payload
cp -R build/ipa/Build/Products/Release-iphoneos/Einkaufszettel.app build/ipa/pkg/Payload/
(cd build/ipa/pkg && zip -qry Einkaufszettel.ipa Payload)
```

Die `.ipa` ist unsigniert; Sideloadly (oder AltStore) signiert sie beim Installieren.

Die Mac-`.app` im Release ist ad hoc signiert, mit Sandbox, App-Gruppe und Netzwerkzugriff, aber
ohne die iCloud-Berechtigungen, die ein Entwicklerprofil bräuchten.

## Tests

```sh
xcodebuild test -project Einkaufszettel.xcodeproj -scheme Einkaufszettel \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Aufbau

| Ordner | Inhalt |
| --- | --- |
| `Einkaufszettel/Model` | Core-Data-Modell, CloudKit-Stores, Katalog, Häufigkeit, Mengen-Parser |
| `Einkaufszettel/Views` | SwiftUI-Oberfläche (Liste, Hinzufügen, Bearbeiten, Einstellungen) |
| `Einkaufszettel/Offers` | Angebote: Laden, Auslesen, Zwischenspeicher |
| `Einkaufszettel/Intents` | Siri-Kurzbefehle |
| `Einkaufszettel/HomeAssistant` | HA-Client und Abgleich |
| `EinkaufszettelWidget` | Interaktives Widget |
| `design/` | App-Icon und die Prompts/Skripte für die Produktbilder |

Die ausführliche Produktbeschreibung mit allen Entscheidungen steht in [SPEC.md](SPEC.md).

# Einkaufszettel

Private Einkaufszettel-App für den Haushalt. Ersatz für PON, bewusst schlank.
Stand der Abstimmung: 20.12.2026.

## Produkt

- iOS und macOS aus einer SwiftUI-Codebasis, ab iOS 27 / macOS 27.
- Verteilung privat über TestFlight, kein App Store.
- Nur Deutsch, nur Light Mode (kein Umschalter, kein Dark Mode).
- App-Icon: das ganze Icon ist eine blaue Einkaufstasche (dunkle Rückwand, hellere Vorderseite),
  ihr weißer Henkel hängt als Lächeln zwischen zwei Löchern, nah an der grünen Vorlage
  (`design/appicon/referenz.png`). Dasselbe Blau ist die Akzentfarbe, auf hellem, leicht warmem
  Hintergrund.

## Listen

- Mehrere Listen, „Einkauf" ist der Standard. Weitere z. B. Drogerie, Baumarkt, IKEA.
- Jede Liste wird einzeln per Link geteilt (CloudKit). Ungeteilte Listen bleiben privat.
  Alle Teilnehmer dürfen schreiben, löschen darf nur der Besitzer.
- Alles Gelernte hängt an der Liste und wird mit ihr geteilt: Häufigkeiten und Freitext-Artikel
  samt Kategorie. Es gibt keinen listenübergreifenden Haushalts-Zustand.
- iOS startet in der zuletzt gewählten Liste, der Titel ist das Menü zum Listenwechsel.
  macOS hat eine Seitenleiste. Keine Tab-Bar.

## Liste benutzen

- Gruppiert nach Kategorien in Laufreihenfolge, darin alphabetisch. Leere Kategorien sind
  ausgeblendet. Reihenfolge: Obst & Gemüse, Brot & Backwaren, Kühlregal, Fleisch, Fisch & Veggie,
  Frühstück & Aufstriche, Vorrat & Konserven, Tiefkühl, Getränke, Süßes & Snacks, Haushalt,
  Drogerie, Sonstiges.
- Tap auf die Zeile hakt ab. Der Artikel bleibt an seiner Stelle, ausgegraut und durchgestrichen,
  damit man beim Einkaufen nachprüfen kann. Ein weiterer Tap nimmt den Haken zurück.
- Erst „Aufräumen" oder Herunterziehen der Liste entfernt die abgehakten Artikel.
- „Aufräumen" steht nur in der Leiste, solange etwas abgehakt ist. Auf dem iPhone gleitet der
  Titel dann von der Mitte an den linken Rand und zurück, sobald der Knopf verschwindet – bei
  jedem Listennamen, nicht nur bei langen.
- Swipe nach links löscht. Swipe nach rechts öffnet das Edit-Sheet (Name, Anzahl, optionale Notiz,
  Kategorie, bei Freitext-Artikeln das Bild). Auf dem Mac geht beides auch per Rechtsklick.
- Long-Press (Mac: Rechtsklick) zeigt „Verschieben", danach wählt man die Liste. Anzahl, Notiz, Bild
  und Haken gehen mit. Steht er dort schon offen, zählt die Anzahl dazu. Die neue Liste lernt ihn, die
  alte vergisst dieses eine Hinzufügen; so landet er künftig auch per Siri dort.
  Die Anzahl stellt man im Edit-Sheet mit denselben Knöpfen wie beim Hinzufügen ein (Minus, Zahl, Plus).
- Anzahl ohne Einheit. Anzahl 1 wird nicht angezeigt.
- Ändern zwei Personen dasselbe Item, gewinnt die letzte Änderung.

## Hinzufügen

- Zwei Ansichten, umschaltbar über das Menü oben links: die Liste (Standard) und das Raster mit
  drei Spalten (auf breiteren Fenstern mehr). Beide sortiert nach Häufigkeit dieser Liste; neuere
  Käufe zählen stärker (Halbwertszeit 90 Tage). Ohne Verlauf gilt die Reihenfolge aus PON.
- Chips: „Häufig" (Standard), „Zuletzt" (die 30 zuletzt hinzugefügten) und die Kategorien.
- Ein Tap fügt mit Anzahl 1 hinzu, ein Tap auf den aktiven Artikel nimmt ihn wieder ganz herunter.
  Artikel auf der Liste zeigen ihre Anzahl statt des Plus; ein Tipp darauf erhöht um 1, das Minus
  verringert um 1. In der Liste sind aktive Zeilen getönt, und ein Swipe nach links nimmt den
  Artikel ganz herunter; im Raster haben aktive Kacheln einen Rahmen.
- Suchfeld und Chips stehen fest. Sobald etwas darunter gescrollt ist, läuft es verwischt aus.
- Beim Tippen zeigt die Ansicht die Treffer als Listenzeilen. „3 Milch" oder „drei Milch" setzt die
  Anzahl. Ein unbekannter Name wird Freitext-Artikel mit Buchstaben-Kachel in „Sonstiges"; die
  Kategorie lässt sich im Edit-Sheet ändern und wird gemerkt.
- Ein Tipp auf einen Treffer (oder Return für den obersten) setzt ihn auf die Liste. Die Suche bleibt
  stehen und zeigt den Treffer als aktiv; die Eingabe ist danach markiert, Weitertippen ersetzt sie.
- Ein Freitext-Artikel bleibt als Vorschlag dieser Liste, außer er wird im Hinzufügen-Sheet gleich
  wieder heruntergenommen (Tippfehler) oder über das Kontextmenü aus den Vorschlägen entfernt.
- Im Edit-Sheet bekommt ein Freitext-Artikel ein eigenes Bild: eines der Katalog-Icons oder ein
  Foto (Kamera oder Mediathek). Das Foto wird freigestellt wie die Katalog-Icons; gelingt das
  nicht, wird es ein quadratischer Ausschnitt mit runden Ecken. Die Liste merkt sich das Bild wie
  die Kategorie und teilt es mit. Kein Emoji.

## Angebote

- Die Angebote der Woche von ALDI Nord, EDEKA Bossat und Lidl, gelesen aus öffentlichen
  Seiten (`Einkaufszettel/Offers`). Es gibt keine offizielle Schnittstelle: Baut ein Markt
  seine Seite um, bleibt seine Angebotsliste leer, der Rest der App merkt nichts.
  - ALDI: die Daten der Seite (`__NEXT_DATA__`) samt Zeitraum je Aktion. Aktionen, in denen die
    meisten Artikel keinen Grundpreis haben (Mode, Bad, Küche), fallen weg.
  - EDEKA Bossat: der ganze Prospekt (gut 200 Angebote) aus der Schnittstelle der EDEKA-App, für den
    Markt Bad Bentheim (GLN 4313708011176, steht als `market_gln` im Quelltext von
    edeka.de/maerkte/071117). Die Anmeldung nutzt die Zugangsdaten aus der Android-App von EDEKA
    (gefunden von github.com/ByteSizedMarius/edekompile); sie weisen die App aus, keinen Kunden.
    Inoffiziell: tauscht EDEKA sie aus, nimmt die App die Kacheln auf `edeka-bossat.de/angebote/`
    (rund 70 Angebote). Ochtrup hat denselben Prospekt; der Trinkgut-Prospekt interessiert nicht.
    Titel wie „Frankreich - EDEKA Herzstücke - Kartoffeln Drillinge" werden zu Name und Zeile darüber.
  - Lidl: über das Prospektportal marktguru.de (`LidlOffers`). Lidl selbst zeigt die Filialangebote nur als
    Prospekt aus Bildern; strukturiert sind dort bloß Onlineshop und Dauerpreise. Die App liest die Schlüssel
    aus der Marktguru-Seite und fragt damit dieselbe Schnittstelle wie die Website, immer mit deren
    Standard-Postleitzahl (Berlin), damit kein Standort hinausgeht. Mode, Werkzeug, Geschirr und reine
    Online-Artikel fallen weg, ebenso die übernächste Woche; sonntags steht schon die neue Woche da.
    Preise nur mit der App tragen das Abzeichen „Lidl Plus" (mit Preis, wenn es auch ohne App
    günstiger ist). Die Fotos sind Ausschnitte aus dem Prospekt mit farbigem Grund: die Kachel rundet
    sie ab, für den Zettel werden sie freigestellt.
- Die App lädt beim Start und beim Zurückkehren, höchstens alle sechs Stunden und mindestens einmal
  am Tag, und speichert nur auf dem Gerät (Caches, nicht iCloud). Fällt ein Markt aus, bleiben
  seine letzten Angebote stehen, solange sie gelten.
- Eigene Ansicht „Angebote", nicht im Hinzufügen-Sheet: iPhone über das Listenmenü im Titel, Mac
  über das Etikett unten in der Seitenleiste (⇧⌘A). Oben die Wahl des Markts und der Zeitraum,
  darunter Chips, die zu den Rubriken des Markts springen („Obst & Gemüse", „Molkerei & Käse" …;
  bei ALDI ohne „Frische-Aktion:"), Rubriken mit Symbolen wie in der Liste. Die Leiste liegt über dem
  Inhalt, der darunter weich unscharf ausläuft. Angebote als Raster großer, gleich hoher Kacheln (zwei
  Spalten auf dem iPhone) mit Produktfoto, Herkunft oder Marke, Name, Packung, Preis, Streichpreis
  und Rabatt.
- Ein Tipp auf den Titel einer Rubrik klappt sie auf oder zu. Alkoholische Getränke, Fleisch, Kosmetik
  und Tiernahrung sind bei jedem Öffnen zuerst eingeklappt (mit Anzahl); ihr Chip klappt sie auf. Ein blaues
  Abzeichen am Titel zählt, wie viele Angebote der Rubrik auf der Liste stehen. Alkohol ist dafür immer
  eine eigene Rubrik, auch wenn der Markt ihn unter „Getränke" führt (`Offer.displaySection`). Die Suche
  zeigt alles.
- Suche über alle Märkte zugleich, Treffer nach Markt: jedes Wort muss in Name, Marke, Packung,
  Rubrik oder Herkunft stehen, Groß-/Kleinschreibung und Umlaute egal.
- Ein Tipp auf eine Kachel setzt genau dieses Produkt auf die offene Liste: ein eigener Artikel mit
  Marke und Name („St. Albray Weichkäse", nicht „Käse") und dem Produktfoto als Bild. Jede Kachel ist
  ihr eigener Artikel, ein zweiter Tipp nimmt nur ihn wieder herunter. Herunterziehen lädt neu.
- Angebote bleiben getrennt vom Katalog: kein Abgleich mit seinen Artikeln (aus „Fleischkäse" wurde
  sonst „Käse"), kein Zusammenlegen mit Artikeln des Zettels, keine Vorschläge. Angebots-Artikel haben
  den Schlüssel `angebot:<markt>:<Nummer beim Markt>` (gleichnamige Sorten bleiben getrennt).
- In der Liste stehen sie alphabetisch zwischen den anderen Artikeln ihrer Kategorie, rechts ein
  kleines Abzeichen des Markts (ALDI dunkelblau, EDEKA gelb, Lidl blau mit gelber Schrift), kein Preis. Die Kategorie kommt aus der
  Rubrik des Markts; in gemischten Rubriken („Haltbare Produkte", „Gourmet-Aktion") zuerst aus
  Stichwörtern im Namen (`Offer.categoryID`). Unklares steht unter „Sonstiges".
- Produktfotos kommen aus einem eigenen Zwischenspeicher (Speicher und Platte), verkleinert, und
  blenden kurz ein statt hineinzuspringen.

## Katalog und Icons

- Startkatalog aus der PON-Häufig-Liste plus Nachtrag (157 Artikel), in der App gebündelt
  (`Einkaufszettel/Resources/Katalog.json`). Aliasse für Suche und Sprache (Klopapier, Karotten).
- Icons: fotorealistisch, einzelnes Objekt in einheitlicher Dreiviertel-Ansicht, transparentes PNG
  ohne eingebackenen Schatten, Objekt füllt etwa 80 % der Zelle.
- Erzeugt als 4×4-Sheets über die Codex-CLI, nach Kategorie gruppiert. Zuerst ein Pilot-Sheet der
  16 häufigsten Artikel; wirkt es im Raster zu weich, Wechsel auf 3×3.
- Marken: Frischware generisch. Eigenmarken nach der Bio-Variante von Aldi Nord, sonst Edeka.
  Genannte Marken im Original (Nutella, Babybel, Ovomaltine, Lavera, Samt, Kaiser Natron).
  Anders gekauft als die Eigenmarke: Hafermilch ist Alpro ohne Zucker, daneben Oatly Barista (grau)
  als eigener Artikel; Margarine ist Becel Gold; passierte Tomaten sind die Dose von Mutti.
  Kekse sind gemischt (nicht nur Butterkekse), Lachs ist ein frisches Filet.
  Aufschnitt ist vegetarisch und meistens von Rügenwalder Mühle (Veganer Schinken Spicker).
  Brot ist ein ganzer Vollkornlaib ohne Verpackung.
  Vor jedem Sheet gibt es eine Tabelle „Artikel → Referenzprodukt" zur Korrektur.
- Neue Sheets kommen mit einem neuen TestFlight-Build.
- Freitext-Artikel, die mindestens dreimal vorkamen, sind Kandidaten für das nächste Sheet. Die App
  zeigt sie über alle Listen unter „Icon-Kandidaten" (iPhone: Listenmenü im Titel, Mac: unten in
  der Seitenleiste); „Kopieren" legt Name, Kategorie, Anzahl und Listen in die Zwischenablage.

## Siri und Widget

- „Hey Siri, Milch auf den Einkaufszettel", Synonym „Zettel". Katalog-Artikel gehen in einem Satz,
  bei Unbekanntem fragt Siri nach (App Shortcuts können keinen Freitext in einem Satz).
- Siri setzt immer Anzahl 1 und wählt die Liste, auf der der Artikel bisher am häufigsten stand;
  Unbekanntes landet in „Einkauf".
- Interaktives Widget zum Abhaken, Liste wählbar, Standard „Einkauf". Offenes steht in
  Laufreihenfolge vorn, Abgehaktes dahinter; die Kopfzeile öffnet die Liste in der App.
  Wird voraussichtlich nicht genutzt, daher nicht weiter verfeinert (lange Namen kürzen in zwei
  Spalten, kleine Größe und Listenwahl sind ungeprüft).

## Home Assistant (optional)

- CloudKit ist die Wahrheit, HA ist Zusatz. HA kann nicht selbst in CloudKit schreiben, der
  Abgleich läuft über die App.
- Adresse (intern und extern) und Token liegen pro Gerät im Schlüsselbund. Die Zuordnung
  „App-Liste ↔ HA-Liste" (Local To-do) hängt an der Liste und wird mitgeteilt.
- Abgleich beidseitig, sobald eine App-Instanz offen ist und HA erreicht:
  - HA → App: angesagte Artikel werden importiert („Drei Milch" wird 3× Milch und dem Katalog
    zugeordnet), Abhaken und Löschen in HA wirken in der App.
  - App → HA: Titel ist der Artikelname, Anzahl und Notiz stehen in der Beschreibung („3× · Bio").
  - Bei Konflikten gewinnt die App.
- So entscheidet der Abgleich (`HAListSync`): Jeder Artikel merkt sich die UID seines HA-Eintrags und
  den Stand, der zuletzt auf beiden Seiten gleich war. Hat sich seitdem nur HA geändert, übernimmt
  die App; hat sich die App geändert, schreibt sie nach HA. Fehlt ein verknüpfter Eintrag in HA,
  wird der Artikel in der App gelöscht, außer er wurde dort inzwischen geändert.
  - Steht ein angesagter Artikel schon auf der Liste, zählt die App die Anzahl hoch und entfernt
    den doppelten HA-Eintrag.
  - Was in HA beim ersten Abgleich schon erledigt ist, kommt nicht auf die Liste.
  - Schutz: Fehlen in HA auf einmal alle verknüpften Einträge und sind mehrere davon noch offen,
    gilt die HA-Liste als geleert oder neu angelegt. Dann löscht die App nichts und füllt HA wieder.
- Die App fragt alle 15 Sekunden nach und schreibt eigene Änderungen nach knapp einer Sekunde.
  Schreibend ruft sie nur `todo.add_item`, `todo.update_item` und `todo.remove_item` auf.
- Einstellen: iPhone über das Listenmenü im Titel („Home Assistant"), Mac über Einstellungen.
- Das Wand-iPad kann die App in Split View als Sofort-Brücke zeigen (gleicher Code).
- „Ankunft am Supermarkt"-Hinweis ist eine HA-Automation, kein App-Code.

## Technik

- Core Data mit `NSPersistentCloudKitContainer` (SwiftData kann nicht zwischen Apple-IDs teilen).
  Freigabe pro Liste über Zonen-Sharing.
- Projektdatei per XcodeGen: `xcodegen generate` erzeugt `Einkaufszettel.xcodeproj` aus `project.yml`.
- Bundle-ID `de.chrisjahn.einkaufszettel`, Widget `de.chrisjahn.einkaufszettel.widget`.
- Die Store-Dateien liegen im Ordner der App-Gruppe `group.de.chrisjahn.einkaufszettel`. Das Widget
  öffnet sie ohne CloudKit; was es schreibt, liest die App aus dem Verlauf des Stores
  (`Persistence.mergeWidgetChanges`). Soll das Widget wieder raus, dann vor dem ersten Geräte-Build:
  danach müsste der Store umziehen.
- Swift 6, Main-Actor als Standard-Isolation.
- Das Datenmodell ist versioniert: seit die App auf einem Gerät läuft, braucht jede Änderung eine
  neue Modellversion, sonst öffnet der Store nicht. Version 2 bringt das eigene Bild (`iconID`,
  `photo` an `ListItem` und `ItemStat`). Fotos liegen als PNG mit 216 Pixel Kante im Store
  (um 40 kB), weil sie mit jedem Artikel durch iCloud wandern.

## Baureihenfolge

1. Kern lokal: Listen, Katalog, Hinzufügen-Raster, Abhaken, Swipe. Fertig, im Simulator geprüft.
2. CloudKit-Sync und Freigabe pro Liste. Gebaut (zwei Stores, Teilen-Dialog des Systems, Einladung
   annehmen), aber noch nicht mit echten iCloud-Konten geprüft: der Simulator hat keines.
3. Siri und Widget. Gebaut. Die beiden Kurzbefehle sind im Simulator über die Kurzbefehle-App
   gelaufen („Milch steht auf dem Einkaufszettel."), gesprochen noch nicht. Das Widget hakt ab und
   gleicht in beide Richtungen mit der App ab (Simulator).
4. HA-Abgleich. Gebaut. Im Simulator gegen ein nachgebautes Home Assistant auf dem Mac gelaufen
   (verbinden, falsches Token, Liste zuordnen, Ansagen importieren, Abhaken, Löschen und Ändern in
   beide Richtungen, trennen), aber noch nicht gegen das echte.

Icons: alle 157 Katalog-Artikel haben ein Bild (11 Bögen, `design/icons/boegen.py` legt Zellen und
Prompts fest, `schneiden.py` schneidet zu). Bogen 11 ist der Nachtrag; eine Zelle mit Katalog-ID
`None` gilt nicht mehr, weil der Artikel dort ein neues Bild bekommen hat.

## Später und nie

- v2: Apple Watch, Kundenkarten (statische Karten scannen und als Barcode zeigen; der Code der
  EDEKA-App läuft nach 60 Minuten ab und geht nicht).
- Nie: Payback-Punkte und Coupons (keine API, Bot-Schutz, AGB), Rezepte, Einheiten, Dark Mode.
  Preise nur als Angebotshinweis, nicht als eigenes Feld der Artikel.

## Offene Prüfpunkte

- Erkennt Siri den Satz mit „Einkaufszettel" zuverlässig? Erst am Gerät prüfbar.
- Welche HA-Absicht gewinnt bei „auf die Einkaufsliste", falls die alte Shopping-List-Integration
  noch aktiv ist?
- Schritt 4 gegen das echte HA: Die Aufrufe folgen der Dokumentation, der Nachbau ebenfalls. Offen
  ist, ob HA eine leere Beschreibung als „löschen" annimmt (nicht dokumentiert).
- Schritt 2 am Gerät: Abgleich zwischen zwei Geräten, Liste teilen und annehmen, Liste verlassen,
  Freigabe beenden. Der erste Geräte-Build ist am 20.12.2026 gelaufen (Debug, iPhone); seitdem
  gibt es den iCloud-Container `iCloud.de.chrisjahn.einkaufszettel` (nicht löschbar), die App-Gruppe
  und die Bundle-ID des Widgets im Entwicklerkonto. Ab jetzt gilt die Regel zur Modellversion.
- Eigenes Bild am Gerät: Kamera, Freistellen eines echten Fotos (der Simulator kann es nicht) und
  ob Bild und Foto über iCloud beim zweiten Gerät und bei Teilnehmern ankommen.
- Vor TestFlight: das CloudKit-Schema in die Produktionsumgebung übernehmen (samt der Felder aus
  Modellversion 2) und `aps-environment` auf `production` stellen.

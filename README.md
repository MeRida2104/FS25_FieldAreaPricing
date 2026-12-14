# FS25_FieldAreaPricing

**Deutsch** | [English](#english)

Script-Mod für den Landwirtschafts-Simulator 25. Der Kaufpreis eines Grundstücks richtet sich
nach der **Feldfläche** (bewirtschaftbare Fläche) statt nach der gesamten **Grundstücksfläche**.

| | Formel |
|---|---|
| Vanilla | Preis = Hektarpreis × Grundstücksfläche × Preisfaktor |
| Dieser Mod | Preis = Hektarpreis × Feldfläche × Preisfaktor |

Technisch rechnet der Mod `Vanilla-Preis × Feldfläche / Grundstücksfläche`. Das ist dasselbe
Ergebnis, lässt aber eventuelle weitere Faktoren des Spiels unangetastet – es wird nur die
Fläche getauscht.

## Regeln

1. **Feldfläche:** zuerst die Feldfläche von Precision Farming (`farmland.totalFieldArea`),
   sonst die Feldfläche aus der Karte (`field:getAreaHa()`).
2. **Grundstück ohne Feld** (Hof, Wald, Wiese): je nach `NO_FIELD_MODE`
   - `"vanilla"` → Vanilla-Preis (Standard)
   - `"factor"` → Vanilla-Preis × `NO_FIELD_FACTOR`

   Als „ohne Feld“ gilt auch ein Grundstück, dessen Feldanteil (Feldfläche ÷ Grundstücksfläche)
   unter `MIN_FIELD_SHARE` liegt (Standard 5 %). Precision Farming zählt sonst auch einzelne
   Feld-Pixel in Wald oder Wiese, und große Grundstücke wären fast geschenkt.
3. **Feldfläche größer als Grundstücksfläche** (Kartenfehler): Feldfläche wird auf die
   Grundstücksfläche begrenzt, im Log steht eine Warnung.
   Ausnahme Precision Farming: Beim ersten Start eines neuen Spielstands liefert PF kurz Rohwerte
   (weit über der Grundstücksfläche). Dann nimmt der Mod ohne Warnung vorerst die Feldfläche der
   Karte und rechnet alle Preise einmal neu, sobald PF fertig ist (Log: „Precision Farming:
   Feldflächen fertig“).
4. **Fester Preis aus der Karte** (`fixedPrice`): bleibt unverändert.
5. **Mindestpreis** `MIN_PRICE` (Standard 1 €), damit kein Grundstück 0 € kostet. Gilt nur für
   Grundstücke, die schon in Vanilla mehr als 0 € kosten.
6. Hektarpreis und Preisfaktor der Karte bleiben unverändert. Der Preisfaktor ist das Attribut
   `priceScale` in der `farmlands.xml` der Karte. Karten machen damit z. B. Höfe mit Gebäuden
   teurer. Hat ein solches Grundstück ein Feld, sinkt dieser Aufschlag mit der Fläche mit
   (mapEU: Farmland 7 und 90). Das ist so gewollt.
7. **Precision Farming** verändert den Preis danach noch mit einem eigenen Faktor (beobachtet
   0,79 bis 1,25, vermutlich das erwartete Ertragspotenzial). Die Einstellung
   „Precision-Farming-Preisfaktor“ legt fest, ob dieser Faktor bleibt (an, Standard) oder
   abgeschaltet wird (aus). Bei Grundstücken ohne Feld (Regel 2, auch Feldanteil unter 5 %)
   ist der Faktor immer abgeschaltet: Sie kosten genau den Vanilla-Preis.

Der Preis gilt auch für bereits gekaufte Grundstücke, damit Kauf und Verkauf dieselbe Basis haben.

## Einstellungen

Im Spiel unter **Einstellungen → Spieleinstellungen**, Abschnitt **Feldflächen-Preise**:

| Einstellung | Standard | Bedeutung |
|---|---|---|
| Precision-Farming-Preisfaktor | An | An: Der PF-Faktor bleibt im Preis. Aus: Preis nur nach Feldfläche. Ohne PF ausgeblendet |

Die Einstellung wird im Spielstand in `fieldAreaPricing.xml` gespeichert. Ändert sie sich,
rechnet der Mod alle Grundstückspreise sofort neu. Im Multiplayer kann sie nur ein Admin
ändern; der Server überträgt sie an alle Spieler.

Feste Werte stehen als Konstanten oben in `scripts/FieldAreaPricing.lua`:

| Konstante | Standard | Bedeutung |
|---|---|---|
| `NO_FIELD_MODE` | `"vanilla"` | Preis für Grundstücke ohne Feld (`"vanilla"` oder `"factor"`) |
| `NO_FIELD_FACTOR` | `0.3` | Faktor für `NO_FIELD_MODE = "factor"` |
| `MIN_FIELD_SHARE` | `0.05` | Mindest-Feldanteil; darunter gilt das Grundstück als ohne Feld |
| `MIN_PRICE` | `1` | Mindestpreis in € |
| `DEBUG` | `false` | Ausführliches Log (Zusammenfassungen, Käufe, Preistabelle beim Missionsstart); bei `false` nur eine Zeile beim Laden sowie Warnungen und Fehler |
| `PF_INFOBOX_FIX` | `true` | Precision Farming: Preis in der Kauf-Infobox auf den echten Preis setzen, falls PF einen anderen Betrag zeigt |

Wer eine Konstante ändert, muss die geänderte ZIP auf dem Server **und** bei allen Spielern
verwenden (siehe Abschnitt Multiplayer).

## Multiplayer

Getestet auf einem Dedicated Server (LS25 1.26.0.0) mit einem Client, mit und ohne Precision
Farming:

- Die Preise bestimmt der Server. Er schickt sie jedem Spieler beim Beitritt und nach jeder
  Neuberechnung, und die Spieler übernehmen sie. Grund: Mit Precision Farming hängt die
  Feldfläche an der tatsächlich bewirtschafteten Fläche im Spielstand und der PF-Faktor an der
  Bodenkarte des Servers – beides kennt ein Spieler nicht auf demselben Stand. Bis die Preise
  des Servers da sind, rechnet jeder Spieler selbst.
- Beim Kauf und Verkauf schickt der Client seinen Preis an den Server. Der Server bucht genau
  diesen Betrag, und zwar in ganzen Euro (z. B. 24.311,00 € statt 24.311,04 €). Kauf und
  Verkauf heben sich auf.
- Deshalb müssen der Server und alle Spieler **dieselbe ZIP** verwenden. Prüfen lässt sich das
  im Log jedes Rechners in der Zeile `Available mod: (Hash: …) FS25_FieldAreaPricing`: Der
  Hash muss überall gleich sein.
- Die Einstellung bestimmt der Server. Er schickt sie jedem Spieler beim Beitritt und nach
  jeder Änderung, damit alle Rechner mit demselben Wert rechnen.
- Das Server-Log prüft jeden Kauf und Verkauf. Weicht der gebuchte Betrag vom Preis des Servers
  ab, steht dort eine Warnung `ABWEICHUNG`.
- Nach einem Neustart des Servers sind Preise und Besitz unverändert.

## Installation

1. `FS25_FieldAreaPricing.zip` in den Mod-Ordner kopieren:
   `Eigene Dokumente\My Games\FarmingSimulator2025\mods`
   (bei umgeleiteten Dokumenten z. B. `OneDrive\Dokumente\My Games\FarmingSimulator2025\mods`).
   Die ZIP nicht entpacken und nicht umbenennen.
2. Im Spiel den Mod für den Spielstand aktivieren.
3. Dedicated Server: ZIP über das Webinterface bzw. den Hoster hochladen und für den Spielstand
   aktivieren. Alle Spieler brauchen genau dieselbe Version (siehe Abschnitt Multiplayer).

## Konsolenbefehle (zum Testen)

| Befehl | Wirkung |
|---|---|
| `fapList` | Tabelle aller Farmlands: ID, Besitzer, Grundstücksfläche, Feldfläche, Quelle, Vanilla-Preis, neuer Preis, aktueller Preis, Modus |
| `fapInspect <farmlandId>` | Rechenweg für ein Farmland inkl. Kontrollrechnung |
| `fapRecalc` | Alle Preise neu berechnen (wirkt nur auf dem Rechner, auf dem der Befehl läuft) |

Die Entwickler-Konsole muss aktiviert sein: in
`Eigene Dokumente\My Games\FarmingSimulator2025\game.xml` unter `<development>` den Eintrag
`<controls>true</controls>` setzen. Geöffnet wird sie mit der Taste links neben der 1
(`^` bzw. `~`). Mit dieser Einstellung funktionieren die Befehle in LS25 (getestet).

**Modus-Spalte:** `field` = Feldflächen-Preis, `noField-van` / `noField-fac` = ohne Feld,
`fixed` = fester Kartenpreis, `noArea` / `invalid` = unverändert (Daten fehlen).
Zusätze: `+clamp` = Feldfläche begrenzt, `+min` = Mindestpreis, `+tiny` = Feldanteil unter
`MIN_FIELD_SHARE`, gilt als ohne Feld, `+pfWait` = PF-Feldfläche noch
nicht fertig, Feldfläche der Karte verwendet.
Markierungen dahinter: `PF x1.2175` = PF-Faktor ist im Preis enthalten, `PF aus (x1.2175)` =
PF hätte diesen Faktor gesetzt, er ist abgeschaltet, `!KONFLIKT` = ein anderer Mod hat den Preis
danach verändert.

## Log

Alle Zeilen beginnen mit `[FieldAreaPricing] [Rolle]` (Rolle: `DS` = Dedicated Server,
`Host`, `Client`). Die Datei liegt unter
`Eigene Dokumente\My Games\FarmingSimulator2025\log.txt`.

Im Normalbetrieb (`DEBUG = false`) schreibt der Mod nur eine Zeile beim Laden
(`Mod geladen … Preis-Hook Farmland.updatePrice: aktiv`) sowie Warnungen und Fehler. Alle
folgenden Zeilen erscheinen nur mit `DEBUG = true`:
- `Preise neu berechnet (Missionsstart): …` – Zusammenfassung nach dem Laden
- `Einstellungen (…): …` – geltende Einstellung und woher sie kommt (Spielstand,
  Einstellungsmenü, vom Server, Admin im Multiplayer)
- `KAUF Farmland … => OK …` bzw. `VERKAUF Farmland … => OK …` – bei jedem Kauf und Verkauf
  (im Multiplayer nur im Server-Log)
- `Preise des Servers übernommen …` – Client im Multiplayer

Immer (auch ohne `DEBUG`) erscheinen als Warnung: `ABWEICHUNG` beim Kauf/Verkauf, `Konflikt …`
(ein anderer Mod verändert den Preis nach diesem Mod) und Hinweise auf Kartenfehler.

## Bekannte Konflikte

Diese Mods überschreiben ebenfalls den Grundstückspreis und vertragen sich nicht mit diesem Mod:

- Farmland Market
- Dynamic Field Prices
- Real Land Finances / Rural Real Estate
- Field Worth

Der Mod stürzt nicht ab, wenn einer davon aktiv ist, warnt aber im Log. Welcher Preis gilt,
hängt dann von der Ladereihenfolge ab. Die Erkennung über den Mod-Namen ist nur für
`FS25_FarmlandMarket` sicher; zusätzlich prüft der Mod nach dem Laden, ob ein anderer Mod den
Preis nachträglich verändert.

## Zusammen getestet

| Mod | Ergebnis |
|---|---|
| Precision Farming 1.5.3.0 | Läuft. Die Feldfläche kommt von PF. PF verändert den Preis danach mit einem eigenen Faktor (Regel 7); Infobox, Kaufdialog und Abbuchung zeigen denselben Betrag. |
| FS25_FieldLeasing 1.0.0.1 | Läuft. Die Monatspacht richtet sich nach dem Preis dieses Mods (Einstellung „Preis Faktor 1.0 %“: Farmland 1 auf mapEU 20 € statt 53 € pro Monat). Der Preis wird beim Abschluss des Pachtvertrags festgeschrieben. Pachten und Pachtende laufen am Kauf vorbei, deshalb steht dafür keine `KAUF`- oder `VERKAUF`-Zeile im Log. |
| FS25_additionalFieldInfo | Läuft mit und zeigt nur Werte an. |

## Bauen

```powershell
.\build.ps1
```

Erzeugt `FS25_FieldAreaPricing.zip` im Projektordner. In die ZIP kommen nur `modDesc.xml`,
`icon_FieldAreaPricing.dds` und die Ordner `scripts/` und `languages/`.

## Status

Version 1.0.0.0, vorbereitet für den ModHub. Getestet am 14.12.2026 auf mapEU mit den
Testversionen bis 0.2.1.0:

- **Einzelspieler:** Kauf mit und ohne Feld, Verkauf (gleicher Preis wie beim Kauf), Speichern
  und Laden, Precision Farming mit PF-Faktor an und aus.
- **Multiplayer:** Dedicated Server mit einem Client, mit und ohne Precision Farming; Kauf und
  Verkauf vom Client, Neustart des Servers, FieldLeasing.
- **Einstellungsmenü:** PF-Preisfaktor im Einzelspieler und im Multiplayer umgeschaltet,
  Speichern und Laden.

1.0.0.0 unterscheidet sich von 0.2.1.0 nur durch abgeschaltete Debug-Ausgaben (`DEBUG = false`),
das Icon und die Beschreibung. Der Abschlusstest mit 1.0.0.0 steht noch aus.

Noch nicht geprüft: die anderen Grundkarten, das Menü in anderen Seitenverhältnissen als 16:9
und mehrere Clients gleichzeitig.

---

<a name="english"></a>
# FS25_FieldAreaPricing (English)

Script mod for Farming Simulator 25. Farmland prices are based on the **field area**
(cultivable area) instead of the total **farmland area**.

| | Formula |
|---|---|
| Vanilla | price = price per ha × farmland area × price factor |
| This mod | price = price per ha × field area × price factor |

Internally the mod computes `vanilla price × field area / farmland area`. The result is the
same, but any additional factors of the game stay untouched – only the area is swapped.

## Rules

1. **Field area:** Precision Farming field area (`farmland.totalFieldArea`) first, otherwise
   the field area of the map (`field:getAreaHa()`).
2. **Farmland without a field** (farmyard, forest, meadow): depending on `NO_FIELD_MODE`
   - `"vanilla"` → vanilla price (default)
   - `"factor"` → vanilla price × `NO_FIELD_FACTOR`

   Farmland whose field share (field area ÷ farmland area) is below `MIN_FIELD_SHARE`
   (default 5%) also counts as "without a field". Otherwise Precision Farming also counts single
   field pixels in forests or meadows, and large farmlands would be almost free.
3. **Field area larger than farmland area** (map error): limited to the farmland area, with a
   warning in the log.
   Exception Precision Farming: on the first start of a new savegame PF briefly provides raw values
   (far above the farmland area). The mod then uses the map's field area without a warning and
   recalculates all prices once PF is ready (log: "Precision Farming: Feldflächen fertig").
4. **Fixed price set by the map** (`fixedPrice`): not changed.
5. **Minimum price** `MIN_PRICE` (default 1), so no farmland costs nothing. Only applies to
   farmlands that already cost more than 0 in vanilla.
6. Price per ha and price factor of the map stay unchanged. The price factor is the
   `priceScale` attribute in the map's `farmlands.xml`. Maps use it e.g. to make farmyards with
   buildings more expensive. If such a farmland has a field, this surcharge shrinks along with
   the area (mapEU: farmlands 7 and 90). This is intended.
7. **Precision Farming** then applies its own factor to the price (observed 0.79 to 1.25,
   probably the expected yield potential). The setting "Precision Farming price factor" decides
   whether this factor stays (on, default) or is switched off (off). For farmland without a field
   (rule 2, including a field share below 5%) the factor is always switched off: it costs exactly
   the vanilla price.

Owned farmlands use the same price, so buying and selling share the same basis.

## Settings

In the game under **Settings → Game settings**, section **Field Area Pricing**:

| Setting | Default | Meaning |
|---|---|---|
| Precision Farming price factor | On | On: the PF factor stays in the price. Off: price by field area only. Hidden without PF |

The setting is saved in the savegame (`fieldAreaPricing.xml`). When it changes, the mod
recalculates all farmland prices right away. In multiplayer only an admin can change it; the
server sends it to all players.

Fixed values are constants at the top of `scripts/FieldAreaPricing.lua` (`NO_FIELD_MODE`,
`NO_FIELD_FACTOR`, `MIN_FIELD_SHARE`, `MIN_PRICE`, `DEBUG`, `PF_INFOBOX_FIX`, see the German table above). If you change a constant, the server **and** all
players must use the changed ZIP (see the Multiplayer section).

## Multiplayer

Tested on a dedicated server (FS25 1.26.0.0) with one client, with and without Precision
Farming:

- The server decides the prices. It sends them to every player on joining and after every
  recalculation, and the players take them over. Reason: with Precision Farming the field area
  depends on the area actually farmed in the savegame and the PF factor on the server's soil
  map – a player does not have either in the same state. Until the server's prices arrive,
  every player computes them itself.
- When buying or selling, the client sends its price to the server. The server books exactly
  this amount, in whole euros (e.g. 24,311.00 € instead of 24,311.04 €). Buying and selling
  cancel each other out.
- That is why the server and all players must use **the same ZIP**. Check the line
  `Available mod: (Hash: …) FS25_FieldAreaPricing` in the log of every machine: the hash must
  be identical everywhere.
- The server decides the setting. It sends it to every player on joining and after every
  change, so all machines compute with the same value.
- The server log checks every purchase and sale. If the booked amount differs from the
  server's price, a warning `ABWEICHUNG` is written.
- After a server restart, prices and ownership are unchanged.

## Installation

1. Copy `FS25_FieldAreaPricing.zip` into
   `Documents\My Games\FarmingSimulator2025\mods`. Do not unpack or rename it.
2. Activate the mod for your savegame.
3. Dedicated server: upload the ZIP via the web interface / your host and activate it for the
   savegame. All players need exactly the same version (see the Multiplayer section).

## Console commands (testing)

| Command | Effect |
|---|---|
| `fapList` | Table of all farmlands: ID, owner, farmland area, field area, source, vanilla price, new price, current price, mode |
| `fapInspect <farmlandId>` | Calculation steps for one farmland incl. cross-check |
| `fapRecalc` | Recalculate all prices (only on the machine where it is run) |

The developer console must be enabled: set `<controls>true</controls>` under `<development>` in
`Documents\My Games\FarmingSimulator2025\game.xml`. Open it with the key left of 1. Both are
known from earlier FS versions; with this setting the commands work in FS25 (tested).

## Log

Every line starts with `[FieldAreaPricing] [role]` (role: `DS` = dedicated server, `Host`,
`Client`). The file is `Documents\My Games\FarmingSimulator2025\log.txt`. In normal operation
(`DEBUG = false`) the mod writes only one line when loading plus warnings and errors. With
`DEBUG = true` it logs in detail (in German); the most important lines are `Preise neu berechnet (Missionsstart)` (summary after
loading), `Einstellungen (…)` (current setting and where it comes from) and
`KAUF` / `VERKAUF … => OK` (every purchase and sale, in multiplayer only in the server log).

## Known conflicts

Farmland Market, Dynamic Field Prices, Real Land Finances / Rural Real Estate and Field Worth
also override the farmland price. The mod does not crash when one of them is active, but logs a
warning; which price wins depends on the load order.

## Tested together

| Mod | Result |
|---|---|
| Precision Farming 1.5.3.0 | Works. The field area comes from PF. PF then applies its own factor to the price (rule 7); the info box, the buy dialog and the booking show the same amount. |
| FS25_FieldLeasing 1.0.0.1 | Works. The monthly lease follows the price of this mod (setting "price factor 1.0 %": farmland 1 on mapEU costs 20 € instead of 53 € per month). The price is fixed when the lease is signed. Leasing and ending a lease bypass the purchase, so there is no `KAUF` / `VERKAUF` line in the log for them. |
| FS25_additionalFieldInfo | Runs alongside and only displays values. |

## Build

```powershell
.\build.ps1
```

Creates `FS25_FieldAreaPricing.zip` containing only `modDesc.xml`, `icon_FieldAreaPricing.dds`
and the `scripts/` and `languages/` folders.

## Status

Version 1.0.0.0, prepared for the ModHub. Tested on mapEU on 2026-12-14 with the test versions
up to 0.2.1.0:

- **Single player:** buying land with and without a field, selling (same price as buying),
  saving and loading, Precision Farming with the PF factor on and off.
- **Multiplayer:** dedicated server with one client, with and without Precision Farming;
  buying and selling from the client, server restart, FieldLeasing.
- **Settings menu:** PF price factor switched in single player and multiplayer, saving and
  loading.

1.0.0.0 differs from 0.2.1.0 only in switched-off debug output (`DEBUG = false`), the icon and
the description. The final test with 1.0.0.0 is still pending.

Not yet tested: the other base game maps, the menu in aspect ratios other than 16:9, and
several clients at the same time.

--[[
    FieldAreaPricing.lua
    FS25_FieldAreaPricing – Grundstückspreis nach Feldfläche statt Grundstücksfläche.

    Vanilla:     Preis = Hektarpreis x Grundstücksfläche x priceFactor
    Dieser Mod:  Preis = Vanilla-Preis x (Feldfläche / Grundstücksfläche)
                 Das ist identisch mit Hektarpreis x Feldfläche x priceFactor. Die Vanilla-Formel
                 ist im Spiel bestätigt (Testfall 1, Abweichung 0,00 EUR). Die Verhältnis-Rechnung
                 bleibt trotzdem: Sollte Vanilla künftig weitere Faktoren einrechnen, bleiben diese
                 erhalten – es wird nur die Fläche getauscht (Fachliche Regel 6).
    Mit Precision Farming verändert PF den Preis danach noch mit einem eigenen Faktor.
    Ob dieser bleibt, steuert die Einstellung PF-Preisfaktor (Fachliche Regel 7).
    Einstellungen (Menü, Speichern, Abgleich im Multiplayer): scripts/FieldAreaPricingSettings.lua

    Was im Spiel noch nicht bestätigt ist, ist mit "ungeprüft – im Spiel testen" markiert.

    Im Spiel bestätigt (Testfall 1, 14.12.2026, Einzelspieler, Karte mapEU, Log und Screenshots):
      - Vanilla-Preis = getPricePerHa() x areaInHa x priceFactor (alle 109 Farmlands, Abweichung 0)
      - FarmlandStateEvent hat das Feld "price"; genau dieser Betrag wird gebucht
      - Die Buchung passiert synchron in FarmlandStateEvent.run (Kontostand direkt danach geändert)
      - Vanilla-Infobox ("Wert") und Kaufdialog zeigen farmland.price, also den Preis dieses Mods
      - Beim Missionsstart sind die Felder geladen (91 von 109 Farmlands mit Feldfläche)
      - Nach einem Kauf ruft das Spiel updatePrice nicht von sich aus auf
      - g_modIsLoaded existiert, addConsoleCommand mit Argument funktioniert

    Im Spiel bestätigt (Testfälle 2, 4, 6, 14.12.2026, Einzelspieler, mapEU):
      - Grundstück ohne Feld: Modus noField-van, Preis = Vanilla, so gebucht (Farmland 59)
      - Verkauf: Gutschrift = 100 % von farmland.price (Farmland 1: +19.379,47 statt 63.360)
      - Speichern und Laden: Preise identisch, Besitz korrekt; beim Neuladen (Soft-Restart) wird
        die Lua-Datei neu geladen, der Preis-Hook wirkt trotzdem nur einmal

    Im Spiel bestätigt (Testfall 3, 14.12.2026, Einzelspieler, mapEU, mit Precision Farming 1.5.3.0):
      - _G.FS25_precisionFarming und additionalFieldBuyInfo (lastContextBox, selectedFarmlandId,
        Element "farmlandValue") sind vorhanden, der Infobox-Hook greift
      - farmland.totalFieldArea ist beim Missionsstart für alle 91 Feld-Grundstücke gesetzt und
        weicht leicht von field:getAreaHa() ab (Farmland 1: 0,3328 statt 0,3230 ha)
      - PF verändert den Preis NACH diesem Mod: Faktor 0,79 bis 1,25, bei Grundstücken ohne
        Feld nicht. Vermutlich das "Erwartete Ertragspotenzial" (Farmland 1: x1,2175, Infobox
        "~121 %") – Ursache und Mechanismus ungeprüft.
      - Infobox, Kaufdialog und Buchung zeigen bzw. nutzen den Endpreis inkl. PF-Faktor
        (Farmland 1: 24.311,04)

    Im Spiel bestätigt (Testfall 3b, 14.12.2026, Version 0.1.1.0, mit Precision Farming 1.5.3.0;
    PF_PRICE_FACTOR war damals eine Konstante, seit 0.2.0.0 die Einstellung PF-Preisfaktor):
      - PF_PRICE_FACTOR = true: keine Konflikt-Meldungen mehr, PF-Faktor 89 Grundstücke
        x0,7920 bis x1,2500; Infobox "24.311 € (73.050 € / ha)" bleibt; Kauf 24.311,04
      - PF_PRICE_FACTOR = false: Die äußere Hülle fängt den PF-Faktor bei allen 89 Grundstücken
        ab, kein Rückfall nötig. PF ändert den Preis also innerhalb von Farmland.updatePrice,
        außen um diesen Mod. Endpreis-Summe = Feldflächen-Summe 12.158.427; Kauf 19.968,00
      - PFs Infobox liest farmland.price und rechnet je ha Feldfläche: "19.968 € (60.000 € / ha)"
      - Vanilla-updatePrice setzt den Grundpreis bei jedem Aufruf neu (zweimal fapRecalc mit
        PF-Faktor im Preis: Vanilla-Summe unverändert 17.946.813)
      - Außerhalb der Neuberechnungen haben weder Spiel noch PF updatePrice aufgerufen
]]

FieldAreaPricing = {}
FieldAreaPricing.modName = g_currentModName
FieldAreaPricing.modDirectory = g_currentModDirectory

-- ============================================================================
-- KONSTANTEN
-- Feste Werte, auf allen Rechnern gleich (gleiche ZIP). Was Spieler ändern können, steht
-- unter EINSTELLUNGEN.
-- ============================================================================

--- Grundstücke ohne Feld (Hof, Wald, Wiese, Feldfläche = 0), Fachliche Regel 2:
---   "vanilla" -> Vanilla-Preis (Standard)
---   "factor"  -> Vanilla-Preis x NO_FIELD_FACTOR
--- Bewusst keine Einstellung im Menü (Entscheidung des Nutzers, 14.12.2026).
FieldAreaPricing.NO_FIELD_MODE = "vanilla"
FieldAreaPricing.NO_FIELD_FACTOR = 0.3

--- Mindester Feldanteil (Feldfläche / Grundstücksfläche), Fachliche Regel 2. Darunter gilt das
--- Grundstück als ohne Feld und kostet wie oben bei NO_FIELD_MODE. Grund: Precision Farming zählt
--- auch einzelne Feld-Pixel in Wald oder Wiese (Mod-Karte, 14.12.2026: 19 Grundstücke mit 0,00 bis
--- 0,10 ha Feld bei 0,6 bis 42 ha Grundstück, sonst fast geschenkt). Echte Felder lagen dort bei
--- mindestens 70 %, auf mapAS bei mindestens 17 %. Entscheidung des Nutzers: 5 %.
FieldAreaPricing.MIN_FIELD_SHARE = 0.05

--- Mindestpreis in Euro, Fachliche Regel 5. Greift nur, wenn der Vanilla-Preis > 0 ist
--- (Grundstücke, die schon in Vanilla 0 kosten, bleiben bei 0).
FieldAreaPricing.MIN_PRICE = 1

--- Zusätzliche Debug-Ausgaben im Log: Preistabelle beim Missionsstart, updatePrice-Aufrufe
--- außerhalb der Neuberechnungen, PF-Infobox, und alle Info-Zeilen (Start, Neuberechnung, Kauf).
--- Release-Stand: false (ModHub-Guidelines 7.1, Wunsch des Nutzers: sauberes Log) – dann nur eine
--- Zeile beim Laden des Mods sowie Warnungen und Fehler. Für Tests auf true setzen – ändert den Hash, also neue ZIP überall.
--- Die Konsolenbefehle fapList, fapInspect und fapRecalc funktionieren unabhängig davon.
FieldAreaPricing.DEBUG = false

--- Precision Farming: Preis in der Kauf-Infobox nach PFs Aktualisierung auf farmland.price setzen,
--- falls PF einen anderen Betrag anzeigt. Mit PF 1.5.3.0 greift das nie (PF zeigt farmland.price,
--- Testfälle 3b, 5a, 8c). Bleibt als Sicherheitsnetz für spätere PF-Versionen an
--- (Entscheidung des Nutzers, 14.12.2026).
FieldAreaPricing.PF_INFOBOX_FIX = true

--- Precision Farming, erster Start eines neuen Spielstands (Befund mapAS, 14.12.2026): PF ruft
--- updatePrice kurz nach dem Missionsstart einmal für alle Grundstücke auf, farmland.totalFieldArea
--- enthält dabei noch Rohwerte (vermutlich Pixel der PF-Karte, etwa 2.500-mal so groß wie die
--- Fläche in ha). Danach rechnet PF die Werte in ha um, ruft updatePrice aber nicht noch einmal auf.
--- Ein PF-Wert über PF_PENDING_RATIO x Grundstücksfläche gilt deshalb als "PF noch nicht fertig":
--- Der Mod nimmt dann ohne Warnung die Feldfläche der Karte und rechnet alle Preise neu, sobald
--- PF fertig ist. Werte zwischen 1x und PF_PENDING_RATIO x bleiben ein Kartenfehler (Regel 3).
FieldAreaPricing.PF_PENDING_RATIO = 10

--- Abstand der Prüfungen, ob PF fertig ist, in Millisekunden (Timer.createOneshot; Einheit
--- ungeprüft – im Spiel testen), und Höchstzahl der Prüfungen (150 x 2 s = 5 Minuten).
FieldAreaPricing.PF_WAIT_INTERVAL_MS = 2000
FieldAreaPricing.PF_WAIT_MAX_CHECKS = 150

--- Toleranz in Euro für Preisvergleiche (Konfliktprüfung, Abbuchungsprüfung).
FieldAreaPricing.PRICE_TOLERANCE = 1.0

--- Maximale Anzahl einzelner Konflikt-Warnungen pro Neuberechnung (Rest nur als Summe).
FieldAreaPricing.MAX_CONFLICT_WARNINGS = 5

--- Mods, die ebenfalls den Grundstückspreis überschreiben (nicht kompatibel).
--- Erkennung über g_modIsLoaded[modName], modName = ZIP-Dateiname ohne .zip.
--- Mit "ungeprüft" markierte Namen sind nicht bestätigt.
--- Unabhängig davon erkennt updateAllFarmlandPrices() Konflikte zur Laufzeit.
FieldAreaPricing.KNOWN_CONFLICT_MODS = {
    { modName = "FS25_FarmlandMarket",    title = "Farmland Market" },
    { modName = "FS25_DynamicFieldPrices", title = "Dynamic Field Prices" },  -- ungeprüft
    { modName = "FS25_RealLandFinances",  title = "Real Land Finances" },     -- ungeprüft
    { modName = "FS25_RuralRealEstate",   title = "Rural Real Estate" },      -- ungeprüft
    { modName = "FS25_FieldWorth",        title = "Field Worth" },            -- ungeprüft
}

--- Rechenmodi (erscheinen in fapList/fapInspect und im Log)
FieldAreaPricing.MODE = {
    FIELD = "field",                   -- Preis nach Feldfläche
    NO_FIELD_VANILLA = "noField-van",  -- kein Feld, NO_FIELD_MODE = "vanilla"
    NO_FIELD_FACTOR = "noField-fac",   -- kein Feld, NO_FIELD_MODE = "factor"
    FIXED = "fixed",                   -- fixedPrice in der Karte, unverändert
    NO_AREA = "noArea",                -- areaInHa fehlt oder 0, unverändert
    INVALID = "invalid",               -- kein gültiger Vanilla-Preis, unverändert
}

-- ============================================================================
-- EINSTELLUNGEN (Fachliche Regel 7)
-- Im Spiel änderbar (Einstellungsmenü des Spiels), gespeichert im Spielstand in
-- fieldAreaPricing.xml. Im Multiplayer bestimmt der Server die Werte und schickt sie an alle
-- Clients, denn der Server bucht den Preis, den der Client schickt (Testfall 5a) – alle
-- Rechner müssen also mit denselben Einstellungen rechnen. Ändern darf nur ein Admin.
-- Menü, Speichern/Laden und Abgleich: scripts/FieldAreaPricingSettings.lua.
-- Bis 0.1.1.0 war das die Konstante PF_PRICE_FACTOR.
-- ============================================================================

--- Precision-Farming-Preisfaktor (Regel 7). PF verändert den Preis nach diesem Mod noch einmal
--- mit einem eigenen Faktor (Testfall 3: 0,79 bis 1,25 je Grundstück, vermutlich das erwartete
--- Ertragspotenzial; Grundstücke ohne Feld bleiben unverändert). Ohne PF ohne Wirkung.
---   true  -> PF-Faktor bleibt: Endpreis = Feldflächen-Preis x PF-Faktor (Standard)
---   false -> PF-Faktor wird abgeschaltet: Endpreis = Feldflächen-Preis. Dazu legt sich der Mod
---            beim Missionsstart ein zweites Mal um Farmland.updatePrice, diesmal außen um PF
---            herum, und setzt den Preis am Ende zurück. Das neutralisiert auch Preisänderungen
---            anderer Mods, die nach diesem Mod laufen.
FieldAreaPricing.DEFAULT_PF_PRICE_FACTOR = true

--- Aktuelle Werte. Nur über FieldAreaPricing.setSettings() ändern.
FieldAreaPricing.settings = {
    pfPriceFactor = FieldAreaPricing.DEFAULT_PF_PRICE_FACTOR,
}

-- ============================================================================
-- ZUSTAND (wird in onDeleteMap zurückgesetzt)
-- ============================================================================

FieldAreaPricing.priceData = {}          -- [farmlandId] = Rechenergebnis aus computePrice()
FieldAreaPricing.isMissionStarted = false
FieldAreaPricing.isBulkUpdate = false
FieldAreaPricing.warnedKeys = {}         -- Warnungen nur einmal pro Sitzung
FieldAreaPricing.pfLastLog = {}          -- [farmlandId] = zuletzt geloggter Infobox-Zustand
FieldAreaPricing.consoleCommandsRegistered = false
FieldAreaPricing.pfHookInstalled = false
FieldAreaPricing.priceHookInstalled = false
FieldAreaPricing.pfDetected = false      -- Precision Farming beim Kartenladen gefunden
FieldAreaPricing.pfOuterHookFunc = nil   -- äußere Hülle um Farmland.updatePrice (greift bei PF-Preisfaktor aus)
FieldAreaPricing.pfWaitActive = false    -- wartet darauf, dass PF die Feldflächen fertig hat
FieldAreaPricing.pfWaitChecks = 0        -- bisherige Prüfungen in dieser Wartezeit
FieldAreaPricing.pfWaitToken = 0         -- macht alte Timer nach dem Entladen der Karte wirkungslos
FieldAreaPricing.serverPrices = nil      -- Client im Multiplayer: [farmlandId] = Preis des Servers
FieldAreaPricing.serverPriceHookFunc = nil -- äußerste Hülle auf dem Client (übernimmt den Server-Preis)

-- ============================================================================
-- LOGGING
-- Jede Zeile beginnt mit "[FieldAreaPricing] [Rolle]".
-- ============================================================================

local LOG_PREFIX = "[FieldAreaPricing]"

--- Rolle dieses Rechners
local function getContextTag()
    if g_dedicatedServer ~= nil then
        return "DS"
    end
    if g_client == nil then
        return "Laden" -- noch keine Rolle bekannt
    end
    return g_server ~= nil and "Host" or "Client"
end

local function formatMessage(fmt, ...)
    local msg = string.format(fmt, ...)
    return string.format("%s [%s] %s", LOG_PREFIX, getContextTag(), msg)
end

--- Info-Zeile. Nur mit DEBUG = true (Wunsch des Nutzers, 14.12.2026: Release-Log möglichst
--- sauber, auf Server und Client). Warnungen und Fehler erscheinen immer.
function FieldAreaPricing.logInfo(fmt, ...)
    if FieldAreaPricing.DEBUG then
        Logging.info("%s", formatMessage(fmt, ...))
    end
end

--- Info-Zeile, die auch im Release erscheint. Nur für die eine Zeile beim Laden des Mods.
function FieldAreaPricing.logAlways(fmt, ...)
    Logging.info("%s", formatMessage(fmt, ...))
end

function FieldAreaPricing.logWarning(fmt, ...)
    Logging.warning("%s", formatMessage(fmt, ...))
end

function FieldAreaPricing.logError(fmt, ...)
    Logging.error("%s", formatMessage(fmt, ...))
end

function FieldAreaPricing.logDebug(fmt, ...)
    if FieldAreaPricing.DEBUG then
        print(formatMessage("DEBUG " .. fmt, ...))
    end
end

--- Ausgabezeile für Konsolenbefehle (immer, unabhängig von DEBUG)
function FieldAreaPricing.printLine(fmt, ...)
    print(formatMessage(fmt, ...))
end

--- Warnung nur einmal pro Sitzung und Schlüssel ausgeben
function FieldAreaPricing.warnOnce(key, fmt, ...)
    if FieldAreaPricing.warnedKeys[key] then
        return
    end
    FieldAreaPricing.warnedKeys[key] = true
    FieldAreaPricing.logWarning(fmt, ...)
end

--- Zahl formatieren, nil-sicher
local function fmtNum(value, decimals)
    if type(value) ~= "number" then
        return "nil"
    end
    return string.format("%." .. tostring(decimals or 2) .. "f", value)
end

local function getModVersion()
    if g_modManager ~= nil and FieldAreaPricing.modName ~= nil then
        local mod = g_modManager:getModByName(FieldAreaPricing.modName)
        if mod ~= nil and mod.version ~= nil then
            return tostring(mod.version)
        end
    end
    return "?"
end

--- PF-Preisfaktor behalten? Nur false schaltet ihn ab.
function FieldAreaPricing.keepsPfFactor()
    return FieldAreaPricing.settings.pfPriceFactor ~= false
end

--- Einstellungen als kurzer Text für Log und Konsole
function FieldAreaPricing.getSettingsText()
    return string.format("PF-Preisfaktor %s", FieldAreaPricing.keepsPfFactor() and "an" or "aus")
end

--- Einstellungen setzen. Nach Missionsstart werden bei einer Änderung alle Preise auf diesem
--- Rechner neu berechnet. Jeder Rechner ruft das selbst auf: der Server beim Laden des
--- Spielstands und bei Änderungen im Menü, ein Client, wenn der Server die Werte schickt.
---@param pfPriceFactor boolean|nil nil gilt als true
---@param reason string Anlass (für das Log)
---@return boolean changed
function FieldAreaPricing.setSettings(pfPriceFactor, reason)
    local settings = FieldAreaPricing.settings
    local newPfPriceFactor = pfPriceFactor ~= false
    local changed = settings.pfPriceFactor ~= newPfPriceFactor

    settings.pfPriceFactor = newPfPriceFactor

    FieldAreaPricing.logInfo("Einstellungen (%s): %s%s", tostring(reason),
        FieldAreaPricing.getSettingsText(), changed and "" or " (unverändert)")

    if changed and FieldAreaPricing.isMissionStarted then
        FieldAreaPricing.updateAllFarmlandPrices("Einstellungen geändert")
    end
    return changed
end

--- Einstellungen auf die Standardwerte zurücksetzen (beim Entladen der Karte)
function FieldAreaPricing.resetSettings()
    FieldAreaPricing.settings.pfPriceFactor = FieldAreaPricing.DEFAULT_PF_PRICE_FACTOR
end

--- Hektarpreis der Karte. Nur für Diagnose (Kontrollrechnung), fließt nicht in den Preis ein.
local function getPricePerHa()
    if g_farmlandManager == nil or g_farmlandManager.getPricePerHa == nil then
        return nil
    end
    local value = g_farmlandManager:getPricePerHa()
    if type(value) == "number" then
        return value
    end
    return nil
end

-- ============================================================================
-- KERN: FELDFLÄCHE UND PREIS
-- ============================================================================

--- Ermittelt alle Flächenwerte eines Farmlands (Fachliche Regel 1).
--- Reihenfolge: farmland.totalFieldArea (Precision Farming), sonst field:getAreaHa(),
--- sonst field.areaHa. Ein PF-Wert von 0 wird ignoriert, wenn das Feld selbst eine
--- Fläche hat (PF hat den Wert dann vermutlich noch nicht berechnet). Ebenso ein PF-Wert über
--- PF_PENDING_RATIO x Grundstücksfläche (PF noch nicht fertig, siehe Konstante).
---@param farmland table Farmland-Objekt
---@return table details { pfArea, pfPending, hasField, fieldAreaHa, fieldHa, source }
function FieldAreaPricing.getAreaDetails(farmland)
    local details = {
        pfArea = nil,      -- farmland.totalFieldArea (nil ohne PF)
        pfPending = false, -- PF-Wert unplausibel groß: PF noch nicht fertig
        hasField = false,  -- Farmland hat ein Feld-Objekt
        fieldAreaHa = nil, -- Fläche laut Feld-Objekt
        fieldHa = 0,       -- verwendete Feldfläche
        source = "-",      -- "PF", "Feld" oder "-"
    }

    -- Nur gesetzt, wenn Precision Farming aktiv ist.
    -- Im Spiel bestätigt (Testfall 3): beim Missionsstart gesetzt, in ha.
    if type(farmland.totalFieldArea) == "number" then
        details.pfArea = farmland.totalFieldArea
    end

    -- Feld des Grundstücks: farmland:getField(), sonst farmland.field
    local field = nil
    if farmland.getField ~= nil then
        field = farmland:getField()
    end
    if field == nil then
        field = farmland.field
    end

    if field ~= nil then
        details.hasField = true
        if field.getAreaHa ~= nil then
            details.fieldAreaHa = field:getAreaHa()
        end
        if type(details.fieldAreaHa) ~= "number" and type(field.areaHa) == "number" then
            details.fieldAreaHa = field.areaHa
        end
    end

    local areaInHa = farmland.areaInHa
    if details.pfArea ~= nil and type(areaInHa) == "number" and areaInHa > 0
        and details.pfArea > areaInHa * FieldAreaPricing.PF_PENDING_RATIO then
        details.pfPending = true
    end

    if details.pfArea ~= nil and details.pfArea > 0 and not details.pfPending then
        details.fieldHa = details.pfArea
        details.source = "PF"
    elseif type(details.fieldAreaHa) == "number" and details.fieldAreaHa > 0 then
        details.fieldHa = details.fieldAreaHa
        details.source = "Feld"
    end

    return details
end

--- Berechnet den neuen Preis eines Farmlands. Reine Rechenfunktion, ändert nichts.
---@param farmland table Farmland-Objekt
---@param basePrice number Preis nach Vanilla-updatePrice (bzw. nach Mods, die vor uns laufen)
---@return table result alle Zwischenwerte für Log, fapList und fapInspect
function FieldAreaPricing.computePrice(farmland, basePrice)
    local MODE = FieldAreaPricing.MODE
    local result = {
        farmlandId = farmland.id,
        basePrice = basePrice,
        areaInHa = farmland.areaInHa,
        priceFactor = farmland.priceFactor,
        fixedPrice = farmland.fixedPrice,
        farmId = farmland.farmId,
        pricePerHa = getPricePerHa(),
        clamped = false,
        unclampedFieldHa = nil,
        tinyField = false,   -- Feldanteil unter MIN_FIELD_SHARE: gilt als ohne Feld
        fieldShare = nil,    -- Feldfläche / Grundstücksfläche
        minPriceApplied = false,
        ratio = nil,
        finalPrice = basePrice,
        mode = MODE.INVALID,
    }

    local area = FieldAreaPricing.getAreaDetails(farmland)
    result.area = area
    result.fieldHa = area.fieldHa
    result.source = area.source
    result.pfPending = area.pfPending

    -- Kontrollrechnung der Vanilla-Formel (nur Diagnose, fließt nicht in den Preis ein)
    if type(result.pricePerHa) == "number" and type(result.areaInHa) == "number"
        and type(result.priceFactor) == "number" then
        result.formulaVanilla = result.pricePerHa * result.areaInHa * result.priceFactor
        if type(basePrice) == "number" then
            result.formulaDeviation = basePrice - result.formulaVanilla
        end
    end

    -- Fachliche Regel 4: fester Preis in der Karte – nicht anfassen
    if farmland.fixedPrice ~= nil then
        result.mode = MODE.FIXED
        return result
    end

    if type(basePrice) ~= "number" then
        result.mode = MODE.INVALID
        return result
    end

    local areaInHa = farmland.areaInHa
    if type(areaInHa) ~= "number" or areaInHa <= 0 then
        result.mode = MODE.NO_AREA
        return result
    end

    if area.fieldHa > 0 then
        result.fieldShare = area.fieldHa / areaInHa
        if result.fieldShare < FieldAreaPricing.MIN_FIELD_SHARE then
            result.tinyField = true
        end
    end

    local newPrice
    if area.fieldHa <= 0 or result.tinyField then
        -- Fachliche Regel 2: Grundstück ohne Feld (oder Feldanteil unter MIN_FIELD_SHARE)
        if FieldAreaPricing.NO_FIELD_MODE == "factor" then
            newPrice = basePrice * FieldAreaPricing.NO_FIELD_FACTOR
            result.mode = MODE.NO_FIELD_FACTOR
        else
            newPrice = basePrice
            result.mode = MODE.NO_FIELD_VANILLA
        end
    else
        local fieldHa = area.fieldHa
        -- Fachliche Regel 3: Feldfläche größer als Grundstücksfläche (Kartenfehler)
        if fieldHa > areaInHa then
            result.clamped = true
            result.unclampedFieldHa = fieldHa
            fieldHa = areaInHa
        end
        result.fieldHa = fieldHa
        -- Fachliche Regeln 1 und 6 (Entscheidung A): nur die Fläche tauschen
        result.ratio = fieldHa / areaInHa
        newPrice = basePrice * result.ratio
        result.mode = MODE.FIELD
    end

    -- Fachliche Regel 5 (Entscheidung B): Mindestpreis nur, wenn Vanilla > 0
    if basePrice > 0 and newPrice < FieldAreaPricing.MIN_PRICE then
        newPrice = FieldAreaPricing.MIN_PRICE
        result.minPriceApplied = true
    end

    result.finalPrice = newPrice
    return result
end

--- Modus inkl. Zusätze als kurzer Text
function FieldAreaPricing.getModeLabel(result)
    local label = tostring(result.mode)
    if result.clamped then
        label = label .. "+clamp"
    end
    if result.minPriceApplied then
        label = label .. "+min"
    end
    if result.tinyField then
        label = label .. "+tiny"
    end
    if result.pfPending then
        label = label .. "+pfWait"
    end
    return label
end

--- Vergleicht den aktuellen farmland.price mit dem Preis dieses Mods.
---@param farmland table Farmland-Objekt
---@param result table|nil Rechenergebnis aus computePrice()
---@return string kind "same" (gleich), "pf" (PF-Faktor), "conflict" (unerwartet), "none" (nicht vergleichbar)
---@return number|nil factor farmland.price / Preis dieses Mods
function FieldAreaPricing.classifyEndPrice(farmland, result)
    -- Client im Multiplayer: farmland.price ist der Preis des Servers; verglichen wird der
    -- eigene Endpreis vor der Übernahme
    local endPrice = farmland.price
    if result ~= nil and type(result.ownEndPrice) == "number" then
        endPrice = result.ownEndPrice
    end
    if result == nil or result.mode == FieldAreaPricing.MODE.FIXED
        or type(result.finalPrice) ~= "number" or type(endPrice) ~= "number" then
        return "none", nil
    end
    local factor = nil
    if result.finalPrice ~= 0 then
        factor = endPrice / result.finalPrice
    end
    if math.abs(endPrice - result.finalPrice) <= FieldAreaPricing.PRICE_TOLERANCE then
        return "same", factor
    end
    -- Mit PF und PF-Preisfaktor an ist eine Abweichung der gewollte PF-Faktor (Testfall 3).
    -- Ein echter Konflikt-Mod ist daneben nur über checkConflictMods() (Mod-Name) erkennbar.
    if FieldAreaPricing.pfDetected and FieldAreaPricing.keepsPfFactor() then
        return "pf", factor
    end
    return "conflict", factor
end

--- Wird nach Vanilla-updatePrice aufgerufen: neuen Preis setzen und Ergebnis cachen.
---@param farmland table Farmland-Objekt
---@return table result
function FieldAreaPricing.applyToFarmland(farmland)
    local MODE = FieldAreaPricing.MODE
    local id = farmland.id
    local basePrice = farmland.price

    -- Schutz vor Mehrfachanwendung: Falls Vanilla-updatePrice den Preis nicht neu gesetzt hat,
    -- steht hier noch unser alter Preis und würde erneut verkleinert. Dann den zuletzt bekannten
    -- Basispreis verwenden. Im Spiel bestätigt (Testfall 3b): Vanilla setzt den Preis bei jedem
    -- Aufruf neu – dieser Schutz greift im Normalfall nie und bleibt nur als Absicherung.
    local prev = id ~= nil and FieldAreaPricing.priceData[id] or nil
    if prev ~= nil and prev.mode ~= MODE.FIXED
        and type(basePrice) == "number" and type(prev.finalPrice) == "number"
        and type(prev.basePrice) == "number"
        and math.abs(prev.finalPrice - prev.basePrice) > FieldAreaPricing.PRICE_TOLERANCE
        and math.abs(basePrice - prev.finalPrice) <= 0.0001 then
        FieldAreaPricing.warnOnce("compound" .. tostring(id),
            "Farmland %s: updatePrice hat den Preis nicht neu berechnet (%.2f = unser letzter Preis) – verwende letzten Basispreis %.2f",
            tostring(id), basePrice, prev.basePrice)
        basePrice = prev.basePrice
    end

    local result = FieldAreaPricing.computePrice(farmland, basePrice)

    if result.mode ~= MODE.FIXED and result.mode ~= MODE.INVALID then
        farmland.price = result.finalPrice
    end

    if id ~= nil then
        FieldAreaPricing.priceData[id] = result
    end

    -- Vor Missionsstart nur cachen: beim Kartenladen fehlen Felder evtl. noch (CLAUDE.md)
    if FieldAreaPricing.isMissionStarted then
        if result.clamped then
            FieldAreaPricing.warnOnce("clamp" .. tostring(id),
                "Farmland %s: Feldfläche %.4f ha > Grundstücksfläche %.4f ha (Kartenfehler) – auf Grundstücksfläche begrenzt",
                tostring(id), result.unclampedFieldHa or 0, result.areaInHa or 0)
        end
        if result.mode == MODE.NO_AREA then
            FieldAreaPricing.warnOnce("noArea" .. tostring(id),
                "Farmland %s: areaInHa fehlt oder ist 0 – Vanilla-Preis bleibt", tostring(id))
        elseif result.mode == MODE.INVALID then
            FieldAreaPricing.warnOnce("invalid" .. tostring(id),
                "Farmland %s: kein gültiger Preis nach Vanilla-updatePrice (%s) – unverändert",
                tostring(id), tostring(basePrice))
        end
        if result.pfPending then
            FieldAreaPricing.startPfWait(string.format("Farmland %s", tostring(id)))
        end
        if not FieldAreaPricing.isBulkUpdate then
            -- Zeigt, wann das Spiel (oder ein anderer Mod) updatePrice selbst aufruft
            FieldAreaPricing.logDebug("updatePrice Farmland %s: Basis %s -> neu %s (%s, Feld %s ha, Quelle %s)",
                tostring(id), fmtNum(result.basePrice), fmtNum(result.finalPrice),
                FieldAreaPricing.getModeLabel(result), fmtNum(result.fieldHa, 4), result.source)
        end
    end

    return result
end

-- ============================================================================
-- HOOK: Farmland.updatePrice
-- Erst die Originalfunktion, dann self.price anpassen
-- ============================================================================

if Farmland ~= nil and Farmland.updatePrice ~= nil then
    Farmland.updatePrice = Utils.overwrittenFunction(Farmland.updatePrice, function(self, superFunc, ...)
        superFunc(self, ...)
        FieldAreaPricing.applyToFarmland(self)
    end)
    FieldAreaPricing.priceHookInstalled = true
else
    FieldAreaPricing.logError("Farmland.updatePrice nicht gefunden – Mod ist wirkungslos")
end

-- ============================================================================
-- PRECISION FARMING: PF-FAKTOR ABSCHALTEN (Einstellung PF-Preisfaktor aus)
-- Befund Testfall 3: PF ändert den Preis noch innerhalb desselben updatePrice-Aufrufs, nachdem
-- unser Hook gelaufen ist. PF liegt also außen um unseren Hook und hängt sich erst nach dem
-- Laden dieser Datei ein. PFs Code liegt nicht als Lua in der ZIP; der Ablauf ist aus dem Log
-- abgeleitet und im Spiel bestätigt (Testfall 3b: die Hülle fängt alle 89 Änderungen ab).
-- Deshalb legt sich der Mod beim Missionsstart ein zweites Mal um Farmland.updatePrice (gleiche
-- Funktion wie oben). Diese Hülle liegt dann außen um PF und setzt den Preis
-- zurück. Seit 0.2.0.0 wird sie bei aktivem PF immer installiert und prüft die Einstellung bei
-- jedem Aufruf, damit sich der PF-Faktor im laufenden Spiel umschalten lässt. Sie rechnet auf
-- jedem Rechner gleich, weil der Server die Einstellungen an alle Clients schickt.
-- Grundstücke, die als ohne Feld gelten (Regel 2, auch Feldanteil unter MIN_FIELD_SHARE),
-- kosten immer den Vanilla-Preis: Dort setzt die Hülle den PF-Faktor unabhängig von der
-- Einstellung zurück (Entscheidung des Nutzers, 14.12.2026). PF legt seinen Faktor sonst auf
-- Grundstücke mit einzelnen Feld-Pixeln, und Server und Client kamen dabei auf verschiedene
-- Faktoren.
-- ============================================================================

--- Gilt das Grundstück als ohne Feld (Regel 2)?
---@param result table|nil Rechenergebnis aus computePrice()
---@return boolean
function FieldAreaPricing.isNoFieldResult(result)
    local MODE = FieldAreaPricing.MODE
    return result ~= nil and (result.mode == MODE.NO_FIELD_VANILLA or result.mode == MODE.NO_FIELD_FACTOR)
end

--- Preis nach dem vollständigen updatePrice (inkl. PF) auf den Preis dieses Mods zurücksetzen.
--- Greift bei PF-Preisfaktor aus und bei Grundstücken ohne Feld, sonst tut sie nichts.
---@param farmland table Farmland-Objekt
---@return boolean restored true, wenn der Preis zurückgesetzt wurde
function FieldAreaPricing.restoreOwnPrice(farmland)
    local MODE = FieldAreaPricing.MODE
    local result = farmland.id ~= nil and FieldAreaPricing.priceData[farmland.id] or nil
    if FieldAreaPricing.keepsPfFactor() and not FieldAreaPricing.isNoFieldResult(result) then
        return false
    end
    if result == nil or result.mode == MODE.FIXED or result.mode == MODE.INVALID
        or type(result.finalPrice) ~= "number" or type(farmland.price) ~= "number" then
        return false
    end
    if math.abs(farmland.price - result.finalPrice) <= 0.0001 then
        return false
    end
    -- Client im Multiplayer: Preis des Servers schon übernommen – nicht zurücksetzen
    if result.serverPrice ~= nil then
        return false
    end

    -- Preis, den PF gesetzt hätte, merken (für Log, fapList und fapInspect)
    result.pfPrice = farmland.price
    farmland.price = result.finalPrice

    if FieldAreaPricing.isMissionStarted and not FieldAreaPricing.isBulkUpdate then
        FieldAreaPricing.logDebug("PF-Faktor abgeschaltet, Farmland %s: %s -> %s",
            tostring(farmland.id), fmtNum(result.pfPrice), fmtNum(result.finalPrice))
    end
    return true
end

function FieldAreaPricing.installPfOuterHook()
    if Farmland == nil or Farmland.updatePrice == nil then
        FieldAreaPricing.logError("Farmland.updatePrice nicht gefunden – PF-Faktor kann nicht abgeschaltet werden")
        return
    end
    if Farmland.updatePrice == FieldAreaPricing.pfOuterHookFunc then
        return -- liegt bereits außen
    end

    Farmland.updatePrice = Utils.overwrittenFunction(Farmland.updatePrice, function(self, superFunc, ...)
        superFunc(self, ...)
        FieldAreaPricing.restoreOwnPrice(self)
    end)
    FieldAreaPricing.pfOuterHookFunc = Farmland.updatePrice
    FieldAreaPricing.logInfo("Äußerer Hook um Farmland.updatePrice installiert – schaltet den PF-Faktor ab, "
        .. "solange die Einstellung PF-Preisfaktor aus ist, und immer bei Grundstücken ohne Feld")
end

-- ============================================================================
-- ALLE PREISE NEU BERECHNEN
-- ============================================================================

--- PF-Faktor in die Statistik aufnehmen (Anzahl, kleinster, größter Wert, Summe)
local function addPfFactor(stats, factor)
    if type(factor) ~= "number" then
        return
    end
    stats.pfCount = stats.pfCount + 1
    stats.pfSum = stats.pfSum + factor
    if stats.pfMin == nil or factor < stats.pfMin then
        stats.pfMin = factor
    end
    if stats.pfMax == nil or factor > stats.pfMax then
        stats.pfMax = factor
    end
end

--- Berechnet alle Farmland-Preise neu und prüft, ob ein anderer Mod den Preis nach uns verändert.
---@param reason string Anlass (für das Log)
---@return table|nil stats
function FieldAreaPricing.updateAllFarmlandPrices(reason)
    if g_farmlandManager == nil then
        FieldAreaPricing.logWarning("Neuberechnung (%s) nicht möglich: g_farmlandManager fehlt", tostring(reason))
        return nil
    end

    local MODE = FieldAreaPricing.MODE
    local tol = FieldAreaPricing.PRICE_TOLERANCE
    local pfOff = FieldAreaPricing.pfDetected and not FieldAreaPricing.keepsPfFactor()
    local stats = {
        total = 0, field = 0, noField = 0, tinyField = 0, fixed = 0, other = 0,
        clamped = 0, minPrice = 0, conflicts = 0, formulaDeviations = 0,
        pfCount = 0, pfSum = 0, pfMin = nil, pfMax = nil, pfFallback = 0, pfNoField = 0,
        sumBase = 0, sumOwn = 0, sumEnd = 0,
    }

    FieldAreaPricing.isBulkUpdate = true
    for _, farmland in pairs(g_farmlandManager:getFarmlands()) do
        stats.total = stats.total + 1

        if farmland.fixedPrice ~= nil then
            -- Fachliche Regel 4: gar nicht erst neu berechnen, nur für fapList erfassen
            if farmland.id ~= nil then
                FieldAreaPricing.priceData[farmland.id] = FieldAreaPricing.computePrice(farmland, farmland.price)
            end
        else
            farmland:updatePrice()
        end

        local result = farmland.id ~= nil and FieldAreaPricing.priceData[farmland.id] or nil
        if result ~= nil then
            if result.mode == MODE.FIELD then
                stats.field = stats.field + 1
            elseif result.mode == MODE.NO_FIELD_VANILLA or result.mode == MODE.NO_FIELD_FACTOR then
                stats.noField = stats.noField + 1
                if result.tinyField then
                    stats.tinyField = stats.tinyField + 1
                end
            elseif result.mode == MODE.FIXED then
                stats.fixed = stats.fixed + 1
            else
                stats.other = stats.other + 1
            end
            if result.clamped then
                stats.clamped = stats.clamped + 1
            end
            if result.minPriceApplied then
                stats.minPrice = stats.minPrice + 1
            end
            if type(result.formulaDeviation) == "number"
                and math.abs(result.formulaDeviation) > tol then
                stats.formulaDeviations = stats.formulaDeviations + 1
            end

            -- PF-Preisfaktor aus: Rückfall, falls der äußere Hook den PF-Faktor nicht
            -- abgefangen hat (PF ändert den Preis dann nicht über Farmland.updatePrice).
            -- Dann den Preis hier direkt zurücksetzen und im Log warnen.
            local noFieldResult = FieldAreaPricing.isNoFieldResult(result)
            if (pfOff or noFieldResult) and farmland.fixedPrice == nil and FieldAreaPricing.restoreOwnPrice(farmland) then
                stats.pfFallback = stats.pfFallback + 1
            end

            -- PF-Faktor erfassen und Konfliktprüfung: Hat ein Mod, der NACH uns läuft, den Preis
            -- verändert? Mit PF und PF-Preisfaktor an ist das der gewollte PF-Faktor
            -- (Testfall 3: 0,79-1,25), kein Konflikt.
            local kind, factor = FieldAreaPricing.classifyEndPrice(farmland, result)
            if noFieldResult and not pfOff then
                -- PF-Faktor auf Grundstück ohne Feld: immer abgeschaltet, eigene Zählung
                if type(result.pfPrice) == "number" and type(result.finalPrice) == "number"
                    and math.abs(result.pfPrice - result.finalPrice) > tol then
                    stats.pfNoField = stats.pfNoField + 1
                end
            elseif pfOff then
                if type(result.pfPrice) == "number" and type(result.finalPrice) == "number"
                    and result.finalPrice ~= 0 and math.abs(result.pfPrice - result.finalPrice) > tol then
                    addPfFactor(stats, result.pfPrice / result.finalPrice)
                end
            elseif kind == "pf" then
                addPfFactor(stats, factor)
            end
            if kind == "conflict" then
                stats.conflicts = stats.conflicts + 1
                if stats.conflicts <= FieldAreaPricing.MAX_CONFLICT_WARNINGS then
                    FieldAreaPricing.logWarning("Konflikt Farmland %s: FieldAreaPricing setzt %.2f, Endpreis ist %.2f – ein anderer Mod verändert den Preis danach",
                        tostring(farmland.id), result.finalPrice, farmland.price)
                end
            end

            if type(result.basePrice) == "number" then
                stats.sumBase = stats.sumBase + result.basePrice
            end
            if type(result.finalPrice) == "number" then
                stats.sumOwn = stats.sumOwn + result.finalPrice
            end
            if type(farmland.price) == "number" then
                stats.sumEnd = stats.sumEnd + farmland.price
            end
        end
    end
    FieldAreaPricing.isBulkUpdate = false

    FieldAreaPricing.logInfo("Preise neu berechnet (%s): %d Farmlands – Feld: %d, ohne Feld: %d (Feldanteil unter %.0f %%: %d), "
        .. "fest: %d, sonstige: %d, begrenzt: %d, Mindestpreis: %d",
        tostring(reason), stats.total, stats.field, stats.noField, FieldAreaPricing.MIN_FIELD_SHARE * 100,
        stats.tinyField, stats.fixed, stats.other,
        stats.clamped, stats.minPrice)
    FieldAreaPricing.logInfo("Summe aller Grundstückspreise: Vanilla %.0f -> FieldAreaPricing %.0f -> Endpreis %.0f",
        stats.sumBase, stats.sumOwn, stats.sumEnd)

    if FieldAreaPricing.pfDetected then
        local action = pfOff and "abgeschaltet (Einstellung aus)" or "beibehalten (Einstellung an)"
        if stats.pfCount > 0 then
            FieldAreaPricing.logInfo("PF-Faktor %s: %d Grundstücke, x%.4f bis x%.4f, Mittel x%.4f",
                action, stats.pfCount, stats.pfMin, stats.pfMax, stats.pfSum / stats.pfCount)
        else
            FieldAreaPricing.logInfo("PF-Faktor %s: PF hat keinen Preis verändert", action)
        end
        if stats.pfNoField > 0 then
            FieldAreaPricing.logInfo("PF-Faktor bei %d Grundstücken ohne Feld abgeschaltet (Vanilla-Preis, Regel 2)",
                stats.pfNoField)
        end
        if stats.pfFallback > 0 then
            FieldAreaPricing.logWarning("Äußerer Hook hat den PF-Faktor bei %d Grundstücken nicht abgefangen – "
                .. "Preis direkt zurückgesetzt. Spätere Preisänderungen durch PF werden evtl. nicht abgefangen.",
                stats.pfFallback)
        end
    end

    if stats.conflicts > 0 then
        FieldAreaPricing.logWarning("%d Farmland-Preise wurden nach FieldAreaPricing von einem anderen Mod verändert (Details: fapInspect <id>)",
            stats.conflicts)
    end
    if stats.formulaDeviations > 0 then
        FieldAreaPricing.logInfo("Hinweis: Bei %d Farmlands weicht der Vanilla-Preis von Hektarpreis x Fläche x priceFactor ab (Details: fapInspect <id>)",
            stats.formulaDeviations)
    end

    -- Multiplayer: Server schickt seine Preise, Client übernimmt die des Servers
    if FieldAreaPricing.isMissionStarted then
        if g_server ~= nil then
            FieldAreaPricing.broadcastPrices(reason)
        else
            FieldAreaPricing.applyServerPrices(reason)
        end
    end

    return stats
end

-- ============================================================================
-- PRECISION FARMING: WARTEN, BIS DIE FELDFLÄCHEN FERTIG SIND
-- Nur beim ersten Start eines neuen Spielstands nötig (siehe PF_PENDING_RATIO). Beim Laden
-- eines gespeicherten Spielstands sind PFs Werte beim Missionsstart fertig, dann wartet nichts.
-- ============================================================================

--- Hat PF für alle Grundstücke fertige Feldflächen? Fertig heißt: mindestens ein Grundstück hat
--- einen PF-Wert und keiner ist unplausibel groß.
---@return boolean ready
function FieldAreaPricing.arePfAreasReady()
    if g_farmlandManager == nil then
        return false
    end
    local anyPfArea = false
    for _, farmland in pairs(g_farmlandManager:getFarmlands()) do
        local details = FieldAreaPricing.getAreaDetails(farmland)
        if details.pfPending then
            return false
        end
        if details.pfArea ~= nil and details.pfArea > 0 then
            anyPfArea = true
        end
    end
    return anyPfArea
end

--- Nächste Prüfung einplanen. Timer.createOneshot(Zeit, Funktion): Einheit vermutlich
--- Millisekunden – ungeprüft, im Spiel testen.
local function schedulePfCheck(token)
    Timer.createOneshot(FieldAreaPricing.PF_WAIT_INTERVAL_MS, function()
        FieldAreaPricing.onPfWaitTimer(token)
    end)
end

--- Wartezeit starten (tut nichts, wenn sie schon läuft)
---@param reason string Anlass (für das Log)
function FieldAreaPricing.startPfWait(reason)
    if not FieldAreaPricing.pfDetected or FieldAreaPricing.pfWaitActive
        or not FieldAreaPricing.isMissionStarted then
        return
    end
    if Timer == nil or Timer.createOneshot == nil then
        FieldAreaPricing.warnOnce("noTimer",
            "Timer.createOneshot nicht gefunden – Preise werden nicht automatisch neu berechnet, wenn Precision Farming fertig ist (fapRecalc)")
        return
    end
    FieldAreaPricing.pfWaitActive = true
    FieldAreaPricing.pfWaitChecks = 0
    FieldAreaPricing.logInfo("Precision Farming: Feldflächen noch nicht fertig (%s) – vorerst Feldfläche der Karte, "
        .. "Neuberechnung, sobald PF fertig ist", tostring(reason))
    schedulePfCheck(FieldAreaPricing.pfWaitToken)
end

--- Timer: Ist PF fertig? Dann einmal alle Preise neu berechnen, sonst erneut prüfen.
---@param token number Zähler beim Einplanen; passt er nicht mehr, wurde die Karte entladen
function FieldAreaPricing.onPfWaitTimer(token)
    if token ~= FieldAreaPricing.pfWaitToken or not FieldAreaPricing.pfWaitActive
        or not FieldAreaPricing.isMissionStarted then
        return
    end
    FieldAreaPricing.pfWaitChecks = FieldAreaPricing.pfWaitChecks + 1
    local seconds = FieldAreaPricing.pfWaitChecks * FieldAreaPricing.PF_WAIT_INTERVAL_MS / 1000

    if FieldAreaPricing.arePfAreasReady() then
        FieldAreaPricing.pfWaitActive = false
        FieldAreaPricing.logInfo("Precision Farming: Feldflächen fertig (nach etwa %.0f s)", seconds)
        FieldAreaPricing.updateAllFarmlandPrices("Precision Farming fertig")
        return
    end

    if FieldAreaPricing.pfWaitChecks >= FieldAreaPricing.PF_WAIT_MAX_CHECKS then
        FieldAreaPricing.pfWaitActive = false
        FieldAreaPricing.logInfo("Precision Farming: Feldflächen nach %.0f s nicht fertig – Feldfläche der Karte bleibt, "
            .. "fapRecalc rechnet neu", seconds)
        return
    end

    schedulePfCheck(token)
end

-- ============================================================================
-- MULTIPLAYER: PREISE DES SERVERS
-- Der Server bucht den Preis, den der Client beim Kauf schickt (Testfall 5a). Auf dem
-- Gameserver (14.12.2026) rechneten Server und Client verschieden: PFs Feldfläche ist die
-- bewirtschaftete Fläche im Spielstand, PFs Faktor hängt an der Bodenkarte – beides hat der
-- Client nicht auf dem Stand des Servers. Deshalb schickt der Server nach jeder Neuberechnung
-- und beim Beitritt alle Preise (FieldAreaPricingPricesEvent), und der Client übernimmt sie.
-- Der Client rechnet weiter selbst (für fapList/fapInspect und als Vorschau, bis die Preise
-- des Servers da sind). Entscheidung des Nutzers, 14.12.2026.
-- ============================================================================

--- Server: Preise aller Grundstücke als Liste { {id, price}, ... }
---@return table prices
function FieldAreaPricing.collectPrices()
    local prices = {}
    if g_farmlandManager == nil then
        return prices
    end
    for _, farmland in pairs(g_farmlandManager:getFarmlands()) do
        if farmland.id ~= nil and type(farmland.price) == "number" then
            prices[#prices + 1] = { id = farmland.id, price = farmland.price }
        end
    end
    return prices
end

--- Server: Preise an alle Clients schicken (nach jeder Neuberechnung)
---@param reason string Anlass (für das Log)
function FieldAreaPricing.broadcastPrices(reason)
    if g_server == nil or FieldAreaPricingPricesEvent == nil then
        return
    end
    local prices = FieldAreaPricing.collectPrices()
    g_server:broadcastEvent(FieldAreaPricingPricesEvent.new(prices))
    FieldAreaPricing.logInfo("Preise an die Clients geschickt (%s): %d Grundstücke", tostring(reason), #prices)
end

--- Server: Preise an einen beitretenden Client schicken
---@param connection table
function FieldAreaPricing.sendPricesTo(connection)
    if g_server == nil or connection == nil or FieldAreaPricingPricesEvent == nil
        or not FieldAreaPricing.isMissionStarted then
        return
    end
    local prices = FieldAreaPricing.collectPrices()
    connection:sendEvent(FieldAreaPricingPricesEvent.new(prices))
    FieldAreaPricing.logInfo("Preise an beitretenden Client geschickt: %d Grundstücke", #prices)
end

--- Client: Preis des Servers für ein Grundstück übernehmen (eigenen Endpreis merken)
---@param farmland table
--- Den eigenen Endpreis gibt es nur einmal je Berechnung: Wurde der Preis des Servers auf dieses
--- Rechenergebnis schon angewendet (result.serverPrice gesetzt), bleibt result.ownEndPrice stehen.
---@return boolean differs true, wenn der Preis des Servers vom eigenen Endpreis abweicht
function FieldAreaPricing.applyServerPrice(farmland)
    local prices = FieldAreaPricing.serverPrices
    if prices == nil or farmland.id == nil then
        return false
    end
    local serverPrice = prices[farmland.id]
    if type(serverPrice) ~= "number" or type(farmland.price) ~= "number" then
        return false
    end
    local ownPrice = farmland.price
    local result = FieldAreaPricing.priceData[farmland.id]
    if result ~= nil then
        if result.serverPrice == nil or type(result.ownEndPrice) ~= "number" then
            result.ownEndPrice = farmland.price
        end
        ownPrice = result.ownEndPrice
        result.serverPrice = serverPrice
    end
    farmland.price = serverPrice
    return math.abs(ownPrice - serverPrice) > FieldAreaPricing.PRICE_TOLERANCE
end

--- Client: Preise des Servers auf alle Grundstücke anwenden
---@param reason string Anlass (für das Log)
function FieldAreaPricing.applyServerPrices(reason)
    if FieldAreaPricing.serverPrices == nil or g_farmlandManager == nil then
        return
    end
    local applied, differs, sumDiff = 0, 0, 0
    for _, farmland in pairs(g_farmlandManager:getFarmlands()) do
        if FieldAreaPricing.serverPrices[farmland.id] ~= nil then
            applied = applied + 1
            if FieldAreaPricing.applyServerPrice(farmland) then
                differs = differs + 1
                local result = FieldAreaPricing.priceData[farmland.id]
                if result ~= nil and type(result.ownEndPrice) == "number" then
                    sumDiff = sumDiff + (farmland.price - result.ownEndPrice)
                end
            end
        end
    end
    FieldAreaPricing.logInfo("Preise des Servers übernommen (%s): %d Grundstücke, %d weichen von der eigenen Rechnung ab "
        .. "(Summe der Abweichungen %.0f)", tostring(reason), applied, differs, sumDiff)
end

--- Client: Preise vom Server angekommen (beim Beitritt und nach jeder Neuberechnung des Servers)
---@param prices table Liste { {id, price}, ... }
function FieldAreaPricing.onServerPricesReceived(prices)
    if g_server ~= nil then
        return -- nur Richtung Client vorgesehen
    end
    local map = {}
    for _, entry in ipairs(prices) do
        map[entry.id] = entry.price
    end
    FieldAreaPricing.serverPrices = map
    if FieldAreaPricing.isMissionStarted then
        FieldAreaPricing.applyServerPrices("vom Server")
    else
        FieldAreaPricing.logInfo("Preise vom Server empfangen: %d Grundstücke – werden beim Missionsstart übernommen", #prices)
    end
end

--- Client: äußerste Hülle um Farmland.updatePrice. Nach jeder Berechnung gilt der Preis des
--- Servers, sobald er bekannt ist. Beim Missionsstart installiert, nach der PF-Hülle.
function FieldAreaPricing.installServerPriceHook()
    if g_server ~= nil or Farmland == nil or Farmland.updatePrice == nil then
        return
    end
    if Farmland.updatePrice == FieldAreaPricing.serverPriceHookFunc then
        return -- liegt bereits außen
    end
    Farmland.updatePrice = Utils.overwrittenFunction(Farmland.updatePrice, function(self, superFunc, ...)
        superFunc(self, ...)
        FieldAreaPricing.applyServerPrice(self)
    end)
    FieldAreaPricing.serverPriceHookFunc = Farmland.updatePrice
    FieldAreaPricing.logInfo("Client: Preise des Servers haben Vorrang vor der eigenen Rechnung")
end

-- ============================================================================
-- KONFLIKT-MODS
-- ============================================================================

function FieldAreaPricing.checkConflictMods()
    if g_modIsLoaded == nil then
        FieldAreaPricing.logDebug("g_modIsLoaded nicht verfügbar – Namensprüfung übersprungen")
        return
    end

    local found = 0
    local checked = {}
    for _, conflict in ipairs(FieldAreaPricing.KNOWN_CONFLICT_MODS) do
        table.insert(checked, conflict.modName)
        if g_modIsLoaded[conflict.modName] then
            found = found + 1
            FieldAreaPricing.logWarning("Konflikt-Mod erkannt: %s (%s) – überschreibt ebenfalls den Grundstückspreis. "
                .. "Das Ergebnis hängt von der Ladereihenfolge ab, siehe Konfliktprüfung nach Missionsstart.",
                conflict.title, conflict.modName)
        end
    end

    if found == 0 then
        FieldAreaPricing.logInfo("Keine bekannten Konflikt-Mods gefunden (geprüft: %s)", table.concat(checked, ", "))
    end
end

-- ============================================================================
-- PRECISION FARMING: KAUF-INFOBOX
-- PF überschreibt den Wert in der Kauf-Infobox asynchron.
-- Befund Testfall 3: PF zeigt dort bereits farmland.price (inkl. PF-Faktor) plus Preis je ha
-- Feldfläche, z. B. "24.311 € (73.050 € / ha)". Deshalb wird nur der Betrag verglichen; der
-- Text wird nur ersetzt, wenn der Betrag von farmland.price abweicht (sonst bleibt die
-- €/ha-Angabe von PF erhalten).
-- ============================================================================

--- Betrag am Anfang eines angezeigten Geldtexts als ganze Zahl, z. B.
--- "24.311 € (73.050 € / ha)" -> 24311. Nur der Teil vor "(" zählt; Tausender-Trennzeichen
--- und Währung werden ignoriert. Ein Text mit Nachkommastellen ergibt eine andere Zahl und
--- gilt damit als abweichend (dann wird ersetzt – sicherer Rückfall).
---@param text string|nil
---@return number|nil
local function parseShownAmount(text)
    if type(text) ~= "string" then
        return nil
    end
    local head = string.match(text, "^([^%(]*)") or text
    local digits = string.gsub(head, "%D", "")
    return tonumber(digits)
end

--- Nach PFs updateContextBox: angezeigten Preis prüfen und ggf. auf farmland.price setzen.
---@param pfSelf table PF additionalFieldBuyInfo-Instanz
function FieldAreaPricing.onPfContextBoxUpdated(pfSelf)
    local contextBox = pfSelf.lastContextBox
    local farmlandId = pfSelf.selectedFarmlandId
    if contextBox == nil or farmlandId == nil then
        return
    end

    local farmland = g_farmlandManager:getFarmlandById(farmlandId)
    if farmland == nil or type(farmland.price) ~= "number" then
        return
    end

    local valueEl = contextBox:getDescendantByName("farmlandValue")
    if valueEl == nil then
        return
    end

    local pfText = valueEl:getText()
    local ourText = g_i18n:formatMoney(farmland.price, 0, true, true)
    local isUnowned = farmland.farmId == FarmlandManager.NO_OWNER_FARM_ID

    -- Nur den Betrag vergleichen (ganze Euro, ±1 für Rundung), nicht den ganzen Text
    local shownAmount = parseShownAmount(pfText)
    local ownAmount = math.floor(farmland.price + 0.5)
    local amountMatches = shownAmount ~= nil and math.abs(shownAmount - ownAmount) <= 1

    local replaced = false
    if FieldAreaPricing.PF_INFOBOX_FIX and isUnowned and not amountMatches then
        valueEl:setText(ourText)
        replaced = true
    end

    -- Nur loggen, wenn sich der Zustand für dieses Farmland geändert hat
    local key = string.format("%s|%s|%s", tostring(pfText), tostring(ourText), tostring(replaced))
    if FieldAreaPricing.pfLastLog[farmlandId] ~= key then
        FieldAreaPricing.pfLastLog[farmlandId] = key
        if replaced then
            FieldAreaPricing.logInfo("PF-Infobox Farmland %d: Anzeige '%s' (Betrag %s) durch '%s' (farmland.price) ersetzt",
                farmlandId, tostring(pfText), tostring(shownAmount), tostring(ourText))
        else
            FieldAreaPricing.logDebug("PF-Infobox Farmland %d: PF zeigt '%s' (Betrag %s), farmland.price = %s, Betrag stimmt = %s, unbesessen = %s",
                farmlandId, tostring(pfText), tostring(shownAmount), tostring(ownAmount),
                tostring(amountMatches), tostring(isUnowned))
        end
    end
end

function FieldAreaPricing.installPfHook()
    if FieldAreaPricing.pfHookInstalled then
        return
    end

    -- PF liegt in einer isolierten Mod-Umgebung
    local pfEnv = _G.FS25_precisionFarming
    if pfEnv == nil or pfEnv.g_precisionFarming == nil then
        FieldAreaPricing.logInfo("Precision Farming nicht gefunden – Feldfläche aus field:getAreaHa()")
        return
    end
    FieldAreaPricing.pfDetected = true
    FieldAreaPricing.logInfo("Precision Farming erkannt – Feldfläche bevorzugt aus farmland.totalFieldArea, PF-Faktor laut Einstellung beim Missionsstart")

    local pfBuyInfo = pfEnv.g_precisionFarming.additionalFieldBuyInfo
    if pfBuyInfo == nil or pfBuyInfo.updateContextBox == nil then
        FieldAreaPricing.logWarning("PF additionalFieldBuyInfo nicht gefunden – Kauf-Infobox wird nicht angepasst")
        return
    end

    local origUpdateContextBox = pfBuyInfo.updateContextBox
    pfBuyInfo.updateContextBox = function(pfSelf, ...)
        origUpdateContextBox(pfSelf, ...)
        FieldAreaPricing.onPfContextBoxUpdated(pfSelf)
    end

    FieldAreaPricing.pfHookInstalled = true
    FieldAreaPricing.logInfo("PF-Kauf-Infobox-Hook installiert (PF_INFOBOX_FIX = %s)",
        tostring(FieldAreaPricing.PF_INFOBOX_FIX))
end

-- ============================================================================
-- DIAGNOSE: KAUF/VERKAUF (FarmlandStateEvent.run)
-- Ändert nichts am Ablauf, loggt nur auf dem Server-Lauf: Preis, Kontostand vorher/nachher.
-- Das Kauf-Event trägt den Preis: FarmlandStateEvent.new(id, farmId, price).
-- Im Spiel bestätigt (Testfälle 1, 2, 3, 6, Einzelspieler): event.price = gebuchter Betrag,
-- Buchung synchron, beim Verkauf Gutschrift = farmland.price. Im Multiplayer (Testfall 5a)
-- bucht der Server den Preis aus dem Event des Clients, in ganzen Euro.
-- ============================================================================

--- Daten vor dem Kauf/Verkauf sammeln
---@param event table FarmlandStateEvent
---@return table info
function FieldAreaPricing.collectPurchaseInfo(event)
    local info = {
        farmlandId = event.id,
        targetFarmId = event.farmId,
        eventPrice = event.price,  -- im Spiel bestätigt (Testfall 1): gebuchter Preis
    }
    info.isSale = event.farmId == FarmlandManager.NO_OWNER_FARM_ID

    local farmland = g_farmlandManager:getFarmlandById(event.id)
    if farmland ~= nil then
        info.ownerBefore = farmland.farmId
        info.priceBefore = farmland.price
    end

    -- Beim Kauf zahlt die Käufer-Farm, beim Verkauf bekommt der bisherige Besitzer das Geld
    -- (im Spiel bestätigt, Testfall 6)
    if info.isSale then
        info.moneyFarmId = info.ownerBefore
    else
        info.moneyFarmId = event.farmId
    end

    if info.moneyFarmId ~= nil then
        local farm = g_farmManager:getFarmById(info.moneyFarmId)
        if farm ~= nil then
            info.balanceBefore = farm:getBalance()
        end
    end

    info.result = FieldAreaPricing.priceData[event.id]
    return info
end

--- Daten nach dem Kauf/Verkauf vergleichen und loggen
---@param info table aus collectPurchaseInfo
function FieldAreaPricing.logPurchaseResult(info)
    local farmland = g_farmlandManager:getFarmlandById(info.farmlandId)
    local ownerAfter = farmland ~= nil and farmland.farmId or nil

    local balanceAfter = nil
    if info.moneyFarmId ~= nil then
        local farm = g_farmManager:getFarmById(info.moneyFarmId)
        if farm ~= nil then
            balanceAfter = farm:getBalance()
        end
    end

    local diff = nil
    if type(balanceAfter) == "number" and type(info.balanceBefore) == "number" then
        diff = balanceAfter - info.balanceBefore
    end

    local verdict
    local tol = FieldAreaPricing.PRICE_TOLERANCE
    if ownerAfter == info.ownerBefore then
        verdict = "kein Besitzwechsel (Kauf/Verkauf abgelehnt?)"
    elseif diff == nil then
        verdict = "Kontostand nicht lesbar"
    elseif math.abs(diff) < 0.0001 then
        verdict = "Kontostand unverändert – Buchung evtl. verzögert, Kontostand im Spiel prüfen"
    elseif type(info.priceBefore) == "number" and math.abs(math.abs(diff) - info.priceBefore) <= tol then
        verdict = "OK – Buchung entspricht farmland.price (FieldAreaPricing)"
    elseif info.result ~= nil and type(info.result.basePrice) == "number"
        and math.abs(math.abs(diff) - info.result.basePrice) <= tol then
        verdict = "ABWEICHUNG – es wurde der VANILLA-Preis gebucht"
    else
        local ratio = 0
        if type(info.priceBefore) == "number" and info.priceBefore ~= 0 then
            ratio = math.abs(diff) / info.priceBefore
        end
        verdict = string.format("ABWEICHUNG – Buchung %.2f statt %s (Verhältnis %.4f)",
            math.abs(diff), fmtNum(info.priceBefore), ratio)
    end

    local basePrice = info.result ~= nil and info.result.basePrice or nil
    -- Abweichung immer als Warnung, eine korrekte Buchung nur mit DEBUG
    local logFunc = FieldAreaPricing.logInfo
    if string.sub(verdict, 1, 2) ~= "OK" then
        logFunc = FieldAreaPricing.logWarning
    end
    logFunc("%s Farmland %s: Besitzer %s -> %s | Event-Preis %s | farmland.price %s | Vanilla %s | Kontostand Farm %s: %s -> %s (Differenz %s) => %s",
        info.isSale and "VERKAUF" or "KAUF",
        tostring(info.farmlandId), tostring(info.ownerBefore), tostring(ownerAfter),
        fmtNum(info.eventPrice), fmtNum(info.priceBefore), fmtNum(basePrice),
        tostring(info.moneyFarmId), fmtNum(info.balanceBefore), fmtNum(balanceAfter), fmtNum(diff),
        verdict)
end

if FarmlandStateEvent ~= nil and FarmlandStateEvent.run ~= nil then
    FarmlandStateEvent.run = Utils.overwrittenFunction(FarmlandStateEvent.run, function(self, superFunc, connection, ...)
        -- Server-Lauf einer Client-Anfrage: connection ist keine Server-Verbindung
        -- (im Einzelspieler bestätigt, Testfall 1: die Kauf-Zeile erscheint genau einmal)
        local info = nil
        if connection ~= nil and connection.getIsServer ~= nil and not connection:getIsServer() then
            info = FieldAreaPricing.collectPurchaseInfo(self)
        end

        superFunc(self, connection, ...)

        if info ~= nil then
            FieldAreaPricing.logPurchaseResult(info)
        end
    end)
else
    FieldAreaPricing.logWarning("FarmlandStateEvent.run nicht gefunden – Kauf-Diagnose deaktiviert")
end

-- ============================================================================
-- KONSOLENBEFEHLE
-- ============================================================================

--- Tabelle aller Farmlands ausgeben
---@return string summary
function FieldAreaPricing.printList()
    if g_farmlandManager == nil then
        return "g_farmlandManager nicht verfügbar"
    end

    -- Nach ID sortiert ausgeben
    local farmlands = {}
    for _, farmland in pairs(g_farmlandManager:getFarmlands()) do
        farmlands[#farmlands + 1] = farmland
    end
    local function byId(a, b)
        return (a.id or 0) < (b.id or 0)
    end
    table.sort(farmlands, byId)

    local printLine = FieldAreaPricing.printLine
    local pfOff = FieldAreaPricing.pfDetected and not FieldAreaPricing.keepsPfFactor()
    local pfState = "nicht aktiv"
    if FieldAreaPricing.pfDetected then
        pfState = pfOff and "Faktor abgeschaltet" or "Faktor beibehalten"
    end
    printLine("Farmland-Preise (NO_FIELD_MODE=%s, MIN_PRICE=%.2f, Hektarpreis=%s, PF: %s)",
        tostring(FieldAreaPricing.NO_FIELD_MODE), FieldAreaPricing.MIN_PRICE,
        fmtNum(getPricePerHa(), 0), pfState)
    printLine("%5s %5s %10s %10s %-5s %12s %12s %12s  %s",
        "ID", "Farm", "Grund ha", "Feld ha", "Quel", "Vanilla", "Neu", "Aktuell", "Modus")
    printLine(string.rep("-", 96))

    local conflicts = 0
    local pfChanged = 0
    local missing = 0
    for _, farmland in ipairs(farmlands) do
        local result = farmland.id ~= nil and FieldAreaPricing.priceData[farmland.id] or nil
        if result == nil then
            missing = missing + 1
            printLine("%5s %5s %10s   (noch nicht berechnet – fapRecalc ausführen)",
                tostring(farmland.id), tostring(farmland.farmId), fmtNum(farmland.areaInHa, 2))
        else
            local mark = ""
            local kind, factor = FieldAreaPricing.classifyEndPrice(farmland, result)
            if kind == "conflict" then
                mark = "  !KONFLIKT"
                conflicts = conflicts + 1
            elseif kind == "pf" then
                mark = "  PF x" .. fmtNum(factor, 4)
                pfChanged = pfChanged + 1
            elseif type(result.pfPrice) == "number" and type(result.finalPrice) == "number"
                and result.finalPrice ~= 0
                and math.abs(result.pfPrice - result.finalPrice) > FieldAreaPricing.PRICE_TOLERANCE then
                mark = "  PF aus (x" .. fmtNum(result.pfPrice / result.finalPrice, 4) .. ")"
                pfChanged = pfChanged + 1
            end
            if type(result.serverPrice) == "number" and type(result.ownEndPrice) == "number"
                and math.abs(result.serverPrice - result.ownEndPrice) > FieldAreaPricing.PRICE_TOLERANCE then
                mark = mark .. "  Server (eigen " .. fmtNum(result.ownEndPrice, 0) .. ")"
            end
            printLine("%5s %5s %10s %10s %-5s %12s %12s %12s  %s%s",
                tostring(farmland.id), tostring(farmland.farmId),
                fmtNum(farmland.areaInHa, 2), fmtNum(result.fieldHa, 2), tostring(result.source),
                fmtNum(result.basePrice, 0), fmtNum(result.finalPrice, 0), fmtNum(farmland.price, 0),
                FieldAreaPricing.getModeLabel(result), mark)
        end
    end

    printLine(string.rep("-", 96))
    printLine("%d Farmlands, %d ohne Berechnung, %d mit PF-Faktor, %d mit Konflikt. Farm 0 = niemand. Spalte Aktuell = farmland.price jetzt.",
        #farmlands, missing, pfChanged, conflicts)
    if pfChanged > 0 then
        printLine("PF x = PF-Faktor im Preis enthalten. PF aus (x) = PF hätte diesen Faktor gesetzt, abgeschaltet.")
    end

    return string.format("%d Farmlands gelistet (%d mit PF-Faktor, %d Konflikte)", #farmlands, pfChanged, conflicts)
end

function FieldAreaPricing:consoleList()
    return FieldAreaPricing.printList()
end

--- fapInspect: Hinweis, wenn ein Feld wegen zu kleinem Feldanteil nicht zählt
local function printTinyField(result)
    if result.tinyField and type(result.fieldShare) == "number" then
        FieldAreaPricing.printLine("   Feldanteil %s %% unter %s %% (MIN_FIELD_SHARE) -> gilt als ohne Feld",
            fmtNum(result.fieldShare * 100, 2), fmtNum(FieldAreaPricing.MIN_FIELD_SHARE * 100, 0))
    end
end

--- Rechenweg für ein Farmland ausgeben
---@param farmlandIdStr string Farmland-ID (Konsolenargumente kommen als Text)
function FieldAreaPricing:consoleInspect(farmlandIdStr)
    if farmlandIdStr == nil then
        return "Aufruf: fapInspect <farmlandId>"
    end
    local farmlandId = tonumber(farmlandIdStr)
    if farmlandId == nil then
        return "Ungültige Farmland-ID: " .. tostring(farmlandIdStr)
    end
    if g_farmlandManager == nil then
        return "g_farmlandManager nicht verfügbar"
    end
    local farmland = g_farmlandManager:getFarmlandById(farmlandId)
    if farmland == nil then
        return string.format("Farmland %d nicht gefunden", farmlandId)
    end

    local MODE = FieldAreaPricing.MODE
    local printLine = FieldAreaPricing.printLine
    local live = FieldAreaPricing.getAreaDetails(farmland)
    local result = FieldAreaPricing.priceData[farmlandId]

    printLine("=== Farmland %d ===", farmlandId)
    printLine("Besitzer (farmId):          %s (0 = niemand)", tostring(farmland.farmId))
    printLine("Grundstücksfläche areaInHa: %s ha", fmtNum(farmland.areaInHa, 4))
    printLine("priceFactor:                %s", fmtNum(farmland.priceFactor, 4))
    printLine("fixedPrice:                 %s", tostring(farmland.fixedPrice))
    printLine("Hektarpreis getPricePerHa:  %s", fmtNum(getPricePerHa(), 2))
    printLine("--- Feldfläche (Regel 1), aktueller Stand ---")
    printLine("Feld vorhanden:             %s", live.hasField and "ja" or "nein")
    printLine("PF totalFieldArea:          %s", live.pfArea ~= nil and (fmtNum(live.pfArea, 4) .. " ha") or "nil (PF nicht aktiv oder nicht gesetzt)")
    if live.pfPending then
        printLine("                            unplausibel (> %dx Grundstücksfläche): PF noch nicht fertig, nicht verwendet",
            FieldAreaPricing.PF_PENDING_RATIO)
    end
    printLine("Feld getAreaHa:             %s", live.fieldAreaHa ~= nil and (fmtNum(live.fieldAreaHa, 4) .. " ha") or "nil")
    printLine("verwendet:                  %s ha (Quelle %s)", fmtNum(live.fieldHa, 4), live.source)

    if result == nil then
        printLine("Noch kein Rechenergebnis – fapRecalc ausführen")
        return string.format("Farmland %d: noch nicht berechnet", farmlandId)
    end

    printLine("--- Rechenweg (letzte Berechnung) ---")
    printLine("1. Basispreis nach Vanilla-updatePrice: %s", fmtNum(result.basePrice))
    if result.formulaVanilla ~= nil then
        printLine("   Kontrolle: %s EUR/ha x %s ha x %s = %s (Abweichung %s)",
            fmtNum(result.pricePerHa), fmtNum(result.areaInHa, 4), fmtNum(result.priceFactor, 4),
            fmtNum(result.formulaVanilla), fmtNum(result.formulaDeviation))
    end

    if result.mode == MODE.FIXED then
        printLine("2. fixedPrice gesetzt -> Preis bleibt unverändert (Regel 4)")
    elseif result.mode == MODE.NO_AREA then
        printLine("2. areaInHa fehlt oder ist 0 -> Vanilla-Preis bleibt")
    elseif result.mode == MODE.INVALID then
        printLine("2. kein gültiger Basispreis -> unverändert")
    elseif result.mode == MODE.NO_FIELD_VANILLA then
        printTinyField(result)
        printLine("2. keine Feldfläche, NO_FIELD_MODE=vanilla -> Vanilla-Preis (Regel 2)")
    elseif result.mode == MODE.NO_FIELD_FACTOR then
        printTinyField(result)
        printLine("2. keine Feldfläche, NO_FIELD_MODE=factor -> %s x %s = %s (Regel 2)",
            fmtNum(result.basePrice), fmtNum(FieldAreaPricing.NO_FIELD_FACTOR, 2),
            fmtNum(result.basePrice * FieldAreaPricing.NO_FIELD_FACTOR))
    elseif result.mode == MODE.FIELD then
        if result.clamped then
            printLine("2. Feldfläche %s ha > Grundstücksfläche %s ha -> begrenzt auf %s ha (Regel 3)",
                fmtNum(result.unclampedFieldHa, 4), fmtNum(result.areaInHa, 4), fmtNum(result.fieldHa, 4))
        else
            printLine("2. Feldfläche %s ha (Quelle %s) <= Grundstücksfläche, keine Begrenzung",
                fmtNum(result.fieldHa, 4), tostring(result.source))
        end
        printLine("3. Verhältnis Feld/Grund = %s / %s = %s",
            fmtNum(result.fieldHa, 4), fmtNum(result.areaInHa, 4), fmtNum(result.ratio, 6))
        printLine("4. Neuer Preis = %s x %s = %s",
            fmtNum(result.basePrice), fmtNum(result.ratio, 6), fmtNum(result.basePrice * result.ratio))
        if type(result.pricePerHa) == "number" and type(result.priceFactor) == "number" then
            printLine("   Gegenprobe: %s EUR/ha x %s ha x %s = %s",
                fmtNum(result.pricePerHa), fmtNum(result.fieldHa, 4), fmtNum(result.priceFactor, 4),
                fmtNum(result.pricePerHa * result.fieldHa * result.priceFactor))
        end
    end

    if result.minPriceApplied then
        printLine("5. Mindestpreis MIN_PRICE = %s angewendet (Regel 5)", fmtNum(FieldAreaPricing.MIN_PRICE))
    end

    -- Precision Farming: PF-Faktor nach diesem Mod (Fachliche Regel 7)
    local kind, factor = FieldAreaPricing.classifyEndPrice(farmland, result)
    printLine("--- Precision Farming (Einstellung PF-Preisfaktor %s) ---", FieldAreaPricing.keepsPfFactor() and "an" or "aus")
    if not FieldAreaPricing.pfDetected then
        printLine("PF nicht aktiv")
    elseif FieldAreaPricing.isNoFieldResult(result) and type(result.pfPrice) == "number"
        and type(result.finalPrice) == "number" and result.finalPrice ~= 0 then
        printLine("PF-Faktor bei Grundstück ohne Feld abgeschaltet: PF hätte %s gesetzt (x%s), zurückgesetzt auf %s",
            fmtNum(result.pfPrice), fmtNum(result.pfPrice / result.finalPrice, 4), fmtNum(result.finalPrice))
    elseif FieldAreaPricing.keepsPfFactor() then
        if kind == "pf" then
            printLine("PF-Faktor beibehalten: %s / %s = x%s",
                fmtNum(result.ownEndPrice or farmland.price), fmtNum(result.finalPrice), fmtNum(factor, 4))
        else
            printLine("PF hat den Preis nicht verändert")
        end
    elseif type(result.pfPrice) == "number" and type(result.finalPrice) == "number" and result.finalPrice ~= 0 then
        printLine("PF-Faktor abgeschaltet: PF hätte %s gesetzt (x%s), zurückgesetzt auf %s",
            fmtNum(result.pfPrice), fmtNum(result.pfPrice / result.finalPrice, 4), fmtNum(result.finalPrice))
    else
        printLine("PF hat den Preis nicht verändert (PF-Faktor abgeschaltet)")
    end

    if type(result.serverPrice) == "number" then
        printLine("Preis des Servers (Multiplayer): %s, eigene Rechnung: %s",
            fmtNum(result.serverPrice), fmtNum(result.ownEndPrice))
    end

    printLine("--- Ergebnis ---")
    printLine("Neuer Preis (FieldAreaPricing): %s  [%s]", fmtNum(result.finalPrice), FieldAreaPricing.getModeLabel(result))
    printLine("Aktueller farmland.price:       %s", fmtNum(farmland.price))

    if kind == "conflict" then
        printLine("!! KONFLIKT: farmland.price weicht ab – ein anderer Mod verändert den Preis nach FieldAreaPricing")
    end
    if live.source ~= result.source or math.abs((live.fieldHa or 0) - ((result.area and result.area.fieldHa) or 0)) > 0.0001 then
        printLine("Hinweis: Flächenwerte haben sich seit der letzten Berechnung geändert -> fapRecalc ausführen")
    end

    return string.format("Farmland %d: Vanilla %s -> neu %s (%s)",
        farmlandId, fmtNum(result.basePrice), fmtNum(result.finalPrice), FieldAreaPricing.getModeLabel(result))
end

function FieldAreaPricing:consoleRecalc()
    local stats = FieldAreaPricing.updateAllFarmlandPrices("Konsole fapRecalc")
    if stats == nil then
        return "Neuberechnung nicht möglich"
    end
    FieldAreaPricing.printLine("Hinweis: fapRecalc wirkt nur auf diesem Rechner. Im Multiplayer auf allen Rechnern ausführen oder neu laden.")
    return string.format("%d Farmlands neu berechnet (Feld %d, ohne Feld %d, fest %d, PF-Faktor %d, Konflikte %d)",
        stats.total, stats.field, stats.noField, stats.fixed, stats.pfCount, stats.conflicts)
end

function FieldAreaPricing.registerConsoleCommands()
    if FieldAreaPricing.consoleCommandsRegistered then
        return
    end
    -- addConsoleCommand(name, beschreibung, funktionsname, ziel[, argumente])
    addConsoleCommand("fapList", "FieldAreaPricing: alle Farmlands mit Flaeche, Feldflaeche und Preisen", "consoleList", FieldAreaPricing)
    addConsoleCommand("fapInspect", "FieldAreaPricing: Rechenweg fuer ein Farmland", "consoleInspect", FieldAreaPricing, "farmlandId")
    addConsoleCommand("fapRecalc", "FieldAreaPricing: alle Farmland-Preise neu berechnen", "consoleRecalc", FieldAreaPricing)
    FieldAreaPricing.consoleCommandsRegistered = true
    FieldAreaPricing.logInfo("Konsolenbefehle registriert: fapList, fapInspect <farmlandId>, fapRecalc")
end

function FieldAreaPricing.unregisterConsoleCommands()
    if not FieldAreaPricing.consoleCommandsRegistered then
        return
    end
    removeConsoleCommand("fapList")
    removeConsoleCommand("fapInspect")
    removeConsoleCommand("fapRecalc")
    FieldAreaPricing.consoleCommandsRegistered = false
end

-- ============================================================================
-- LIFECYCLE
-- ============================================================================

--- Karte geladen: Konstanten loggen, Konflikte prüfen, Konsole und PF-Hook.
--- Die Einstellungen kommen erst danach (Server: aus dem Spielstand, Client: vom Server) und
--- werden beim Missionsstart geloggt.
function FieldAreaPricing.onLoadMapFinished()
    FieldAreaPricing.logInfo("Konstanten: NO_FIELD_MODE=%s, NO_FIELD_FACTOR=%.2f, MIN_FIELD_SHARE=%.2f, MIN_PRICE=%.2f, DEBUG=%s, PF_INFOBOX_FIX=%s",
        tostring(FieldAreaPricing.NO_FIELD_MODE), FieldAreaPricing.NO_FIELD_FACTOR,
        FieldAreaPricing.MIN_FIELD_SHARE, FieldAreaPricing.MIN_PRICE,
        tostring(FieldAreaPricing.DEBUG), tostring(FieldAreaPricing.PF_INFOBOX_FIX))

    FieldAreaPricing.checkConflictMods()
    FieldAreaPricing.registerConsoleCommands()
    FieldAreaPricing.installPfHook()
end

--- Mission gestartet: Farmlands und Felder sind vollständig geladen
--- (im Spiel bestätigt, Testfall 1)
function FieldAreaPricing.onStartMission()
    FieldAreaPricing.isMissionStarted = true
    FieldAreaPricing.logInfo("Einstellungen beim Missionsstart: %s", FieldAreaPricing.getSettingsText())
    -- PF hat sich zu diesem Zeitpunkt schon um updatePrice gelegt (Testfall 3: PF-Faktor war
    -- bei der Neuberechnung zum Missionsstart bereits wirksam). Erst jetzt die äußere Hülle.
    -- Sie wird bei aktivem PF immer installiert und greift nur bei PF-Preisfaktor aus.
    if FieldAreaPricing.pfDetected then
        FieldAreaPricing.installPfOuterHook()
    end
    -- Client: Preise des Servers liegen außen, damit sie nach jeder Berechnung gelten
    FieldAreaPricing.installServerPriceHook()
    FieldAreaPricing.updateAllFarmlandPrices("Missionsstart")
    -- Neuer Spielstand mit PF: PF hat die Feldflächen evtl. noch nicht berechnet
    if FieldAreaPricing.pfDetected and not FieldAreaPricing.arePfAreasReady() then
        FieldAreaPricing.startPfWait("Missionsstart")
    end
    if FieldAreaPricing.DEBUG then
        FieldAreaPricing.printList()
    end
end

--- Karte wird entladen: aufräumen
function FieldAreaPricing.onDeleteMap()
    FieldAreaPricing.unregisterConsoleCommands()
    FieldAreaPricing.priceData = {}
    FieldAreaPricing.isMissionStarted = false
    FieldAreaPricing.isBulkUpdate = false
    FieldAreaPricing.warnedKeys = {}
    FieldAreaPricing.pfLastLog = {}
    FieldAreaPricing.pfHookInstalled = false
    FieldAreaPricing.pfDetected = false
    -- Laufende Wartezeit beenden: ein noch geplanter Timer findet dann einen anderen Zähler
    FieldAreaPricing.pfWaitActive = false
    FieldAreaPricing.pfWaitChecks = 0
    FieldAreaPricing.pfWaitToken = FieldAreaPricing.pfWaitToken + 1
    FieldAreaPricing.serverPrices = nil
    -- Einstellungen gehören zum Spielstand bzw. Server: beim nächsten Laden neu setzen
    FieldAreaPricing.resetSettings()
    -- pfOuterHookFunc bleibt: installPfOuterHook() erkennt daran, ob die Hülle noch außen liegt
end

BaseMission.loadMapFinished = Utils.appendedFunction(BaseMission.loadMapFinished, FieldAreaPricing.onLoadMapFinished)
FSBaseMission.onStartMission = Utils.appendedFunction(FSBaseMission.onStartMission, FieldAreaPricing.onStartMission)
BaseMission.delete = Utils.appendedFunction(BaseMission.delete, FieldAreaPricing.onDeleteMap)

FieldAreaPricing.logAlways("Mod geladen (Version %s, Mod-Name %s) – Preis-Hook Farmland.updatePrice: %s",
    getModVersion(), tostring(FieldAreaPricing.modName),
    FieldAreaPricing.priceHookInstalled and "aktiv" or "FEHLT")

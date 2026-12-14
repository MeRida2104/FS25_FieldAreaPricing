--[[
    FieldAreaPricingSettings.lua
    FS25_FieldAreaPricing – Einstellungen: Menü, Speichern/Laden, Abgleich im Multiplayer.

    Einstellung (Wert und Wirkung auf den Preis: FieldAreaPricing.lua, Abschnitt EINSTELLUNGEN):
      - PF-Preisfaktor an/aus (Fachliche Regel 7)
    Grundstücke ohne Feld haben bewusst keine Einstellung (Entscheidung des Nutzers, 14.12.2026);
    dafür gilt die Konstante NO_FIELD_MODE in FieldAreaPricing.lua.

    Ablauf:
      - Der Server (auch Einzelspieler und Host) lädt den Wert beim Laden des Spielstands aus
        fieldAreaPricing.xml und speichert ihn mit dem Spielstand.
      - Tritt ein Client bei, schickt ihm der Server den Wert (FieldAreaPricingSettingsEvent).
        Kommt er nach dem Missionsstart des Clients an, rechnet der Client alle Preise neu.
      - Änderung im Menü:
          Server/Host: sofort übernehmen und an alle Clients schicken.
          Client: Wunsch an den Server schicken, lokal nichts ändern. Der Server prüft, ob der
          Spieler Admin ist, übernimmt den Wert und schickt ihn an alle Clients (auch an den
          Absender). Ist er kein Admin, schickt der Server ihm den geltenden Wert zurück.
      Grund: Der Server bucht den Preis, den der Client schickt (Testfall 5a). Ein Client mit
      anderer Einstellung würde einen falschen Preis zahlen.
      - Zusätzlich schickt der Server beim Beitritt und nach jeder Neuberechnung alle Preise
        (FieldAreaPricingPricesEvent); der Client übernimmt sie.

    Im Spiel bestätigt (Testfall 8, 14.12.2026, Version 0.2.0.0, damals noch mit zweiter
    Einstellung "Grundstücke ohne Feld"; laut Nutzer, Screenshot des Menüs):
      - Abschnitt "Feldflächen-Preise" in den Spieleinstellungen mit Ein/Aus-Schalter, deutsche
        Texte und Tooltip korrekt (16:9)
      - PF-Preisfaktor aus -> Farmland 1 kostet 19.968 € (wie Testfall 3b)
      - Übrige Punkte von Testfall 8 (Speichern/Laden, Multiplayer) laut Nutzer erfolgreich
    Ohne Precision Farming ist der Abschnitt seit 1.0.0.0 ausgeblendet (Wunsch des Nutzers,
    14.12.2026; vorher ausgegraut, im Spiel bestätigt). Ausblenden: ungeprüft – im Spiel testen.
    Weiterhin ungeprüft: andere Seitenverhältnisse.
]]

FieldAreaPricingSettings = {}

FieldAreaPricingSettings.SAVE_FILE = "fieldAreaPricing.xml"
FieldAreaPricingSettings.XML_ROOT = "fieldAreaPricing"
FieldAreaPricingSettings.XML_KEY_PF = "fieldAreaPricing.settings#pfPriceFactor"

-- Zustände eines Ein/Aus-Schalters
local STATE_OFF = 1
local STATE_ON = 2

FieldAreaPricingSettings.xmlSchema = nil
FieldAreaPricingSettings.uiInitialized = false
FieldAreaPricingSettings.clonedControls = {} -- für den FocusManager, in Anzeige-Reihenfolge
FieldAreaPricingSettings.pfContainer = nil
FieldAreaPricingSettings.sectionVisible = nil -- zuletzt gesetzte Sichtbarkeit (nil = noch nie)
FieldAreaPricingSettings.pfControl = nil

-- ============================================================================
-- NETZWERK-EVENT
-- Trägt die Einstellung PF-Preisfaktor. Richtung Server = Änderungswunsch eines Clients,
-- Richtung Client = geltender Wert des Servers.
-- ============================================================================

FieldAreaPricingSettingsEvent = {}
local FieldAreaPricingSettingsEvent_mt = Class(FieldAreaPricingSettingsEvent, Event)
InitEventClass(FieldAreaPricingSettingsEvent, "FieldAreaPricingSettingsEvent")

function FieldAreaPricingSettingsEvent.emptyNew()
    return Event.new(FieldAreaPricingSettingsEvent_mt)
end

---@param pfPriceFactor boolean
function FieldAreaPricingSettingsEvent.new(pfPriceFactor)
    local self = FieldAreaPricingSettingsEvent.emptyNew()
    self.pfPriceFactor = pfPriceFactor ~= false
    return self
end

function FieldAreaPricingSettingsEvent:writeStream(streamId, connection)
    streamWriteInt32(streamId, self.pfPriceFactor and STATE_ON or STATE_OFF)
end

function FieldAreaPricingSettingsEvent:readStream(streamId, connection)
    self.pfPriceFactor = streamReadInt32(streamId) ~= STATE_OFF
    self:run(connection)
end

function FieldAreaPricingSettingsEvent:run(connection)
    FieldAreaPricingSettings.onEventReceived(self, connection)
end

-- ============================================================================
-- NETZWERK-EVENT: PREISE DES SERVERS
-- Nur Richtung Client. Trägt für jedes Grundstück ID und Preis des Servers (siehe
-- FieldAreaPricing.lua, Abschnitt MULTIPLAYER: PREISE DES SERVERS).
-- ============================================================================

FieldAreaPricingPricesEvent = {}
local FieldAreaPricingPricesEvent_mt = Class(FieldAreaPricingPricesEvent, Event)
InitEventClass(FieldAreaPricingPricesEvent, "FieldAreaPricingPricesEvent")

function FieldAreaPricingPricesEvent.emptyNew()
    return Event.new(FieldAreaPricingPricesEvent_mt)
end

---@param prices table Liste { {id, price}, ... }
function FieldAreaPricingPricesEvent.new(prices)
    local self = FieldAreaPricingPricesEvent.emptyNew()
    self.prices = prices
    return self
end

function FieldAreaPricingPricesEvent:writeStream(streamId, connection)
    streamWriteInt32(streamId, #self.prices)
    for _, entry in ipairs(self.prices) do
        streamWriteInt32(streamId, entry.id)
        streamWriteFloat32(streamId, entry.price)
    end
end

function FieldAreaPricingPricesEvent:readStream(streamId, connection)
    local count = streamReadInt32(streamId)
    self.prices = {}
    for i = 1, count do
        local id = streamReadInt32(streamId)
        local price = streamReadFloat32(streamId)
        self.prices[i] = { id = id, price = price }
    end
    self:run(connection)
end

function FieldAreaPricingPricesEvent:run(connection)
    FieldAreaPricing.onServerPricesReceived(self.prices)
end

-- ============================================================================
-- ABGLEICH SERVER <-> CLIENTS
-- ============================================================================

--- Geltenden Wert an eine Verbindung schicken
---@param connection table
function FieldAreaPricingSettings.sendCurrentTo(connection)
    connection:sendEvent(FieldAreaPricingSettingsEvent.new(FieldAreaPricing.settings.pfPriceFactor))
end

--- Geltenden Wert an alle Clients schicken
function FieldAreaPricingSettings.broadcastCurrent()
    g_server:broadcastEvent(FieldAreaPricingSettingsEvent.new(FieldAreaPricing.settings.pfPriceFactor))
end

--- Event angekommen
---@param event table FieldAreaPricingSettingsEvent
---@param connection table
function FieldAreaPricingSettings.onEventReceived(event, connection)
    if g_server ~= nil then
        -- Server: Änderungswunsch eines Clients. Nur Admins
        local isAdmin = connection:getIsServer()
            or g_currentMission.userManager:getIsConnectionMasterUser(connection)
        if not isAdmin then
            FieldAreaPricing.logInfo("Einstellungsänderung eines Clients abgelehnt, kein Admin (gewünscht: PF-Preisfaktor %s) – geltender Wert zurückgeschickt",
                event.pfPriceFactor and "an" or "aus")
            FieldAreaPricingSettings.sendCurrentTo(connection)
            return
        end
        FieldAreaPricing.setSettings(event.pfPriceFactor, "Admin im Multiplayer")
        FieldAreaPricingSettings.broadcastCurrent()
        FieldAreaPricingSettings.refreshUi()
    else
        -- Client: geltender Wert vom Server (beim Beitritt oder nach einer Änderung)
        FieldAreaPricing.setSettings(event.pfPriceFactor, "vom Server")
        FieldAreaPricingSettings.refreshUi()
    end
end

--- Änderung aus dem Menü
---@param pfPriceFactor boolean
function FieldAreaPricingSettings.requestChange(pfPriceFactor)
    if g_server ~= nil then
        -- Einzelspieler, Host: sofort übernehmen und an alle Clients schicken
        FieldAreaPricing.setSettings(pfPriceFactor, "Einstellungsmenü")
        FieldAreaPricingSettings.broadcastCurrent()
        FieldAreaPricingSettings.refreshUi()
    elseif g_client ~= nil then
        -- Client: nur den Wunsch schicken, der Server entscheidet
        g_client:getServerConnection():sendEvent(FieldAreaPricingSettingsEvent.new(pfPriceFactor))
        FieldAreaPricing.logInfo("Einstellungsänderung an den Server geschickt (PF-Preisfaktor %s) – gilt erst nach Bestätigung durch den Server",
            pfPriceFactor and "an" or "aus")
    end
end

--- Server: Wert an einen beitretenden Client schicken
function FieldAreaPricingSettings.onSendInitialClientState(_, connection)
    if g_server == nil or connection == nil then
        return
    end
    FieldAreaPricingSettings.sendCurrentTo(connection)
    FieldAreaPricing.logInfo("Einstellungen an beitretenden Client geschickt: %s", FieldAreaPricing.getSettingsText())
    FieldAreaPricing.sendPricesTo(connection)
end

-- ============================================================================
-- SPIELSTAND
-- Nur der Server liest und schreibt. Clients bekommen den Wert vom Server.
-- Spielstände aus 0.2.0.0 enthalten zusätzlich settings#noFieldPercent. Das Attribut wird
-- nicht mehr gelesen und verschwindet beim nächsten Speichern (XMLFile.create legt die Datei
-- neu an).
-- ============================================================================

function FieldAreaPricingSettings.registerXmlSchema()
    if FieldAreaPricingSettings.xmlSchema ~= nil then
        return
    end
    local schema = XMLSchema.new(FieldAreaPricingSettings.XML_ROOT)
    schema:register(XMLValueType.BOOL, FieldAreaPricingSettings.XML_KEY_PF,
        "PF-Preisfaktor an (true) oder aus (false)")
    FieldAreaPricingSettings.xmlSchema = schema
end

--- Pfad der Einstellungsdatei im Spielstand, nil wenn unbekannt
local function getSavegameFilePath()
    if g_currentMission == nil or g_currentMission.missionInfo == nil then
        return nil
    end
    local savegameDir = g_currentMission.missionInfo.savegameDirectory
    if savegameDir == nil then
        return nil
    end
    return savegameDir .. "/" .. FieldAreaPricingSettings.SAVE_FILE
end

function FieldAreaPricingSettings.loadFromSavegame()
    if g_server == nil then
        return
    end

    local path = getSavegameFilePath()
    if path == nil then
        FieldAreaPricing.setSettings(FieldAreaPricing.DEFAULT_PF_PRICE_FACTOR,
            "kein Spielstand-Ordner, Standardwerte")
        return
    end

    FieldAreaPricingSettings.registerXmlSchema()
    local xmlFile = XMLFile.loadIfExists("fieldAreaPricing", path, FieldAreaPricingSettings.xmlSchema)
    if xmlFile == nil then
        FieldAreaPricing.setSettings(FieldAreaPricing.DEFAULT_PF_PRICE_FACTOR,
            "keine " .. FieldAreaPricingSettings.SAVE_FILE .. " im Spielstand, Standardwerte")
        return
    end

    local pfPriceFactor = xmlFile:getValue(FieldAreaPricingSettings.XML_KEY_PF,
        FieldAreaPricing.DEFAULT_PF_PRICE_FACTOR)
    xmlFile:delete()

    FieldAreaPricing.setSettings(pfPriceFactor, "Spielstand")
end

function FieldAreaPricingSettings.saveToSavegame()
    if g_server == nil then
        return
    end

    local path = getSavegameFilePath()
    if path == nil then
        FieldAreaPricing.logWarning("Spielstand-Ordner unbekannt – Einstellungen nicht gespeichert")
        return
    end

    FieldAreaPricingSettings.registerXmlSchema()
    local xmlFile = XMLFile.create("fieldAreaPricing", path, FieldAreaPricingSettings.XML_ROOT,
        FieldAreaPricingSettings.xmlSchema)
    if xmlFile == nil then
        FieldAreaPricing.logError("%s konnte nicht angelegt werden – Einstellungen nicht gespeichert", tostring(path))
        return
    end

    xmlFile:setValue(FieldAreaPricingSettings.XML_KEY_PF, FieldAreaPricing.settings.pfPriceFactor)
    xmlFile:save()
    xmlFile:delete()

    FieldAreaPricing.logInfo("Einstellungen im Spielstand gespeichert (%s): %s",
        FieldAreaPricingSettings.SAVE_FILE, FieldAreaPricing.getSettingsText())
end

-- ============================================================================
-- MENÜ
-- Eigener Abschnitt am Ende der Spieleinstellungen, geklont aus vorhandenen Elementen.
-- Nicht auf dem Dedicated Server.
-- ============================================================================

--- Layout der Spieleinstellungen (Liste der Einträge), nil wenn nicht vorhanden
local function getSettingsLayout()
    if g_inGameMenu == nil or g_inGameMenu.pageSettings == nil then
        return nil
    end
    return g_inGameMenu.pageSettings.gameSettingsLayout
end

--- Einem geklonten Element und allen Kindern neue, eindeutige Fokus-IDs geben.
--- Ein Klon trägt sonst die IDs der Vorlage, und die Steuerung springt zum Original.
local function assignFocusIds(root)
    local pending = { root }
    while #pending > 0 do
        local element = table.remove(pending)
        if element ~= nil then
            element.focusId = FocusManager:serveAutoFocusId()
            for _, child in ipairs(element.elements or {}) do
                pending[#pending + 1] = child
            end
        end
    end
end

--- Vorlagen in den Spieleinstellungen suchen: eine Abschnitts-Überschrift und eine Zeile mit
--- Ein/Aus-Schalter (ersatzweise mit Auswahl). Eine Zeile ist ein Bitmap-Container, dessen
--- erstes Kind das Bedienelement ist.
---@return table found { header, binary, multiText }, fehlende Einträge sind nil
local function findTemplates(layout)
    local found = {}
    for _, element in ipairs(layout.elements) do
        if found.header == nil and element.name == "sectionHeader" then
            found.header = element
        end
        local control = element.typeName == "Bitmap" and element.elements[1] or nil
        local controlType = control ~= nil and control.typeName or nil
        if controlType == "BinaryOption" then
            found.binary = found.binary or element
        elseif controlType == "MultiTextOption" then
            found.multiText = found.multiText or element
        end
        if found.header ~= nil and found.binary ~= nil then
            break
        end
    end
    return found
end

--- Menü-Callback: PF-Preisfaktor (state 1 = aus, 2 = an)
function FieldAreaPricingSettings.onPfPriceFactorChanged(_, state)
    FieldAreaPricingSettings.requestChange(state ~= STATE_OFF)
end

--- Texte und Callback an die Elemente hängen (neu geklont oder wiederverwendet)
---@param header table Abschnitts-Überschrift
---@param pfContainer table Zeile PF-Preisfaktor
function FieldAreaPricingSettings.bindControls(header, pfContainer)
    -- Aufbau einer Zeile: elements[1] = Auswahl, elements[2] = Beschriftung;
    -- Tooltip = erstes Kind der Auswahl
    local pfControl = pfContainer.elements[1]

    header:setText(g_i18n:getText("fap_settings_section"))

    pfContainer.elements[2]:setText(g_i18n:getText("fap_settings_pfFactor"))
    pfControl.elements[1]:setText(g_i18n:getText("fap_settings_pfFactor_tooltip"))
    if not pfContainer.fapIsBinary then
        -- Rückfall ohne Ein/Aus-Vorlage: Auswahl mit zwei Texten
        local offText = g_i18n:getText("ui_off")
        local onText = g_i18n:getText("ui_on")
        pfControl:setTexts({ offText, onText })
    end
    -- Kein setState hier: ein Ein/Aus-Schalter hat beim Laden noch keine Größe.
    -- Den Zustand setzt syncUi(), wenn die Einstellungsseite geöffnet wird.
    pfControl.onClickCallback = FieldAreaPricingSettings.onPfPriceFactorChanged

    FieldAreaPricingSettings.pfContainer = pfContainer
    FieldAreaPricingSettings.sectionVisible = nil
    FieldAreaPricingSettings.pfControl = pfControl
    FieldAreaPricingSettings.clonedControls = { header, pfContainer }
    FieldAreaPricingSettings.uiInitialized = true
end

function FieldAreaPricingSettings.initGui()
    if g_dedicatedServer ~= nil then
        return
    end

    local scrollPanel = getSettingsLayout()
    if scrollPanel == nil then
        FieldAreaPricing.logWarning("Einstellungsseite des Spiels nicht gefunden – kein Einstellungsmenü, es gilt der Wert aus Spielstand bzw. vom Server")
        return
    end

    -- Schon vorhanden? Falls das Spiel das Menü beim erneuten Laden eines Spielstands
    -- weiterverwendet (ungeprüft), sonst stünde der Abschnitt doppelt da. Dann nur neu verbinden.
    local existing = {}
    for _, element in pairs(scrollPanel.elements) do
        if element.fapSettingsKey ~= nil then
            existing[element.fapSettingsKey] = element
        end
    end
    if existing.header ~= nil and existing.pf ~= nil then
        FieldAreaPricingSettings.bindControls(existing.header, existing.pf)
        FieldAreaPricing.logInfo("Einstellungsmenü schon vorhanden (Spielstand erneut geladen) – Einträge wiederverwendet")
        return
    end

    local templates = findTemplates(scrollPanel)
    local rowTemplate = templates.binary or templates.multiText
    if templates.header == nil or rowTemplate == nil then
        FieldAreaPricing.logWarning("Vorlagen in den Spieleinstellungen nicht gefunden – kein Einstellungsmenü, es gilt der Wert aus Spielstand bzw. vom Server")
        return
    end

    -- Überschrift
    local header = templates.header:clone(scrollPanel)
    assignFocusIds(header)
    header.fapSettingsKey = "header"

    -- PF-Preisfaktor: Ein/Aus-Schalter, sonst Auswahl
    local pfContainer = rowTemplate:clone(scrollPanel)
    assignFocusIds(pfContainer)
    pfContainer.id = nil
    pfContainer.fapSettingsKey = "pf"
    pfContainer.fapIsBinary = templates.binary ~= nil
    pfContainer.elements[2].id = nil
    pfContainer.elements[1].id = "fapPfPriceFactor"
    pfContainer:setVisible(true)
    pfContainer:setDisabled(false)

    FieldAreaPricingSettings.bindControls(header, pfContainer)

    scrollPanel:invalidateLayout()
    FieldAreaPricing.logInfo("Einstellungsmenü angelegt (%d Elemente, PF-Schalter als %s)",
        #FieldAreaPricingSettings.clonedControls, pfContainer.fapIsBinary and "Ein/Aus-Schalter" or "Auswahl")
end

--- Menü an den geltenden Wert anpassen
function FieldAreaPricingSettings.syncUi()
    if not FieldAreaPricingSettings.uiInitialized then
        return
    end
    if FieldAreaPricingSettings.pfControl ~= nil then
        FieldAreaPricingSettings.pfControl:setState(
            FieldAreaPricing.settings.pfPriceFactor and STATE_ON or STATE_OFF)
    end
    -- Ohne Precision Farming hat die Einstellung keine Wirkung: Überschrift und Zeile
    -- ausblenden. Das Spiel kennt PF erst nach dem Laden der Karte, das Menü gibt es schon
    -- vorher – deshalb hier und nicht beim Anlegen. Ob die Liste ausgeblendete Einträge ohne
    -- Lücke überspringt und die Tastatur-/Controller-Steuerung sie auslässt: ungeprüft – im
    -- Spiel testen.
    local visible = FieldAreaPricing.pfDetected == true
    if FieldAreaPricingSettings.sectionVisible ~= visible then
        for _, element in ipairs(FieldAreaPricingSettings.clonedControls) do
            element:setVisible(visible)
        end
        FieldAreaPricingSettings.sectionVisible = visible
        local layout = getSettingsLayout()
        if layout ~= nil then
            layout:invalidateLayout()
        end
        FieldAreaPricing.logInfo("Einstellungsmenü: Abschnitt %s", visible and "angezeigt" or "ausgeblendet (Precision Farming nicht aktiv)")
    end
end

--- Kauf-Infobox auf der Karte neu aufbauen, damit sie den neuen Preis zeigt
function FieldAreaPricingSettings.refreshMapDisplay()
    if g_inGameMenu == nil then
        return
    end
    local mapFrame = g_inGameMenu.pageMapOverview
    local hotspot = mapFrame ~= nil and mapFrame.currentHotspot or nil
    if hotspot ~= nil then
        mapFrame:setMapSelectionItem(hotspot)
    end
end

--- Menü und Karte nach einer Änderung aktualisieren (nicht auf dem Dedicated Server)
function FieldAreaPricingSettings.refreshUi()
    if g_dedicatedServer ~= nil then
        return
    end
    FieldAreaPricingSettings.syncUi()
    -- erst im nächsten Frame
    Timer.createOneshot(0, function()
        FieldAreaPricingSettings.refreshMapDisplay()
    end)
end

--- Geklonte Elemente beim FocusManager anmelden, sonst überspringt die Tastatur- und
--- Controller-Steuerung sie
function FieldAreaPricingSettings.registerFocus(gui)
    local controls = FieldAreaPricingSettings.clonedControls
    if gui == nil or #controls == 0 then
        return
    end
    local added = false
    for _, control in ipairs(controls) do
        local known = control.focusId ~= nil
            and FocusManager.currentFocusData.idToElementMapping[control.focusId] ~= nil
        if not known then
            local loaded = FocusManager:loadElementFromCustomValues(control, nil, nil, false, false)
            if loaded then
                added = true
            else
                FieldAreaPricing.warnOnce("focus" .. tostring(control.fapSettingsKey),
                    "Menü-Element %s konnte nicht beim FocusManager angemeldet werden – Steuerung per Tastatur/Controller evtl. eingeschränkt",
                    tostring(control.fapSettingsKey))
            end
        end
    end
    -- Neu angemeldete Elemente brauchen ein neues Layout der Liste
    local layout = added and getSettingsLayout() or nil
    if layout ~= nil then
        layout:invalidateLayout()
    end
end

-- ============================================================================
-- HOOKS
-- ============================================================================

-- Spielstand laden (Server), vor dem Missionsstart
Mission00.loadItemsFinished = Utils.appendedFunction(Mission00.loadItemsFinished, function()
    FieldAreaPricingSettings.loadFromSavegame()
end)

-- Spielstand speichern (Server)
FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function()
    FieldAreaPricingSettings.saveToSavegame()
end)

-- Beitretender Client bekommt den Wert des Servers
FSBaseMission.sendInitialClientState = Utils.appendedFunction(FSBaseMission.sendInitialClientState,
    function(missionSelf, connection)
        FieldAreaPricingSettings.onSendInitialClientState(missionSelf, connection)
    end)

if g_dedicatedServer == nil then
    -- Einstellungsseite geöffnet: Zustand setzen
    InGameMenuSettingsFrame.updateGameSettings = Utils.appendedFunction(InGameMenuSettingsFrame.updateGameSettings,
        function()
            FieldAreaPricingSettings.syncUi()
        end)

    -- Fokus-Anmeldung der geklonten Elemente
    FocusManager.setGui = Utils.appendedFunction(FocusManager.setGui, function(_, gui)
        FieldAreaPricingSettings.registerFocus(gui)
    end)

    -- Menü beim Laden der Datei anlegen
    FieldAreaPricingSettings.initGui()
end

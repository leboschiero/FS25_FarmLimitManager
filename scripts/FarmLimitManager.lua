FarmLimitManager = {}

local FarmLimitManager_mt = Class(FarmLimitManager)

FarmLimitManager.MIN_LIMIT = 0
FarmLimitManager.MAX_LIMIT = 10
FarmLimitManager.SETTINGS_FILENAME = "farmLimitManager.xml"
FarmLimitManager.DEFAULT_CONTRACT_LIMIT_TEXT_PARTS = {
    "three active contracts",
    "drei aktive aufträge",
    "trois contrats actifs",
    "três contratos ativos"
}

function FarmLimitManager.new(modDirectory, modName, customMt)
    local self = setmetatable({}, customMt or FarmLimitManager_mt)

    self.modDirectory = modDirectory
    self.modName = modName
    self.settings = {
        maxAIWorkers = 1,
        maxHusbandries = 1,
        maxGreenhouses = 1,
        maxFactories = 1,
        maxContracts = 1
    }

    self.classificationCache = {}
    self.settingsFilename = nil
    self.settingsSynchronized = false
    self.settingsRequested = false
    self.guiInitialized = false
    self.aiFarmCheck = nil
    self.lastWarningText = nil
    self.lastWarningTime = -math.huge

    addModEventListener(self)
    self:setupGui()

    return self
end

function FarmLimitManager:resolveSettingsFilename()
    local missionInfo = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    if missionInfo == nil then
        return nil
    end

    local savegameDirectory = missionInfo.savegameDirectory

    -- On dedicated servers savegameDirectory may still be nil when loadMap is
    -- called. The savegame index is already known, so build the same directory
    -- used by the base game instead of silently falling back to default values.
    if (savegameDirectory == nil or savegameDirectory == "")
        and missionInfo.savegameIndex ~= nil
        and getUserProfileAppPath ~= nil then
        savegameDirectory = string.format("%ssavegame%s", getUserProfileAppPath(), tostring(missionInfo.savegameIndex))
    end

    if savegameDirectory == nil or savegameDirectory == "" then
        return nil
    end

    self.settingsFilename = savegameDirectory .. "/" .. FarmLimitManager.SETTINGS_FILENAME
    return self.settingsFilename
end

function FarmLimitManager:loadMap()
    if g_currentMission ~= nil and g_currentMission:getIsServer() then
        self.settingsSynchronized = self:loadSettings()
    end
end

function FarmLimitManager:deleteMap()
    if g_currentMission ~= nil and g_currentMission:getIsServer() then
        self:saveSettings()
    end

    self.classificationCache = {}
end

function FarmLimitManager:update()
    if not self.guiInitialized then
        self:setupGui()
    end

    local mission = g_currentMission
    if mission == nil or not mission.isRunning then
        return
    end

    if mission:getIsServer() and not self.settingsSynchronized then
        self.settingsSynchronized = self:loadSettings()

        if self.settingsSynchronized and g_server ~= nil then
            g_server:broadcastEvent(FarmLimitSettingsEvent.newState(self:getSettingsCopy()), false)
        end
    end

    if mission:getIsClient() and not mission:getIsServer() and not self.settingsRequested then
        self:requestSettings()
    end
end

function FarmLimitManager:clampLimit(value)
    value = math.floor(tonumber(value) or FarmLimitManager.MIN_LIMIT)
    return math.clamp(value, FarmLimitManager.MIN_LIMIT, FarmLimitManager.MAX_LIMIT)
end

function FarmLimitManager:applySettings(settings, saveImmediately)
    if settings == nil then
        return
    end

    self.settings.maxAIWorkers = self:clampLimit(settings.maxAIWorkers)
    self.settings.maxHusbandries = self:clampLimit(settings.maxHusbandries)
    self.settings.maxGreenhouses = self:clampLimit(settings.maxGreenhouses)
    self.settings.maxFactories = self:clampLimit(settings.maxFactories)
    self.settings.maxContracts = self:clampLimit(settings.maxContracts)

    if saveImmediately and g_currentMission ~= nil and g_currentMission:getIsServer() then
        self:saveSettings()
    end

    if self.settingsController ~= nil then
        self.settingsController:refresh()
    end
end

function FarmLimitManager:getSettingsCopy()
    return {
        maxAIWorkers = self.settings.maxAIWorkers,
        maxHusbandries = self.settings.maxHusbandries,
        maxGreenhouses = self.settings.maxGreenhouses,
        maxFactories = self.settings.maxFactories,
        maxContracts = self.settings.maxContracts
    }
end

function FarmLimitManager:loadSettings()
    local settingsFilename = self:resolveSettingsFilename()
    if settingsFilename == nil then
        return false
    end

    local xmlFile = XMLFile.loadIfExists("FarmLimitManagerSettings", settingsFilename)
    if xmlFile == nil then
        Logging.info("Farm Limit Manager: no saved settings found at '%s'; using defaults", settingsFilename)
        return true
    end

    self:applySettings({
        maxAIWorkers = xmlFile:getInt("farmLimits#maxAIWorkers", self.settings.maxAIWorkers),
        maxHusbandries = xmlFile:getInt("farmLimits#maxHusbandries", self.settings.maxHusbandries),
        maxGreenhouses = xmlFile:getInt("farmLimits#maxGreenhouses", self.settings.maxGreenhouses),
        maxFactories = xmlFile:getInt("farmLimits#maxFactories", self.settings.maxFactories),
        maxContracts = xmlFile:getInt("farmLimits#maxContracts", self.settings.maxContracts)
    }, false)

    xmlFile:delete()
    Logging.info("Farm Limit Manager: settings loaded from '%s'", settingsFilename)
    return true
end

function FarmLimitManager:saveSettings()
    if g_currentMission == nil or not g_currentMission:getIsServer() then
        return false
    end

    local settingsFilename = self:resolveSettingsFilename()
    if settingsFilename == nil then
        Logging.warning("Farm Limit Manager: savegame directory is not available; settings were not saved")
        return false
    end

    local xmlFile = XMLFile.create("FarmLimitManagerSettings", settingsFilename, "farmLimits")
    if xmlFile == nil then
        Logging.warning("Farm Limit Manager: unable to save '%s'", settingsFilename)
        return false
    end

    xmlFile:setInt("farmLimits#maxAIWorkers", self.settings.maxAIWorkers)
    xmlFile:setInt("farmLimits#maxHusbandries", self.settings.maxHusbandries)
    xmlFile:setInt("farmLimits#maxGreenhouses", self.settings.maxGreenhouses)
    xmlFile:setInt("farmLimits#maxFactories", self.settings.maxFactories)
    xmlFile:setInt("farmLimits#maxContracts", self.settings.maxContracts)
    xmlFile:save()
    xmlFile:delete()
    Logging.info("Farm Limit Manager: settings saved to '%s'", settingsFilename)
    return true
end

function FarmLimitManager:isAdmin()
    local mission = g_currentMission
    local hasMasterRights = g_inGameMenu ~= nil
        and g_inGameMenu.pageSave ~= nil
        and g_inGameMenu.pageSave.hasMasterRights == true

    return mission ~= nil and (mission:getIsServer() or mission.isMasterUser == true or hasMasterRights)
end

function FarmLimitManager:requestSettings()
    local mission = g_currentMission
    if mission == nil then
        return
    end

    if mission:getIsServer() then
        self.settingsSynchronized = true
        if self.settingsController ~= nil then
            self.settingsController:refresh()
        end
        return
    end

    if g_client ~= nil and g_client:getServerConnection() ~= nil then
        self.settingsRequested = true
        g_client:getServerConnection():sendEvent(FarmLimitSettingsEvent.newRequest())
    end
end

function FarmLimitManager:setSetting(settingName, value)
    if self.settings[settingName] == nil or not self:isAdmin() then
        return
    end

    local newSettings = self:getSettingsCopy()
    newSettings[settingName] = self:clampLimit(value)

    if g_currentMission:getIsServer() then
        self:applySettings(newSettings, true)
        if g_server ~= nil then
            g_server:broadcastEvent(FarmLimitSettingsEvent.newState(self:getSettingsCopy()), false)
        end
    elseif g_client ~= nil then
        self:applySettings(newSettings, false)
        g_client:getServerConnection():sendEvent(FarmLimitSettingsEvent.newSet(newSettings))
    end
end

function FarmLimitManager:getNumActiveAIJobs(farmId)
    local count = 0
    local aiSystem = g_currentMission ~= nil and g_currentMission.aiSystem or nil
    if aiSystem == nil then
        return count
    end

    for _, job in ipairs(aiSystem.activeJobs or {}) do
        if job.startedFarmId == farmId then
            count = count + 1
        end
    end

    return count
end

function FarmLimitManager:getNumActiveContracts(farmId)
    local count = 0
    local missionManager = g_missionManager
    if missionManager == nil then
        return count
    end

    for _, mission in ipairs(missionManager.missions or {}) do
        if mission.farmId == farmId and mission.getWasStarted ~= nil and mission:getWasStarted() then
            count = count + 1
        end
    end

    return count
end

function FarmLimitManager:isDefaultContractLimitText(text)
    if type(text) ~= "string" then
        return false
    end

    local lowerText = string.lower(text)
    for _, textPart in ipairs(FarmLimitManager.DEFAULT_CONTRACT_LIMIT_TEXT_PARTS) do
        if string.find(lowerText, textPart, 1, true) ~= nil then
            return true
        end
    end

    return false
end

function FarmLimitManager:getContractLimitWarningText()
    local limit = self.settings.maxContracts

    if limit == 0 then
        return g_i18n:getText("flm_warning_contractLimitZero")
    elseif limit == 1 then
        return g_i18n:getText("flm_warning_contractLimitOne")
    end

    return string.format(g_i18n:getText("flm_warning_contractLimitMany"), limit)
end

function FarmLimitManager:classifyStoreItem(storeItem)
    if storeItem == nil then
        return nil
    end

    return self:classifyFilename(storeItem.xmlFilename)
end

function FarmLimitManager:classifyFilename(filename)
    if filename == nil then
        return nil
    end

    local cacheKey = string.lower(filename)
    if self.classificationCache[cacheKey] ~= nil then
        return self.classificationCache[cacheKey]
    end

    local info = {
        animalType = nil,
        isGreenhouse = false,
        isFactory = false
    }

    local storeItem = g_storeManager ~= nil and g_storeManager:getItemByXMLFilename(cacheKey) or nil
    local xmlFilename = storeItem ~= nil and storeItem.xmlFilename or filename
    local xmlFile = XMLFile.load("FarmLimitManagerClassification", xmlFilename)

    if xmlFile ~= nil then
        local placeableType = string.lower(xmlFile:getString("placeable#type", ""))
        local shopTab = string.lower(xmlFile:getString("placeable.storeData.shopItem#tab", ""))
        local storeCategory = string.lower(xmlFile:getString("placeable.storeData.category", ""))
        local animalType = xmlFile:getString("placeable.husbandry.animals#type")
        local hasGreenhouse = xmlFile:hasProperty("placeable.greenhouse")
        local hasProductionPoint = xmlFile:hasProperty("placeable.productionPoint")

        if animalType ~= nil and animalType ~= "" then
            info.animalType = string.upper(animalType)
        end

        info.isGreenhouse = hasGreenhouse or placeableType == "greenhouse" or shopTab == "greenhouses"
        info.isFactory = not info.isGreenhouse
            and hasProductionPoint
            and (shopTab == "factories" or storeCategory == "productionpoints")

        xmlFile:delete()
    end

    self.classificationCache[cacheKey] = info
    return info
end

function FarmLimitManager:getPlaceableClassification(placeable)
    if placeable == nil then
        return nil
    end

    local info = self:classifyFilename(placeable.configFileName)
    if info == nil then
        info = {animalType=nil, isGreenhouse=false, isFactory=false}
    end

    if placeable.spec_husbandryAnimals ~= nil and placeable.spec_husbandryAnimals.animalType ~= nil then
        info = {
            animalType = string.upper(placeable.spec_husbandryAnimals.animalType.name or info.animalType or ""),
            isGreenhouse = false,
            isFactory = false
        }
    elseif placeable.spec_greenhouse ~= nil then
        info = {animalType=nil, isGreenhouse=true, isFactory=false}
    end

    return info
end

function FarmLimitManager:getOwnerFarmId(placeable)
    if placeable == nil then
        return nil
    end

    if placeable.getOwnerFarmId ~= nil then
        return placeable:getOwnerFarmId()
    end

    return placeable.ownerFarmId
end

function FarmLimitManager:classificationMatches(info, wantedInfo)
    if info == nil or wantedInfo == nil then
        return false
    end

    if wantedInfo.animalType ~= nil then
        return info.animalType == wantedInfo.animalType
    end

    if wantedInfo.isGreenhouse then
        return info.isGreenhouse
    end

    if wantedInfo.isFactory then
        return info.isFactory
    end

    return false
end

function FarmLimitManager:countOwnedPlaceables(farmId, wantedInfo)
    local count = 0
    local placeableSystem = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
    if placeableSystem == nil then
        return count
    end

    for _, placeable in ipairs(placeableSystem.placeables or {}) do
        if not placeable.markedForDeletion and self:getOwnerFarmId(placeable) == farmId then
            local info = self:getPlaceableClassification(placeable)
            if self:classificationMatches(info, wantedInfo) then
                count = count + 1
            end
        end
    end

    for _, loadingData in ipairs(placeableSystem.pendingPlaceableLoadingData or {}) do
        if loadingData.savegameData == nil and loadingData.ownerFarmId == farmId then
            local info = self:classifyStoreItem(loadingData.storeItem)
            if self:classificationMatches(info, wantedInfo) then
                count = count + 1
            end
        end
    end

    return count
end

function FarmLimitManager:getLimitForClassification(info)
    if info == nil then
        return nil, nil
    end

    if info.animalType ~= nil then
        return self.settings.maxHusbandries, "flm_warning_husbandryLimit"
    end

    if info.isGreenhouse then
        return self.settings.maxGreenhouses, "flm_warning_greenhouseLimit"
    end

    if info.isFactory then
        return self.settings.maxFactories, "flm_warning_factoryLimit"
    end

    return nil, nil
end

function FarmLimitManager:canAcquirePlaceable(storeItem, placeable, farmId)
    if farmId == nil or farmId == FarmManager.SPECTATOR_FARM_ID or farmId == AccessHandler.EVERYONE then
        return true
    end

    local info
    if storeItem ~= nil then
        info = self:classifyStoreItem(storeItem)
    else
        info = self:getPlaceableClassification(placeable)
    end

    local limit, warningKey = self:getLimitForClassification(info)
    if limit == nil then
        return true
    end

    local count = self:countOwnedPlaceables(farmId, info)
    if count >= limit then
        return false, string.format(g_i18n:getText(warningKey), limit)
    end

    return true
end

function FarmLimitManager:showLimitWarning(text)
    if text == nil or g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end

    local now = g_time or 0
    if text == self.lastWarningText and now - self.lastWarningTime < 1500 then
        return
    end

    self.lastWarningText = text
    self.lastWarningTime = now
    g_currentMission:showBlinkingWarning(text, 3000)
end

function FarmLimitManager:setupGui()
    if self.guiInitialized or g_inGameMenu == nil or g_inGameMenu.pageSettings == nil then
        return self.guiInitialized
    end

    local settingsFrame = g_inGameMenu.pageSettings
    self.settingsFrame = settingsFrame
    self.settingsController = FarmLimitSettingsPage.register(self, settingsFrame)
    if self.settingsController == nil then
        self.settingsFrame = nil
        return false
    end

    InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(InGameMenuSettingsFrame.onFrameOpen, FarmLimitManager.settingsFrameOnOpen)

    self.guiInitialized = true
    self.settingsController:refresh()
    return true
end

function FarmLimitManager.settingsFrameOnOpen(settingsFrame)
    local manager = g_farmLimitManager
    if manager ~= nil and manager.settingsFrame == settingsFrame and manager.settingsController ~= nil then
        manager.settingsController:onFrameOpen()
    end
end

function FarmLimitManager.aiJobStartRequestRun(event, superFunc, connection)
    local manager = g_farmLimitManager
    local isServerRequest = connection ~= nil and not connection:getIsServer()

    if manager ~= nil and isServerRequest then
        manager.aiFarmCheck = event.startFarmId
    end

    superFunc(event, connection)

    if manager ~= nil then
        manager.aiFarmCheck = nil
    end
end

function FarmLimitManager.aiLimitedReached(aiSystem, superFunc)
    if superFunc(aiSystem) then
        return true
    end

    local manager = g_farmLimitManager
    if manager ~= nil and manager.aiFarmCheck ~= nil then
        return manager:getNumActiveAIJobs(manager.aiFarmCheck) >= manager.settings.maxAIWorkers
    end

    return false
end

function FarmLimitManager.startAIJob(aiSystem, superFunc, job, startFarmId)
    local manager = g_farmLimitManager
    if manager ~= nil and startFarmId ~= nil then
        if manager:getNumActiveAIJobs(startFarmId) >= manager.settings.maxAIWorkers then
            return
        end
    end

    return superFunc(aiSystem, job, startFarmId)
end

function FarmLimitManager.overwriteAIStartErrorText(jobClass)
    if jobClass == nil or jobClass.getIsStartErrorText == nil or jobClass.START_ERROR_LIMIT_REACHED == nil then
        return
    end

    local originalGetIsStartErrorText = jobClass.getIsStartErrorText
    jobClass.getIsStartErrorText = function(state)
        local manager = g_farmLimitManager
        if manager ~= nil
            and manager.settingsSynchronized
            and manager.settings.maxAIWorkers == 0
            and state == jobClass.START_ERROR_LIMIT_REACHED then
            return g_i18n:getText("flm_warning_aiWorkersZero")
        end

        return originalGetIsStartErrorText(state)
    end
end

function FarmLimitManager.hasFarmReachedMissionLimit(missionManager, superFunc, farmId)
    local manager = g_farmLimitManager
    if manager == nil or not manager.settingsSynchronized then
        return superFunc(missionManager, farmId)
    end

    return manager:getNumActiveContracts(farmId) >= manager.settings.maxContracts
end

function FarmLimitManager.infoDialogShow(text, superFunc, ...)
    local manager = g_farmLimitManager
    if manager ~= nil
        and manager.settingsSynchronized
        and manager:isDefaultContractLimitText(text) then
        text = manager:getContractLimitWarningText()
    end

    return superFunc(text, ...)
end

function FarmLimitManager.buyPlaceableIsValid(buyData, superFunc)
    if not superFunc(buyData) then
        return false
    end

    local manager = g_farmLimitManager
    if manager == nil or not manager.settingsSynchronized then
        return true
    end

    local allowed, warningText = manager:canAcquirePlaceable(buyData.storeItem, nil, buyData.ownerFarmId)
    if not allowed then
        manager:showLimitWarning(warningText)
        return false
    end

    return true
end

function FarmLimitManager.productionPointBuyRequest(productionPoint, superFunc, ...)
    local manager = g_farmLimitManager
    if manager ~= nil and manager.settingsSynchronized then
        local farmId = g_currentMission:getFarmId()
        local allowed, warningText = manager:canAcquirePlaceable(nil, productionPoint.owningPlaceable, farmId)
        if not allowed then
            manager:showLimitWarning(warningText)
            return
        end
    end

    return superFunc(productionPoint, ...)
end

function FarmLimitManager.placeableBuyRequest(placeable, superFunc, ...)
    local manager = g_farmLimitManager
    if manager ~= nil and manager.settingsSynchronized then
        local farmId = g_currentMission:getFarmId()
        local allowed, warningText = manager:canAcquirePlaceable(nil, placeable, farmId)
        if not allowed then
            manager:showLimitWarning(warningText)
            return
        end
    end

    return superFunc(placeable, ...)
end

function FarmLimitManager.buyExistingPlaceableRun(event, superFunc, connection)
    local manager = g_farmLimitManager

    if manager ~= nil and manager.settingsSynchronized and connection ~= nil and not connection:getIsServer() then
        local placeable = event.placeable
        local farmId = event.farmId or event.ownerFarmId
        if placeable ~= nil and farmId ~= nil then
            local allowed = manager:canAcquirePlaceable(nil, placeable, farmId)
            if not allowed then
                return
            end
        end
    end

    return superFunc(event, connection)
end

local function initialize(modDirectory, modName)
    Mission00.setMissionInfo = Utils.prependedFunction(Mission00.setMissionInfo, function()
        g_farmLimitManager = FarmLimitManager.new(modDirectory, modName)
    end)

    FSCareerMissionInfo.saveToXMLFile = Utils.appendedFunction(FSCareerMissionInfo.saveToXMLFile, function()
        if g_farmLimitManager ~= nil then
            g_farmLimitManager:saveSettings()
        end
    end)

    AIJobStartRequestEvent.run = Utils.overwrittenFunction(AIJobStartRequestEvent.run, FarmLimitManager.aiJobStartRequestRun)
    AISystem.getAILimitedReached = Utils.overwrittenFunction(AISystem.getAILimitedReached, FarmLimitManager.aiLimitedReached)
    AISystem.startJob = Utils.overwrittenFunction(AISystem.startJob, FarmLimitManager.startAIJob)

    FarmLimitManager.overwriteAIStartErrorText(AIJobFieldWork)
    FarmLimitManager.overwriteAIStartErrorText(AIJobGoTo)
    FarmLimitManager.overwriteAIStartErrorText(AIJobDeliver)
    FarmLimitManager.overwriteAIStartErrorText(AIJobLoadAndDeliver)
    FarmLimitManager.overwriteAIStartErrorText(AIJobConveyor)

    MissionManager.hasFarmReachedMissionLimit = Utils.overwrittenFunction(MissionManager.hasFarmReachedMissionLimit, FarmLimitManager.hasFarmReachedMissionLimit)
    InfoDialog.show = Utils.overwrittenFunction(InfoDialog.show, FarmLimitManager.infoDialogShow)
    BuyPlaceableData.isValid = Utils.overwrittenFunction(BuyPlaceableData.isValid, FarmLimitManager.buyPlaceableIsValid)

    if ProductionPoint ~= nil and ProductionPoint.buyRequest ~= nil then
        ProductionPoint.buyRequest = Utils.overwrittenFunction(ProductionPoint.buyRequest, FarmLimitManager.productionPointBuyRequest)
    end

    if PlaceableBuyable ~= nil and PlaceableBuyable.buyRequest ~= nil then
        PlaceableBuyable.buyRequest = Utils.overwrittenFunction(PlaceableBuyable.buyRequest, FarmLimitManager.placeableBuyRequest)
    end

    if BuyExistingPlaceableEvent ~= nil and BuyExistingPlaceableEvent.run ~= nil then
        BuyExistingPlaceableEvent.run = Utils.overwrittenFunction(BuyExistingPlaceableEvent.run, FarmLimitManager.buyExistingPlaceableRun)
    end
end

initialize(g_currentModDirectory, g_currentModName)

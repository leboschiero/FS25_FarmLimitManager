FarmLimitSettingsPage = {}

local FarmLimitSettingsPage_mt = Class(FarmLimitSettingsPage)

function FarmLimitSettingsPage.register(manager, settingsFrame)
    local controller = FarmLimitSettingsPage.new(manager)
    if not controller:initialize(settingsFrame) then
        return nil
    end

    return controller
end

function FarmLimitSettingsPage.new(manager, customMt)
    local self = setmetatable({}, customMt or FarmLimitSettingsPage_mt)
    self.manager = manager
    self.optionMapping = {}
    self.optionContainers = {}
    return self
end

function FarmLimitSettingsPage:updateFocusIds(element)
    if element == nil then
        return
    end

    element.focusId = FocusManager:serveAutoFocusId()
    if element.elements ~= nil then
        for _, child in pairs(element.elements) do
            self:updateFocusIds(child)
        end
    end
end

function FarmLimitSettingsPage:initialize(settingsFrame)
    if settingsFrame == nil or settingsFrame.gameSettingsLayout == nil or settingsFrame.economicDifficulty == nil then
        Logging.warning("Farm Limit Manager: unable to add controls to Game Settings")
        return false
    end

    self.settingsFrame = settingsFrame
    self.gameSettingsLayout = settingsFrame.gameSettingsLayout

    local sectionTemplate
    for _, element in ipairs(self.gameSettingsLayout.elements) do
        if element.name == "sectionHeader" then
            sectionTemplate = element
            break
        end
    end

    local containerTemplate = settingsFrame.economicDifficulty.parent
    if sectionTemplate == nil or containerTemplate == nil then
        Logging.warning("Farm Limit Manager: Game Settings templates were not found")
        return false
    end

    self.sectionHeader = sectionTemplate:clone(self.gameSettingsLayout)
    self.sectionHeader.id = "farmLimitSectionHeader"
    self.sectionHeader:setText(g_i18n:getText("flm_ui_section"))
    self.sectionHeader.focusChangeData = {}
    self:updateFocusIds(self.sectionHeader)

    if settingsFrame.controlsList ~= nil then
        table.insert(settingsFrame.controlsList, self.sectionHeader)
    end

    self:addLimitOption(containerTemplate, "maxAIWorkers", "flm_ui_maxAIWorkers", "flm_tip_maxAIWorkers")
    self:addLimitOption(containerTemplate, "maxHusbandries", "flm_ui_maxHusbandries", "flm_tip_maxHusbandries")
    self:addLimitOption(containerTemplate, "maxGreenhouses", "flm_ui_maxGreenhouses", "flm_tip_maxGreenhouses")
    self:addLimitOption(containerTemplate, "maxFactories", "flm_ui_maxFactories", "flm_tip_maxFactories")
    self:addLimitOption(containerTemplate, "maxContracts", "flm_ui_maxContracts", "flm_tip_maxContracts")

    local currentGui = FocusManager.currentGui
    FocusManager:setGui(settingsFrame.name)
    FocusManager:removeElement(self.sectionHeader)
    FocusManager:loadElementFromCustomValues(self.sectionHeader)
    for _, container in ipairs(self.optionContainers) do
        FocusManager:removeElement(container)
        FocusManager:loadElementFromCustomValues(container)
    end
    FocusManager:setGui(currentGui)

    self.gameSettingsLayout:invalidateLayout()
    settingsFrame:updateAbsolutePosition()
    return true
end

function FarmLimitSettingsPage:addLimitOption(containerTemplate, settingName, titleKey, tooltipKey)
    local container = containerTemplate:clone(self.gameSettingsLayout)
    container.id = "farmLimit_" .. settingName .. "Container"
    self:updateFocusIds(container)

    local option = container.elements[1]
    local title = container.elements[2]

    option.id = "farmLimit_" .. settingName
    option.target = self.settingsFrame
    option:setTexts({"0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10"})

    local function onStateChanged(_, state)
        self:onLimitOptionChanged(settingName, state)
    end

    option.onClickCallback = onStateChanged
    option.buttonLRChange = onStateChanged

    if option.elements[1] ~= nil then
        option.elements[1]:setText(g_i18n:getText(tooltipKey))
    end

    title:setText(g_i18n:getText(titleKey))

    self.optionMapping[option] = settingName
    table.insert(self.optionContainers, container)

    if self.settingsFrame.controlsList ~= nil then
        table.insert(self.settingsFrame.controlsList, container)
    end

    return option
end

function FarmLimitSettingsPage:onLimitOptionChanged(settingName, state)
    if self.manager == nil or not self:getIsAdmin() then
        self:refresh()
        return
    end

    self.manager:setSetting(settingName, state - 1)
end

function FarmLimitSettingsPage:getIsAdmin()
    return self.manager ~= nil and self.manager:isAdmin()
end

function FarmLimitSettingsPage:refresh()
    if self.manager == nil then
        return
    end

    local isAdmin = self:getIsAdmin()

    for option, settingName in pairs(self.optionMapping) do
        option:setState(self.manager.settings[settingName] + 1, nil, true)
        option:setDisabled(not isAdmin)
    end

    self:updateAlternatingRows()
end

function FarmLimitSettingsPage:updateAlternatingRows()
    if self.gameSettingsLayout == nil then
        return
    end

    local isAlternate = true
    for _, container in ipairs(self.optionContainers) do
        if container:getIsVisibleNonRec() then
            container:setImageColor(nil, unpack(InGameMenuSettingsFrame.COLOR_ALTERNATING[isAlternate]))
            isAlternate = not isAlternate
        end
    end

    self.gameSettingsLayout:invalidateLayout()
end

function FarmLimitSettingsPage:onFrameOpen()
    self:refresh()
    if self.manager ~= nil then
        self.manager:requestSettings()
    end
end

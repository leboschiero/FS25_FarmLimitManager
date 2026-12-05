FarmLimitSettingsEvent = {}

FarmLimitSettingsEvent.MODE_REQUEST = 0
FarmLimitSettingsEvent.MODE_STATE = 1
FarmLimitSettingsEvent.MODE_SET = 2

local FarmLimitSettingsEvent_mt = Class(FarmLimitSettingsEvent, Event)
InitEventClass(FarmLimitSettingsEvent, "FarmLimitSettingsEvent")

function FarmLimitSettingsEvent.emptyNew()
    return Event.new(FarmLimitSettingsEvent_mt)
end

function FarmLimitSettingsEvent.new(mode, settings)
    local self = FarmLimitSettingsEvent.emptyNew()
    self.mode = mode
    self.settings = settings
    return self
end

function FarmLimitSettingsEvent.newRequest()
    return FarmLimitSettingsEvent.new(FarmLimitSettingsEvent.MODE_REQUEST)
end

function FarmLimitSettingsEvent.newState(settings)
    return FarmLimitSettingsEvent.new(FarmLimitSettingsEvent.MODE_STATE, settings)
end

function FarmLimitSettingsEvent.newSet(settings)
    return FarmLimitSettingsEvent.new(FarmLimitSettingsEvent.MODE_SET, settings)
end

function FarmLimitSettingsEvent:readStream(streamId, connection)
    self.mode = streamReadUIntN(streamId, 2)

    if self.mode ~= FarmLimitSettingsEvent.MODE_REQUEST then
        self.settings = {
            maxAIWorkers = streamReadUIntN(streamId, 4),
            maxHusbandries = streamReadUIntN(streamId, 4),
            maxGreenhouses = streamReadUIntN(streamId, 4),
            maxFactories = streamReadUIntN(streamId, 4),
            maxContracts = streamReadUIntN(streamId, 4)
        }
    end

    self:run(connection)
end

function FarmLimitSettingsEvent:writeStream(streamId, connection)
    streamWriteUIntN(streamId, self.mode, 2)

    if self.mode ~= FarmLimitSettingsEvent.MODE_REQUEST then
        local settings = self.settings or {}
        streamWriteUIntN(streamId, math.clamp(settings.maxAIWorkers or 1, 0, 10), 4)
        streamWriteUIntN(streamId, math.clamp(settings.maxHusbandries or 1, 0, 10), 4)
        streamWriteUIntN(streamId, math.clamp(settings.maxGreenhouses or 1, 0, 10), 4)
        streamWriteUIntN(streamId, math.clamp(settings.maxFactories or 1, 0, 10), 4)
        streamWriteUIntN(streamId, math.clamp(settings.maxContracts or 1, 0, 10), 4)
    end
end

function FarmLimitSettingsEvent:run(connection)
    local manager = g_farmLimitManager
    if manager == nil then
        return
    end

    if connection:getIsServer() then
        if self.mode == FarmLimitSettingsEvent.MODE_STATE and self.settings ~= nil then
            manager:applySettings(self.settings, false)
            manager.settingsSynchronized = true
        end
        return
    end

    if self.mode == FarmLimitSettingsEvent.MODE_REQUEST then
        if not manager.settingsSynchronized then
            manager.settingsSynchronized = manager:loadSettings()
        end

        connection:sendEvent(FarmLimitSettingsEvent.newState(manager:getSettingsCopy()))
        return
    end

    if self.mode ~= FarmLimitSettingsEvent.MODE_SET or self.settings == nil then
        return
    end

    local user = g_currentMission.userManager:getUserByConnection(connection)
    if user == nil or not user:getIsMasterUser() then
        connection:sendEvent(FarmLimitSettingsEvent.newState(manager:getSettingsCopy()))
        return
    end

    manager:applySettings(self.settings, true)

    if g_server ~= nil then
        g_server:broadcastEvent(FarmLimitSettingsEvent.newState(manager:getSettingsCopy()), false)
    end
end

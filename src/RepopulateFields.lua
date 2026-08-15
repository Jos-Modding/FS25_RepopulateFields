RepopulateFields = {}
RepopulateFields.modName = g_currentModName
RepopulateFields.modDirectory = g_currentModDirectory
local RepopulateFields_mt = Class(RepopulateFields)

---
function RepopulateFields.new()
    local self = setmetatable({}, RepopulateFields_mt)

    addConsoleCommand("repopulateAllFields", "Repopulates all fields", "consoleCommandRepopulateAllFields", RepopulateFields, "[fruitType]")
    addConsoleCommand("repopulateOwnedFields", "Repopulates all owned fields", "consoleCommandRepopulateOwnedFields", RepopulateFields, "[fruitType]")
    addConsoleCommand("repopulateUnownedFields", "Repopulates all unowned fields", "consoleCommandRepopulateUnownedFields", RepopulateFields, "[fruitType]")
    addConsoleCommand("repopulateCurrentField", "Repopulates the current field the player is in", "consoleCommandRepopulateCurrentField", RepopulateFields, "[fruitType]")
    addConsoleCommand("repopulateAllFieldsToGrass", "Repopulates all fields with grass", "consoleCommandRepopulateAllFieldsToGrass", RepopulateFields)

    RepopulateFields:extendSettingsScreen()

    return self
end

---
function RepopulateFields:isAdmin()
    return g_currentMission:getIsServer() or g_currentMission.isMasterUser
end

---
function RepopulateFields:consoleCommandRepopulateAllFields(fruitType)
    if not RepopulateFields:isAdmin() then
        Logging.warning("[RepopulateFields]: Admin permission required")
        return
    end

    local fields = {}

    for _, field in pairs(g_fieldManager:getFields()) do
        table.insert(fields, field)
    end

    return RepopulateFields:repopulateFields(fields, fruitType)
end

---
function RepopulateFields:consoleCommandRepopulateOwnedFields(fruitType)
    if not RepopulateFields:isAdmin() then
        Logging.warning("[RepopulateFields]: Admin permission required")
        return
    end

    local fields = {}

    for _, field in pairs(g_fieldManager:getFields()) do
        if field:getHasOwner() then
            table.insert(fields, field)
        end
    end

    return RepopulateFields:repopulateFields(fields, fruitType)
end

---
function RepopulateFields:consoleCommandRepopulateUnownedFields(fruitType)
    if not RepopulateFields:isAdmin() then
        Logging.warning("[RepopulateFields]: Admin permission required")
        return
    end

    local fields = {}

    for _, field in pairs(g_fieldManager:getFields()) do
        if not field:getHasOwner() then
            table.insert(fields, field)
        end
    end

    return RepopulateFields:repopulateFields(fields, fruitType)
end

---
function RepopulateFields:consoleCommandRepopulateCurrentField(fruitType)
    if not RepopulateFields:isAdmin() then
        Logging.warning("[RepopulateFields]: Admin permission required")
        return
    end

    local fields = {}
    local fieldId = g_fieldManager:getFieldIdAtPlayerPosition()

    if fieldId == nil then
        return "No field at player position"
    end

    table.insert(fields, g_fieldManager:getFieldById(fieldId))

    return RepopulateFields:repopulateFields(fields, fruitType)
end

---
function RepopulateFields:consoleCommandRepopulateAllFieldsToGrass()
    if not RepopulateFields:isAdmin() then
        Logging.warning("[RepopulateFields]: Admin permission required")
        return
    end

    local fields = {}

    for _, field in pairs(g_fieldManager:getFields()) do
        table.insert(fields, field)
    end

    return RepopulateFields:repopulateFields(fields, FruitType.GRASS)
end

--- Resolves a fruit type index from an index, a name or a fruit type description.
--- Console arguments arrive as strings, so numeric strings are accepted as indices too.
function RepopulateFields:resolveFruitTypeIndex(fruitType)
    if fruitType == nil then
        return nil
    end

    if type(fruitType) == "table" then
        return fruitType.index
    end

    if type(fruitType) == "string" then
        local index = g_fruitTypeManager:getFruitTypeIndexByName(fruitType)

        if index ~= nil then
            return index
        end

        fruitType = tonumber(fruitType)

        if fruitType == nil then
            return nil
        end
    end

    return g_fruitTypeManager:getFruitTypeByIndex(fruitType) ~= nil and fruitType or nil
end

--- Comma separated list of fruit type names that can be seeded on fields.
function RepopulateFields:getSeedableFruitTypeNames()
    local names = {}

    for _, index in ipairs(g_fieldManager.availableFruitTypeIndices) do
        table.insert(names, g_fruitTypeManager:getFruitTypeNameByIndex(index))
    end

    table.sort(names)

    return table.concat(names, ", ")
end

--- Repopulates the given fields. When fruitType is given (index, name or description) every field
--- gets that fruit instead of a random one, otherwise a random available fruit is picked per field.
function RepopulateFields:repopulateFields(fields, fruitType)
    local fixedFruitIndex = nil

    if fruitType ~= nil then
        fixedFruitIndex = RepopulateFields:resolveFruitTypeIndex(fruitType)

        if fixedFruitIndex == nil then
            return string.format("Unknown fruit type '%s'. Available: %s", tostring(fruitType), RepopulateFields:getSeedableFruitTypeNames())
        end
    end

    local fruitName = fixedFruitIndex ~= nil and g_fruitTypeManager:getFruitTypeNameByIndex(fixedFruitIndex) or "random"
    Logging.devInfo("[RepopulateFields]: Repopulating fields with %s fruit", fruitName)

    for _, field in pairs(fields) do
        g_asyncTaskManager:addTask(function()
            local fruitIndex = fixedFruitIndex or table.getRandomElement(g_fieldManager.availableFruitTypeIndices)

            -- Grass mission fields are deliberately not forced to grass here. The base game does
            -- that so NPC grass missions keep working, but it makes every repopulate on such a
            -- field land on grass again, which looks like nothing happened.
            local fruitTypeDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIndex)

            if fruitTypeDesc == nil then
                return
            end

            local growthState = fruitTypeDesc:getRandomInitialState(g_currentMission.missionInfo.growthMode)

            -- Seasonal growth returns no initial state out of season, which would leave the field
            -- empty. A fixed fruit was asked for explicitly, so force a growth state instead.
            if growthState == nil and fixedFruitIndex ~= nil then
                growthState = math.random(1, fruitTypeDesc.numGrowthStates)
            end
            local weedState = 0
            local stoneLevel = 0
            local groundType = FieldGroundType.SOWN
            local groundAngle = field:getAngle()
            local sprayType = FieldSprayType.NONE
            local sprayLevel = math.random(0, g_fieldManager.sprayLevelMaxValue)
            local plowLevel = math.random(0, g_fieldManager.plowLevelMaxValue)
            local limeLevel = math.random(0, g_fieldManager.limeLevelMaxValue)

            if growthState ~= nil then
                if fruitTypeDesc.plantsWeed then
                    if growthState > 4 then
                        weedState = math.random(3, 9)
                    else
                        weedState = math.random(1, 7)
                    end
                end

                groundType = fruitTypeDesc:getGrowthStateGroundType(growthState) or groundType
            else
                -- UNKNOWN instead of nil: nil leaves the current crop standing on an otherwise
                -- cultivated or plowed field. UNKNOWN clears it within this same update task.
                fruitIndex = FruitType.UNKNOWN
                growthState = 0
                groundType = math.random() < 0.5 and FieldGroundType.CULTIVATED or FieldGroundType.PLOWED

                if groundType == FieldGroundType.PLOWED then
                    plowLevel = g_fieldManager.plowLevelMaxValue
                end

                if sprayLevel > 0 then
                    sprayType = math.random() < 0.7 and FieldSprayType.LIQUID_MANURE or FieldSprayType.MANURE
                end

                if limeLevel > 0 and math.random() < 0.1 then
                    sprayType = FieldSprayType.LIME
                end
            end

            if not g_currentMission.missionInfo.plowingRequiredEnabled then
                plowLevel = g_fieldManager.plowLevelMaxValue
            end

            local task = FieldUpdateTask.new()
            task:setField(field)
            task:setFruit(fruitIndex, growthState)
            task:setWeedState(weedState)
            task:setStoneLevel(stoneLevel)
            task:setGroundType(groundType)
            task:setGroundAngle(groundAngle)
            task:setSprayType(sprayType)
            task:setSprayLevel(sprayLevel)
            task:setLimeLevel(limeLevel)
            task:setPlowLevel(plowLevel)
            task:clearHeight()
            g_fieldManager:addFieldUpdateTask(task)
        end)
    end

    return string.format("Repopulating %d field(s) with %s fruit", #fields, fruitName)
end

---
function RepopulateFields:extendSettingsScreen()
    local settingsPage = g_inGameMenu.pageSettings
    local scrollPanel = settingsPage.gameSettingsLayout

    for _, element in pairs(scrollPanel.elements) do
        if element.name == "sectionHeader" then
            self.sectionHeader = element:clone(scrollPanel)
        end

        if element.typeName == "Bitmap" then
            if element.elements[1].typeName == "Button" then
                self.button = element
            end
        end

        if self.sectionHeader ~= nil and self.button ~= nil then
            break
        end
    end

    self.sectionHeader:setText(RepopulateFields:getText("repopulateFields_sectionHeader"))

    local controls = {
        RepopulateFields:addButtonSettingsOption(scrollPanel, settingsPage, "repopulateAllFields", RepopulateFields.consoleCommandRepopulateAllFields),
        RepopulateFields:addButtonSettingsOption(scrollPanel, settingsPage, "repopulateOwnedFields", RepopulateFields.consoleCommandRepopulateOwnedFields),
        RepopulateFields:addButtonSettingsOption(scrollPanel, settingsPage, "repopulateUnownedFields", RepopulateFields.consoleCommandRepopulateUnownedFields),
        RepopulateFields:addButtonSettingsOption(scrollPanel, settingsPage, "repopulateCurrentField", RepopulateFields.consoleCommandRepopulateCurrentField),
        RepopulateFields:addButtonSettingsOption(scrollPanel, settingsPage, "repopulateAllFieldsToGrass", RepopulateFields.consoleCommandRepopulateAllFieldsToGrass),
    }

    UIHelper.registerFocusControls(controls, scrollPanel)
    local buttonNames = {"repopulateAllFields", "repopulateOwnedFields", "repopulateUnownedFields", "repopulateCurrentField", "repopulateAllFieldsToGrass"}

    InGameMenuSettingsFrame.onFrameOpen = Utils.appendedFunction(InGameMenuSettingsFrame.onFrameOpen, function(frame)
        local disabled = not RepopulateFields:isAdmin()

        for _, name in ipairs(buttonNames) do
            if frame[name] then
                frame[name]:setDisabled(disabled)
            end
        end
    end)

    local origInputEvent = InGameMenuSettingsFrame.inputEvent

    InGameMenuSettingsFrame.inputEvent = function(self, action, value)
        if action == InputAction.MENU_ACCEPT then
            local focused = FocusManager:getFocusedElement()

            if focused ~= nil then
                for _, name in ipairs(buttonNames) do
                    if focused == self[name] then
                        return false
                    end
                end
            end
        end

        return origInputEvent(self, action, value)
    end

    scrollPanel:invalidateLayout()
end

---
function RepopulateFields:addButtonSettingsOption(scrollPanel, settingsPage, settingName, onClickCallback)
    local newOption

    local function callback()
        newOption:setDisabled(true)
        local ok, err = pcall(onClickCallback)

        if not ok then
            Logging.devError("[RepopulateFields]: command '%s' errored: %s", settingName, tostring(err))
        end
    end

    local parent = self.button:clone(scrollPanel)
    newOption = parent.elements[1]
    parent.id = nil
    parent.elements[2]:setText(RepopulateFields:getText(settingName .. "_title"))
    parent:applyProfile("fs25_multiTextOptionContainer", true)

    newOption:setText(RepopulateFields:getText(settingName .. "_button"))
    newOption.id = settingName
    newOption:reset()
    newOption.onClickCallback = callback
    newOption:applyProfile("fs25_settingsPauseButton", true)
    newOption:setIconSize(0, 0)
    newOption:setTextFocusedColor(1, 1, 1, 1)
    settingsPage[settingName] = newOption

    parent:setVisible(true)
    parent:setDisabled(false)

    UIHelper.updateFocusIds(parent)

    return parent
end

---
function RepopulateFields:getText(key)
    return g_i18n:getText(key, RepopulateFields.modName)
end

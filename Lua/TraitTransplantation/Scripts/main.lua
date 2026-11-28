local config = require("config")

local VERSION = "0.14.0"
local TAG = "[TraitTransplantation] "

local controller = nil
local armed = nil
local probe = nil

local function log(message)
    print(TAG .. tostring(message) .. "\n")
end

local function valid(object)
    if object == nil then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end

local function address(object)
    local ok, value = pcall(function() return object:GetAddress() end)
    if ok then return value end
    return nil
end

local function toString(value)
    if value == nil then return nil end
    local ok, text = pcall(function() return value:ToString() end)
    if ok and type(text) == "string" then return text end
    if type(value) == "string" then return value end
    return nil
end

local function now()
    return os.time()
end

local function localController()
    if valid(controller) then return controller end
    local ok, all = pcall(FindAllOf, "PalPlayerController")
    if not ok or all == nil then return nil end
    for _, candidate in ipairs(all) do
        local isLocal = false
        pcall(function() isLocal = candidate:IsLocalController() end)
        if valid(candidate) and isLocal then
            controller = candidate
            return candidate
        end
    end
    return nil
end

local function tell(message)
    log(message)
    if not config.CHAT_MESSAGES then return end
    local pc = localController()
    if not valid(pc) then return end
    local utility = StaticFindObject("/Script/Pal.Default__PalUtility")
    if not valid(utility) then return end
    local ok, err = pcall(function()
        local uid = utility:GetLocalPlayerUID(pc)
        utility:SendSystemToPlayerChat(pc, message, { uid })
    end)
    if not ok then log("chat message failed: " .. tostring(err)) end
end

local function functionSignature(path)
    local fn = StaticFindObject(path)
    if not valid(fn) then return nil end
    local params = {}
    pcall(function()
        fn:ForEachProperty(function(property)
            local name = toString(property:GetFName()) or "?"
            local class = toString(property:GetClass():GetFName()) or "?"
            table.insert(params, { name = name, class = class })
        end)
    end)
    return params
end

local function describe(params)
    if params == nil then return "missing" end
    local parts = {}
    for _, p in ipairs(params) do table.insert(parts, p.name .. ":" .. p.class) end
    return "(" .. table.concat(parts, ", ") .. ")"
end

local function inputs(params)
    local list = {}
    for _, p in ipairs(params or {}) do
        if p.name ~= "ReturnValue" then table.insert(list, p) end
    end
    return list
end

local function allNames(list)
    for _, p in ipairs(list) do
        if p.class ~= "NameProperty" then return false end
    end
    return true
end

local PROBE_TARGETS = {
    "/Script/Pal.PalIndividualCharacterParameter:AddPassiveSkill",
    "/Script/Pal.PalIndividualCharacterParameter:RemovePassiveSkill",
    "/Script/Pal.PalIndividualCharacterParameter:RemovePassiveSkills",
    "/Script/Pal.PalIndividualCharacterParameter:ClearAllPassiveSkills",
    "/Script/Pal.PalIndividualCharacterParameter:ChangePassiveSkill",
    "/Script/Pal.PalIndividualCharacterParameter:UpdatePassiveSkill",
    "/Script/Pal.PalIndividualCharacterParameter:GetPassiveSkillList",
    "/Script/Pal.PalIndividualCharacterParameter:GetCharacterID",
    "/Script/Pal.PalPassiveSkillComponent:ClearAllPassiveSkills",
    "/Script/Pal.PalPassiveSkillComponent:UpdatePassiveSkill",
    "/Script/Pal.PalOtomoHolderComponentBase:GetOtomoIndividualCharacterSlot",
    "/Script/Pal.PalMapObjectConcreteModelBase:OnTriggerInteract",
}

local REFRESH_CALLABLE = {
    "OnUpdatePassiveSkill",
    "OnRep_SaveParameter",
    "OnRep_IndividualParameter",
}

local REFRESH_LOG_ONLY = {
    "SetupPassiveSkills",
    "UpdateApplyDatabaseToIndividualParameter",
    "AllResetPassiveSkill",
    "UpdateCharacterParameter_ServerInternal",
    "OnUpdateCharacterParameter_ServerInternal",
    "NaturalUpdateSaveParameter",
}

local REFRESH_CLASS_TARGETS = {
    PalIndividualCharacterParameter = "parameter",
    PalIndividualCharacterHandle = "handle",
    PalCharacterParameterComponent = "parameterComponent",
    PalCharacter = "actor",
    PalOtomoHolderComponentBase = "holder",
    PalPlayerController = "controller",
    PalPlayerCharacter = "pawn",
}

local PER_PAL_TARGETS = { parameter = true, handle = true, parameterComponent = true, actor = true }

local DISCOVER_CLASSES = {
    "PalIndividualCharacterParameter", "PalIndividualCharacterHandle", "PalCharacterParameterComponent",
    "PalPassiveSkillComponent", "PalCharacter", "PalPlayerCharacter", "PalPlayerController", "PalPlayerState",
    "PalOtomoHolderComponentBase", "PalCharacterManager", "PalUtility", "PalPlayerInventoryData",
    "PalNetworkPlayerComponent", "PalNetworkIndividualComponent", "PalItemContainer",
}

local DISCOVER_PATTERN = { "sanity", "sick", "money", "consume", "operat", "removeitem", "additem" }

local DISCOVER_OWNERS = {
    "TriggerBaseCampWorkerSick", "TriggerBaseCampWorkerSickServerInternal", "GetWorkerSick",
    "AffectSanityValue", "Sanity_Decrease", "SetSanityToBaseCampPal", "RecoverSanityTo", "GetSanityValue",
    "AddMoney", "RequestCalcMoney", "RequestChangePassiveSkill", "RequestRequestChangePassiveSkill_ServerInternal",
    "ConsumePassiveSkillChange", "OnOperatingPassiveComplete", "NotifyOperatingPassiveComplete_ToClient",
}

local function functionDescription(fn)
    local params = {}
    pcall(function()
        fn:ForEachProperty(function(property)
            table.insert(params, { name = toString(property:GetFName()) or "?",
                class = toString(property:GetClass():GetFName()) or "?" })
        end)
    end)
    return describe(params)
end

local DISCOVER_ALL_FUNCTIONS = {
    PalPlayerInventoryData = true, PalItemContainer = true, PalItemSlot = true,
    PalNetworkItemComponent = true, PalItemContainerManager = true,
}
for _, extra in ipairs({ "PalItemSlot", "PalNetworkItemComponent", "PalItemContainerManager" }) do
    table.insert(DISCOVER_CLASSES, extra)
end

local function discover()
    for _, className in ipairs(DISCOVER_CLASSES) do
        local class = StaticFindObject("/Script/Pal." .. className)
        if not valid(class) then
            log("discover " .. className .. ": class not found")
        else
            local found = 0
            pcall(function()
                class:ForEachFunction(function(fn)
                    local name = toString(fn:GetFName()) or "?"
                    local lower = string.lower(name)
                    local everything = DISCOVER_ALL_FUNCTIONS[className] == true
                    for _, word in ipairs(DISCOVER_PATTERN) do
                        if everything or string.find(lower, word, 1, true) then
                            found = found + 1
                            log("discover " .. className .. ":" .. name .. " " .. functionDescription(fn))
                            break
                        end
                    end
                end)
            end)
            log("discover " .. className .. ": " .. found .. " matching functions")
        end
    end
    for _, name in ipairs(DISCOVER_OWNERS) do
        local ok, list = pcall(FindObjects, 20, "Function", name, 0, 0, false)
        local owners = {}
        if ok and type(list) == "table" then
            for _, fn in ipairs(list) do
                local okName, full = pcall(function() return fn:GetFullName() end)
                if okName then table.insert(owners, full) end
            end
        end
        if #owners == 0 then
            local okOne, fn = pcall(FindObject, "Function", name)
            if okOne and valid(fn) then
                local okName, full = pcall(function() return fn:GetFullName() end)
                if okName then table.insert(owners, full) end
            end
        end
        log("discover owner of " .. name .. ": " .. (#owners > 0 and table.concat(owners, " | ") or "not found"))
    end
end

local function runProbe()
    if probe ~= nil then return probe end
    probe = { signatures = {} }
    for _, path in ipairs(PROBE_TARGETS) do
        local params = functionSignature(path)
        probe.signatures[path] = params
        if config.PROBE_LOG then log("probe " .. path .. " " .. describe(params)) end
    end
    local add = inputs(probe.signatures["/Script/Pal.PalIndividualCharacterParameter:AddPassiveSkill"])
    local remove = inputs(probe.signatures["/Script/Pal.PalIndividualCharacterParameter:RemovePassiveSkill"])
    probe.addArgs = (#add >= 1 and #add <= 2 and allNames(add)) and #add or nil
    probe.removeArgs = (#remove == 1 and allNames(remove)) and 1 or nil
    log("probe result: AddPassiveSkill args=" .. tostring(probe.addArgs)
        .. " RemovePassiveSkill args=" .. tostring(probe.removeArgs))

    probe.refresh = {}
    for _, name in ipairs(REFRESH_LOG_ONLY) do
        for className, _ in pairs(REFRESH_CLASS_TARGETS) do
            local params = functionSignature("/Script/Pal." .. className .. ":" .. name)
            if params ~= nil and config.PROBE_LOG then
                log("probe refresh candidate (never called) " .. className .. ":" .. name .. " " .. describe(params))
            end
        end
    end
    for _, name in ipairs(REFRESH_CALLABLE) do
        for className, target in pairs(REFRESH_CLASS_TARGETS) do
            local params = functionSignature("/Script/Pal." .. className .. ":" .. name)
            if params ~= nil then
                local callable = #inputs(params) == 0
                if config.PROBE_LOG then
                    log("probe refresh " .. className .. ":" .. name .. " " .. describe(params)
                        .. (callable and " -> will call on " .. target or " -> has arguments, not called"))
                end
                if callable then
                    table.insert(probe.refresh, { class = className, name = name, target = target })
                end
            end
        end
    end
    if config.PROBE_DISCOVER then pcall(discover) end
    return probe
end

local function passiveName(value)
    local okGet, inner = pcall(function() return value:get() end)
    if okGet and inner ~= nil then
        local name = toString(inner)
        if name then return name end
    end
    return toString(value)
end

local function listFromArray(array)
    if array == nil then return nil end
    local list = {}
    local function add(value)
        local name = passiveName(value)
        if name == nil then error("unreadable trait name") end
        if name ~= "" and name ~= "None" then table.insert(list, name) end
    end
    if type(array) == "table" then
        local ok = pcall(function()
            for _, value in ipairs(array) do add(value) end
        end)
        if not ok then return nil end
        return list
    end
    local ok = pcall(function()
        array:ForEach(function(_, element) add(element) end)
    end)
    if not ok then return nil end
    return list
end

local function readPassives(parameter)
    local ok, array = pcall(function() return parameter:GetPassiveSkillList() end)
    local list = ok and listFromArray(array) or nil
    if list ~= nil then return list end
    ok, array = pcall(function() return parameter.SaveParameter.PassiveSkillList end)
    list = ok and listFromArray(array) or nil
    if list == nil then
        log("could not read traits: GetPassiveSkillList type=" .. type(array))
    end
    return list
end

local function sameList(a, b)
    if a == nil or b == nil or #a ~= #b then return false end
    local counts = {}
    for _, v in ipairs(a) do counts[v] = (counts[v] or 0) + 1 end
    for _, v in ipairs(b) do
        if not counts[v] or counts[v] == 0 then return false end
        counts[v] = counts[v] - 1
    end
    return true
end

local function speciesKey(characterId)
    local id = characterId or ""
    for _, prefix in ipairs(config.SPECIES_PREFIXES_IGNORED) do
        if string.sub(string.upper(id), 1, #prefix) == string.upper(prefix) then
            id = string.sub(id, #prefix + 1)
        end
    end
    return string.lower(id)
end

local function guidKey(guid)
    local ok, key = pcall(function()
        return string.format("%08x-%08x-%08x-%08x", guid.A & 0xffffffff, guid.B & 0xffffffff,
            guid.C & 0xffffffff, guid.D & 0xffffffff)
    end)
    if ok then return key end
    return nil
end

local function partyHolder(pc)
    local pcAddress = address(pc)
    local pawnAddress = nil
    pcall(function() pawnAddress = address(pc.Pawn) end)
    for _, className in ipairs({ "PalOtomoHolderComponentBase", "PalOtomoHolderComponent" }) do
        local ok, found = pcall(FindAllOf, className)
        if ok and found then
            for _, holder in ipairs(found) do
                if valid(holder) then
                    local owner = nil
                    pcall(function() owner = holder:GetOwner() end)
                    local ownerAddress = valid(owner) and address(owner) or nil
                    if ownerAddress ~= nil and (ownerAddress == pcAddress or ownerAddress == pawnAddress) then
                        return holder
                    end
                end
            end
        end
    end
    return nil
end

local function readPalFromHandle(handle, source, index)
    local pal = { slot = index, source = source }
    local ok = pcall(function()
        if not valid(handle) then return end
        local parameter = handle:TryGetIndividualParameter()
        if not valid(parameter) then return end
        pal.handle = handle
        pal.parameter = parameter
        pal.characterId = toString(parameter:GetCharacterID())
        pcall(function() pal.nickname = toString(parameter.SaveParameter.NickName) end)
        pcall(function() pal.id = guidKey(handle:GetIndividualID().InstanceId) end)
        pal.passives = readPassives(parameter)
    end)
    if not ok or pal.parameter == nil or pal.characterId == nil then return nil end
    return pal
end

local function readPal(holder, index)
    local okSlot, handle = pcall(function()
        local slot = holder:GetOtomoIndividualCharacterSlot(index)
        if not valid(slot) then return nil end
        return slot:GetHandle()
    end)
    if not okSlot then return nil end
    return readPalFromHandle(handle, "party", index)
end

local function palboxContainer(pc)
    local ok, container = pcall(function() return pc.PlayerState.PalStorage.TargetContainer end)
    if ok and valid(container) then return container end
    return nil
end

local function collectPals()
    local pc = localController()
    if not valid(pc) then return {}, nil, nil end
    local list, seen = {}, {}
    local function add(pal)
        if pal and pal.id and not seen[pal.id] then
            seen[pal.id] = true
            table.insert(list, pal)
        end
    end
    local holder = partyHolder(pc)
    if holder then
        local okCount, count = pcall(function() return holder:GetMaxOtomoNum() end)
        count = (okCount and tonumber(count)) or 5
        for i = 0, count - 1 do add(readPal(holder, i)) end
    end
    local box = palboxContainer(pc)
    if box then
        local okNum, num = pcall(function() return box:Num() end)
        num = (okNum and tonumber(num)) or 0
        for i = 0, num - 1 do
            local okHandle, handle = pcall(function()
                local slot = box:Get(i)
                if not valid(slot) or slot:IsEmpty() then return nil end
                return slot:GetHandle()
            end)
            if okHandle and handle then add(readPalFromHandle(handle, "palbox", i)) end
        end
    else
        log("collect: Palbox container not found")
    end
    log(string.format("collect: %d Pals (party holder %s, Palbox %s)", #list, tostring(holder ~= nil),
        tostring(box ~= nil)))
    return list, pc, holder
end

local function validatePair(recipient, donor)
    if recipient == nil or donor == nil then return "one of the Pals is no longer in your party or Palbox" end
    if recipient.passives == nil or donor.passives == nil then return "could not read the traits of both Pals" end
    if recipient.id ~= nil and recipient.id == donor.id then return "the recipient and the donor are the same Pal" end
    if speciesKey(recipient.characterId) ~= speciesKey(donor.characterId) then
        return "species differ: " .. tostring(recipient.characterId) .. " vs " .. tostring(donor.characterId)
    end
    return nil
end

local function findPatients(recipientId, donorId)
    local list, pc, holder = collectPals()
    local recipient, donor
    for _, pal in ipairs(list) do
        if pal.id == recipientId then recipient = pal end
        if pal.id == donorId then donor = pal end
    end
    local problem = validatePair(recipient, donor)
    if problem then return nil, problem end
    return { recipient = recipient, donor = donor, controller = pc, holder = holder }
end

local function label(pal)
    local name = pal.characterId or "?"
    if pal.nickname and pal.nickname ~= "" then name = name .. " '" .. pal.nickname .. "'" end
    return name
end

local function traits(list)
    if list == nil then return "[unreadable]" end
    if #list == 0 then return "[none]" end
    return "[" .. table.concat(list, ", ") .. "]"
end

local LOCALIZERS = { trait = "GetPassiveSkillName", species = "GetLocalizedCharacterName" }
local localizers = nil
local localized = { trait = {}, species = {} }

local function findLocalizer(functionName)
    local found = {}
    local okList, list = pcall(FindObjects, 20, "Function", functionName, 0, 0, false)
    if okList and type(list) == "table" then
        for _, fn in ipairs(list) do table.insert(found, fn) end
    end
    if #found == 0 then
        local okOne, fn = pcall(FindObject, "Function", functionName)
        if okOne and valid(fn) then table.insert(found, fn) end
    end
    for _, fn in ipairs(found) do
        local okName, full = pcall(function() return fn:GetFullName() end)
        local classPath = okName and string.match(full, "^%S+%s+(.-):[^:]+$") or nil
        local package, class = nil, nil
        if classPath then package, class = string.match(classPath, "^(.*)%.([^.]+)$") end
        local params = {}
        pcall(function()
            fn:ForEachProperty(function(prop)
                table.insert(params, { name = toString(prop:GetFName()) or "?",
                    class = toString(prop:GetClass():GetFName()) or "?" })
            end)
        end)
        local usable, returnsText = true, false
        for _, p in ipairs(params) do
            if p.name == "ReturnValue" then
                returnsText = returnsText or p.class == "TextProperty" or p.class == "StrProperty"
            elseif p.class == "TextProperty" and string.lower(string.sub(p.name, 1, 3)) == "out" then
                returnsText = true
                p.out = true
            elseif p.class ~= "NameProperty" and not (p.class == "ObjectProperty" and p.name == "WorldContextObject") then
                usable = false
            end
        end
        usable = usable and returnsText and package ~= nil
        log(string.format("localizer %s: %s %s -> %s", functionName, tostring(full), describe(params),
            usable and "usable" or "not usable"))
        if usable then
            local cdo = StaticFindObject(package .. ".Default__" .. class)
            if valid(cdo) then return { object = cdo, name = functionName, params = params } end
            log("localizer " .. functionName .. ": default object not found")
        end
    end
    return nil
end

local function localize(kind, id)
    if id == nil or id == "" then return id end
    if not config.LOCALIZE_NAMES then return id end
    local cache = localized[kind]
    if cache[id] ~= nil then return cache[id] end
    if localizers == nil then
        localizers = {}
        for key, functionName in pairs(LOCALIZERS) do
            local okFind, found = pcall(findLocalizer, functionName)
            localizers[key] = okFind and found or false
        end
    end
    local localizer = localizers[kind]
    local result = id
    if localizer then
        local args, outTable = {}, nil
        for _, p in ipairs(localizer.params) do
            if p.name ~= "ReturnValue" then
                if p.out then
                    outTable = {}
                    table.insert(args, outTable)
                elseif p.class == "NameProperty" then
                    table.insert(args, FName(id))
                else
                    table.insert(args, localController())
                end
            end
        end
        local ok, value = pcall(function()
            return localizer.object[localizer.name](localizer.object, table.unpack(args))
        end)
        local text = nil
        if ok and outTable ~= nil then
            for key, entry in pairs(outTable) do
                local candidate = toString(entry)
                if candidate == nil and type(entry) == "string" then candidate = entry end
                if not localizer.reported then
                    log(string.format("localizer %s out[%s] = %s (%s)", localizer.name, tostring(key),
                        tostring(candidate), type(entry)))
                end
                if candidate and candidate ~= "" then text = candidate end
            end
            localizer.reported = true
        elseif ok then
            text = toString(value)
        end
        if text and text ~= "" then
            result = text
        else
            log(string.format("localizer %s(%s) gave nothing: ok=%s %s", localizer.name, id, tostring(ok), tostring(value)))
        end
    end
    cache[id] = result
    return result
end

local function displayLabel(pal)
    local id = pal.characterId or "?"
    local base = string.gsub(id, "^BOSS_", "")
    local name = localize("species", base) or id
    if base ~= id then name = name .. " (alpha)" end
    if pal.nickname and pal.nickname ~= "" then name = pal.nickname .. " (" .. name .. ")" end
    return name
end

local function displayTraits(list)
    if list == nil then return "?" end
    if #list == 0 then return "-" end
    local names = {}
    for _, id in ipairs(list) do table.insert(names, localize("trait", id) or id) end
    return table.concat(names, ", ")
end

local function readPatients()
    local pc = localController()
    if not valid(pc) then return nil, "player controller unavailable" end
    local holder = partyHolder(pc)
    if holder == nil then return nil, "party not found for the current player" end
    local recipient = readPal(holder, config.RECIPIENT_SLOT)
    local donor = readPal(holder, config.DONOR_SLOT)
    if recipient == nil or donor == nil then
        return nil, string.format("put the recipient in party slot %d and the donor in slot %d",
            config.RECIPIENT_SLOT + 1, config.DONOR_SLOT + 1)
    end
    if recipient.passives == nil or donor.passives == nil then
        return nil, "could not read the traits of both Pals"
    end
    if recipient.id ~= nil and recipient.id == donor.id then
        return nil, "the recipient and the donor are the same Pal"
    end
    if speciesKey(recipient.characterId) ~= speciesKey(donor.characterId) then
        return nil, "species differ: " .. tostring(recipient.characterId) .. " vs " .. tostring(donor.characterId)
    end
    return { recipient = recipient, donor = donor, controller = pc, holder = holder }
end

local function writeWithFunctions(parameter, current, target)
    for _, name in ipairs(current) do
        parameter:RemovePassiveSkill(FName(name))
    end
    for _, name in ipairs(target) do
        if probe.addArgs == 2 then
            parameter:AddPassiveSkill(FName(name), FName("None"))
        else
            parameter:AddPassiveSkill(FName(name))
        end
    end
end

local function writeWithArray(parameter, target)
    local array = parameter.SaveParameter.PassiveSkillList
    array:Empty()
    for i, name in ipairs(target) do
        array[i] = FName(name)
    end
end

local function writeTraits(pal, target)
    local current = readPassives(pal.parameter) or {}
    local attempts = {}
    if probe.removeArgs and probe.addArgs then
        table.insert(attempts, { name = "functions", run = function() writeWithFunctions(pal.parameter, current, target) end })
    end
    table.insert(attempts, { name = "array", run = function() writeWithArray(pal.parameter, target) end })
    for _, attempt in ipairs(attempts) do
        local ok, err = pcall(attempt.run)
        local after = readPassives(pal.parameter)
        if ok and sameList(after, target) then
            return true, attempt.name
        end
        log(string.format("write via %s on %s failed: ok=%s err=%s now=%s", attempt.name, label(pal),
            tostring(ok), tostring(err), traits(after)))
    end
    return false, nil
end

local function palTargets(pal)
    local targets = { parameter = pal.parameter, handle = pal.handle }
    local okActor, actor = pcall(function() return pal.handle:TryGetIndividualActor() end)
    if okActor and valid(actor) then
        targets.actor = actor
        local okComponent, component = pcall(function() return actor:GetCharacterParameterComponent() end)
        if okComponent and valid(component) then targets.parameterComponent = component end
    end
    return targets
end

local function callRefresh(entry, object, who)
    if not valid(object) then return end
    local ok, err = pcall(function() object[entry.name](object) end)
    log(string.format("refresh %s:%s on %s (%s): %s", entry.class, entry.name, entry.target, who,
        ok and "ok" or ("error " .. tostring(err))))
end

local function setupSkillsOnActor(actor, list, who)
    local class = StaticFindObject("/Script/Pal.PalPassiveSkillComponent")
    if not valid(class) then
        log("refresh SetupSkillFromSelf (" .. who .. "): PalPassiveSkillComponent class not found")
        return
    end
    local okComponent, component = pcall(function() return actor:GetComponentByClass(class) end)
    if not okComponent or not valid(component) then
        log("refresh SetupSkillFromSelf (" .. who .. "): no passive skill component on the summoned Pal")
        return
    end
    local names = {}
    for _, name in ipairs(list) do table.insert(names, FName(name)) end
    local ok, err = pcall(function() component:SetupSkillFromSelf(actor, names) end)
    log(string.format("refresh PalPassiveSkillComponent:SetupSkillFromSelf (%s) %s: %s", who, traits(list),
        ok and "ok" or ("error " .. tostring(err))))
end

local function refreshEffects(patients, recipientList, donorList)
    if not config.REFRESH_AFTER_SWAP then return end
    local shared = { holder = patients.holder, controller = patients.controller }
    pcall(function() shared.pawn = patients.controller.Pawn end)
    local perPal = {
        { who = "recipient", targets = palTargets(patients.recipient), list = recipientList },
        { who = "donor", targets = palTargets(patients.donor), list = donorList },
    }
    for _, entry in ipairs(probe.refresh or {}) do
        if PER_PAL_TARGETS[entry.target] then
            for _, pal in ipairs(perPal) do
                callRefresh(entry, pal.targets[entry.target], pal.who)
            end
        else
            callRefresh(entry, shared[entry.target], "shared")
        end
    end
    if config.REFRESH_SETUP_SKILLS then
        for _, pal in ipairs(perPal) do
            if pal.targets.actor ~= nil then
                setupSkillsOnActor(pal.targets.actor, pal.list, pal.who)
            else
                log("refresh SetupSkillFromSelf (" .. pal.who .. "): Pal not summoned, skipped")
            end
        end
    end
end

local sickValueCache = nil

local function sickValue(name)
    if sickValueCache ~= nil then return sickValueCache[name] end
    sickValueCache = {}
    local enum = StaticFindObject("/Script/Pal.EPalBaseCampWorkerSickType")
    if not valid(enum) then
        log("side effects: EPalBaseCampWorkerSickType not found")
        return nil
    end
    pcall(function()
        enum:ForEachName(function(enumName, value)
            local text = toString(enumName) or ""
            local short = string.match(text, "::(.+)$") or text
            sickValueCache[short] = value
        end)
    end)
    local names = {}
    for k, v in pairs(sickValueCache) do table.insert(names, k .. "=" .. tostring(v)) end
    log("side effects: sickness values " .. table.concat(names, ", "))
    return sickValueCache[name]
end

local function applySideEffects(pal, who)
    local parameter = pal.parameter
    local ok = true

    local okRead, before = pcall(function() return parameter:GetSanityValue() end)
    if okRead and type(before) == "number" then
        local target = math.max(0, before - config.SANITY_DROP)
        local okWrite, err = pcall(function() parameter.SaveParameter.SanityValue = target end)
        local _, after = pcall(function() return parameter:GetSanityValue() end)
        local verified = okWrite and type(after) == "number" and math.abs(after - target) < 0.01
        log(string.format("side effects (%s): sanity %.1f -> %s (target %.1f)%s", who, before, tostring(after),
            target, verified and "" or (" FAILED " .. tostring(err))))
        ok = ok and verified
    else
        log("side effects (" .. who .. "): sanity unreadable " .. tostring(before))
        ok = false
    end

    local wanted = sickValue(config.SICKNESS)
    if wanted == nil then
        log("side effects (" .. who .. "): sickness " .. tostring(config.SICKNESS) .. " not found in the enum")
        return false
    end
    local _, sickBefore = pcall(function() return parameter:GetWorkerSick() end)
    local okSick, sickErr = pcall(function() parameter.SaveParameter.WorkerSick = wanted end)
    local _, sickAfter = pcall(function() return parameter:GetWorkerSick() end)
    local sickVerified = okSick and sickAfter == wanted
    log(string.format("side effects (%s): sickness %s -> %s (target %s=%s)%s", who, tostring(sickBefore),
        tostring(sickAfter), tostring(config.SICKNESS), tostring(wanted),
        sickVerified and "" or (" FAILED " .. tostring(sickErr))))
    pcall(function() parameter:OnRep_SaveParameter() end)
    return ok and sickVerified
end

local MONEY = "Money"

local function wallet()
    local pc = localController()
    if not valid(pc) then return nil, "player controller unavailable" end
    local result = {}
    local ok, err = pcall(function()
        local utility = StaticFindObject("/Script/Pal.Default__PalUtility")
        local state = utility:GetPlayerState(pc.Pawn)
        result.inventory = state:GetInventoryData()
        local transmitter = pc.Transmitter
        local okItem, item = pcall(function() return transmitter:GetItem() end)
        if not okItem or not valid(item) then item = transmitter.Item end
        result.itemComponent = item
    end)
    if not ok or not valid(result.inventory) then return nil, "inventory unavailable " .. tostring(err) end
    if not valid(result.itemComponent) then return nil, "item component unavailable" end
    return result
end

local function goldCount(inventory)
    local ok, count = pcall(function() return inventory:CountItemNum64(FName(MONEY)) end)
    if ok and type(count) == "number" then return count end
    return nil
end

local function goldSlots(inventory)
    local slots = {}
    pcall(function()
        local containers = inventory.InventoryMultiHelper.Containers
        for c = 1, #containers do
            local container = containers[c]
            if valid(container) then
                local array = container.ItemSlotArray
                for i = 1, #array do
                    local slot = array[i]
                    local okId, id = pcall(function() return slot.ItemId.StaticId:ToString() end)
                    if okId and id == MONEY then
                        local count = tonumber(slot.StackCount) or 0
                        if count > 0 then table.insert(slots, { slot = slot, count = count }) end
                    end
                end
            end
        end
    end)
    table.sort(slots, function(a, b) return a.count > b.count end)
    return slots
end

local function sendPayment(w, fee)
    local guidLibrary = StaticFindObject("/Script/Engine.Default__KismetGuidLibrary")
    local remaining = fee
    for _, entry in ipairs(goldSlots(w.inventory)) do
        if remaining <= 0 then break end
        local take = math.min(remaining, entry.count)
        local ok, err = pcall(function()
            local slotId = entry.slot:GetSlotId()
            w.itemComponent:RequestDispose_ToServer(guidLibrary:NewGuid(), { SlotId = slotId, Num = take })
        end)
        log(string.format("payment: dispose %d of a stack of %d: %s", take, entry.count,
            ok and "sent" or ("error " .. tostring(err))))
        if not ok then return false end
        remaining = remaining - take
    end
    return remaining <= 0
end

local function refund(fee)
    local w = wallet()
    if w == nil then
        log("refund FAILED: inventory unavailable")
        return false
    end
    local before = goldCount(w.inventory)
    local ok, err = pcall(function()
        w.inventory:AddItem_ServerInternal(FName(MONEY), fee, false, 0.0, true)
    end)
    local after = goldCount(w.inventory)
    log(string.format("refund %d: %s, gold %s -> %s", fee, ok and "sent" or ("error " .. tostring(err)),
        tostring(before), tostring(after)))
    return ok and before ~= nil and after == before + fee
end

local performSwap
local startOperation

local function finishPaidOperation(expected, goldBefore, fee)
    local patients, reason = findPatients(expected.recipientId, expected.donorId)
    local w = wallet()
    local goldAfter = w and goldCount(w.inventory) or nil
    log(string.format("payment: gold %s -> %s (expected %s)", tostring(goldBefore), tostring(goldAfter),
        tostring(goldBefore - fee)))
    if goldAfter == nil or goldAfter > goldBefore - fee then
        if goldAfter ~= nil and goldAfter < goldBefore then refund(goldBefore - goldAfter) end
        tell("Operation cancelled: the fee could not be taken, so nothing was changed. Details are in UE4SS.log.")
        return
    end
    if patients == nil or patients.recipient.id ~= expected.recipientId or patients.donor.id ~= expected.donorId then
        local refunded = refund(fee)
        tell("Operation cancelled: " .. (reason or "the party changed during payment") .. "."
            .. (refunded and " Your fee was refunded." or " The refund did not verify; check your gold and UE4SS.log."))
        return
    end
    if not performSwap(patients) then
        local refunded = refund(fee)
        tell(refunded and "Your fee was refunded." or "The refund did not verify; check your gold and UE4SS.log.")
    end
end

local function operate()
    if armed == nil or now() > armed.expires then
        armed = nil
        tell("Interact with the Trait Transplantation Table first.")
        return
    end
    local patients, reason = readPatients()
    if patients == nil then
        armed = nil
        tell("Operation cancelled: " .. reason .. ".")
        return
    end
    if patients.recipient.id ~= armed.recipientId or patients.donor.id ~= armed.donorId then
        armed = nil
        tell("Operation cancelled: the party changed since the preview. Interact with the table again.")
        return
    end
    armed = nil
    startOperation(patients)
end

startOperation = function(patients)
    local expected = { recipientId = patients.recipient.id, donorId = patients.donor.id }
    runProbe()

    local fee = tonumber(config.FEE_GOLD) or 0
    if fee <= 0 then
        performSwap(patients)
        return
    end
    local w, walletError = wallet()
    if w == nil then
        tell("Operation cancelled: could not read your gold (" .. tostring(walletError) .. ").")
        return
    end
    local goldBefore = goldCount(w.inventory)
    if goldBefore == nil then
        tell("Operation cancelled: could not read your gold.")
        return
    end
    if goldBefore < fee then
        tell(string.format("Operation cancelled: the fee is %d gold and you have %d.", fee, goldBefore))
        return
    end
    if not sendPayment(w, fee) then
        local w2 = wallet()
        local now2 = w2 and goldCount(w2.inventory) or nil
        if now2 ~= nil and now2 < goldBefore then refund(goldBefore - now2) end
        tell("Operation cancelled: the fee could not be taken, so nothing was changed. Details are in UE4SS.log.")
        return
    end
    tell(string.format("Fee of %d gold paid. Operating...", fee))
    ExecuteWithDelay(config.PAYMENT_CHECK_MS, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(finishPaidOperation, expected, goldBefore, fee)
            if not ok then log("finish error: " .. tostring(err)) end
        end)
    end)
end

performSwap = function(patients)
    local recipientBefore = patients.recipient.passives
    local donorBefore = patients.donor.passives
    log("operate: recipient " .. label(patients.recipient) .. " " .. traits(recipientBefore)
        .. " | donor " .. label(patients.donor) .. " " .. traits(donorBefore))

    local okRecipient, howRecipient = writeTraits(patients.recipient, donorBefore)
    if not okRecipient then
        writeTraits(patients.recipient, recipientBefore)
        tell("Operation failed, nothing changed. Details are in UE4SS.log.")
        return false
    end
    local okDonor, howDonor = writeTraits(patients.donor, recipientBefore)
    if not okDonor then
        local restored = writeTraits(patients.recipient, recipientBefore)
        writeTraits(patients.donor, donorBefore)
        tell(restored and "Operation failed and was rolled back. Details are in UE4SS.log."
            or "Operation failed and the rollback did not verify. Check both Pals; details are in UE4SS.log.")
        return false
    end
    refreshEffects(patients, donorBefore, recipientBefore)

    local recipientAfter = readPassives(patients.recipient.parameter)
    local donorAfter = readPassives(patients.donor.parameter)
    if not sameList(recipientAfter, donorBefore) or not sameList(donorAfter, recipientBefore) then
        log("WARNING: traits changed during refresh | recipient " .. traits(recipientAfter)
            .. " | donor " .. traits(donorAfter))
        writeTraits(patients.recipient, donorBefore)
        writeTraits(patients.donor, recipientBefore)
        recipientAfter = readPassives(patients.recipient.parameter)
        donorAfter = readPassives(patients.donor.parameter)
        tell("Warning: the stat refresh changed traits; they were written again. Check both Pals and UE4SS.log.")
    end
    log(string.format("operate: done via %s/%s | recipient now %s | donor now %s",
        tostring(howRecipient), tostring(howDonor), traits(recipientAfter), traits(donorAfter)))
    local effects = ""
    if config.SIDE_EFFECTS then
        local okRecipientEffects = applySideEffects(patients.recipient, "recipient")
        local okDonorEffects = applySideEffects(patients.donor, "donor")
        effects = (okRecipientEffects and okDonorEffects)
            and " Side effects: both patients feel a little less like themselves (sanity down, Depression)."
            or " Side effects could not be applied to both patients; details are in UE4SS.log."
    end
    tell("Transplant complete: the traits of both Pals were swapped." .. effects)
    return true
end

local function modelId(object)
    local ok, id = pcall(function() return toString(object:TryGetMapObjectId()) end)
    if ok and id then return id end
    for _, method in ipairs({ "GetModel", "GetConcreteModel" }) do
        local got, model = pcall(function() return object[method](object) end)
        if got and valid(model) then
            local okId, value = pcall(function() return toString(model.MapObjectMasterDataId) end)
            if okId and value then return value end
            okId, value = pcall(function() return toString(model:TryGetMapObjectId()) end)
            if okId and value then return value end
        end
    end
    return nil
end

local SURGERY_WIDGET_CLASS = "WBP_OperatingTable_C"
local CLOSE_METHODS = { "CloseAction", "Close", "DeactivateWidget" }
local CLOSE_DELAYS_MS = { 50, 150, 400, 800 }

local function widgetOpen(widget)
    local open = false
    local ok = pcall(function() open = widget:IsActivated() end)
    if ok and open then return true end
    pcall(function() open = widget:IsInViewport() end)
    return open == true
end

local function closeSurgeryWidgets(attempt)
    local ok, list = pcall(FindAllOf, SURGERY_WIDGET_CLASS)
    if not ok or list == nil then return false end
    local closed = false
    for _, widget in ipairs(list) do
        if valid(widget) and widgetOpen(widget) then
            for _, method in ipairs(CLOSE_METHODS) do
                local called, err = pcall(function() widget[method](widget) end)
                if called then
                    log(string.format("closed the vanilla surgery screen via %s (attempt %d)", method, attempt))
                    closed = true
                    break
                end
                log(string.format("closing the vanilla surgery screen via %s failed: %s", method, tostring(err)))
            end
        end
    end
    return closed
end

local function scheduleCloseVanillaScreen()
    if not config.CLOSE_VANILLA_SCREEN then return end
    local done = false
    for attempt, delay in ipairs(CLOSE_DELAYS_MS) do
        ExecuteWithDelay(delay, function()
            ExecuteInGameThread(function()
                if done then return end
                local ok, closed = pcall(closeSurgeryWidgets, attempt)
                if ok and closed then done = true end
                if attempt == #CLOSE_DELAYS_MS and not done then
                    log("no open vanilla surgery screen found to close")
                end
            end)
        end)
    end
end

local function sortPals(list)
    table.sort(list, function(a, b)
        if (a.source == "party") ~= (b.source == "party") then return a.source == "party" end
        local sa, sb = speciesKey(a.characterId), speciesKey(b.characterId)
        if sa ~= sb then return sa < sb end
        if (a.characterId or "") ~= (b.characterId or "") then return (a.characterId or "") < (b.characterId or "") end
        return (a.slot or 0) < (b.slot or 0)
    end)
    return list
end

local function donorsFor(all, recipient)
    local list = {}
    for _, pal in ipairs(all) do
        if pal.id ~= recipient.id and speciesKey(pal.characterId) == speciesKey(recipient.characterId) then
            table.insert(list, pal)
        end
    end
    return list
end

local function summaryText(recipient, donor)
    local fee = tonumber(config.FEE_GOLD) or 0
    local lines = {
        "Recipient (your favourite): " .. displayLabel(recipient),
        "   now:   " .. displayTraits(recipient.passives),
        "   after: " .. displayTraits(donor.passives),
        "",
        "Donor: " .. displayLabel(donor),
        "   now:   " .. displayTraits(donor.passives),
        "   after: " .. displayTraits(recipient.passives),
        "",
        "Fee: " .. (fee > 0 and (tostring(fee) .. " gold") or "none"),
    }
    if config.SIDE_EFFECTS then
        table.insert(lines, string.format("Side effects on both patients: sanity -%d and %s.", config.SANITY_DROP,
            config.SICKNESS == "DepressionSprain" and "Depression" or tostring(config.SICKNESS)))
    end
    table.insert(lines, "")
    table.insert(lines, "Medical Disclaimer: your favourite Pal will remain MOSTLY the same Pal.")
    return table.concat(lines, "\n")
end

local function costText()
    local fee = tonumber(config.FEE_GOLD) or 0
    local lines = { "Fee: " .. (fee > 0 and (tostring(fee) .. " gold") or "none") }
    if config.SIDE_EFFECTS then
        table.insert(lines, string.format("Side effects on both patients: sanity -%d and %s.", config.SANITY_DROP,
            config.SICKNESS == "DepressionSprain" and "Depression" or tostring(config.SICKNESS)))
    end
    table.insert(lines, "Medical Disclaimer: your favourite Pal will remain MOSTLY the same Pal.")
    return table.concat(lines, "\n")
end

local function operateByIds(recipientId, donorId)
    local patients, reason = findPatients(recipientId, donorId)
    if patients == nil then
        tell("Operation cancelled: " .. tostring(reason) .. ".")
        return
    end
    startOperation(patients)
end

local menu = require("menu")({
    log = log,
    valid = valid,
    toString = toString,
    label = displayLabel,
    traits = displayTraits,
    collect = function() return sortPals((collectPals())) end,
    donorsFor = donorsFor,
    summary = summaryText,
    costText = costText,
    palFromHandle = function(handle) return readPalFromHandle(handle, "selected", nil) end,
    discoverOnly = config.MENU_DISCOVER_ONLY == true,
    screenTexts = config.SCREEN_TEXTS,
    logTextNames = config.LOG_TEXT_NAMES == true,
    traceTiles = config.TRACE_TILES == true,
    tileWidth = config.TILE_WIDTH,
    tileHeight = config.TILE_HEIGHT,
    tileColumns = config.TILE_COLUMNS,
    palRowWidth = config.PAL_ROW_WIDTH,
    operate = function(recipientId, donorId)
        ExecuteInGameThread(function()
            local ok, err = pcall(operateByIds, recipientId, donorId)
            if not ok then log("operate error: " .. tostring(err)) end
        end)
    end,
})

local function scheduleOpenMenu()
    local done = false
    for attempt, delay in ipairs(CLOSE_DELAYS_MS) do
        ExecuteWithDelay(delay, function()
            ExecuteInGameThread(function()
                if done then return end
                local okFind, list = pcall(FindAllOf, SURGERY_WIDGET_CLASS)
                for _, widget in ipairs((okFind and list) or {}) do
                    if not done and valid(widget) and widgetOpen(widget) then
                        local opener = config.UI_MODE == "window" and menu.openWindow or menu.attach
                        local okOpen, opened = pcall(opener, widget)
                        if okOpen and not opened and config.UI_MODE ~= "window" then
                            log("menu: attaching failed, using the selection window instead")
                            okOpen, opened = pcall(menu.openWindow, widget)
                        end
                        if okOpen and opened then
                            done = true
                        else
                            log("menu could not open: " .. tostring(opened))
                        end
                    end
                end
                if attempt == #CLOSE_DELAYS_MS and not done then
                    log("menu: no open surgery screen found, closing it and falling back to chat")
                    pcall(closeSurgeryWidgets, attempt)
                    tell("The selection window could not be opened. Details are in UE4SS.log.")
                end
            end)
        end)
    end
end

local INDICATOR_CLASS = "/Game/Pal/Blueprint/UI/WBP_PalInteractiveObjectIndicatorCanvas.WBP_PalInteractiveObjectIndicatorCanvas_C"
local indicatorHooked = false
local indicatorElapsed = 0
local promptSeen = false

local function focusedObject(canvas)
    local object = canvas["Interactive Object"]
    if not valid(object) then
        local library = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        object = library:Conv_InterfaceToObject(object)
    end
    if valid(object) then return object end
    return nil
end

local function focusedIsOurs(object, depth)
    if not valid(object) or depth > 2 then return false end
    if modelId(object) == config.TABLE_ID then return true end
    local okData, id = pcall(function() return toString(object.MapObjectMasterDataId) end)
    if okData and id == config.TABLE_ID then return true end
    for _, method in ipairs({ "GetModel", "GetConcreteModel", "GetOwner" }) do
        local got, nextObject = pcall(function() return object[method](object) end)
        if got and valid(nextObject) and focusedIsOurs(nextObject, depth + 1) then return true end
    end
    return false
end

local function refreshIndicator(canvas)
    if not valid(canvas) or not config.PROMPT_TEXTS then return end
    local okFocus, object = pcall(focusedObject, canvas)
    if not okFocus or object == nil then return end
    if not focusedIsOurs(object, 0) then return end
    local changed = menu.replaceTexts(canvas, config.PROMPT_TEXTS, "prompt")
    if not promptSeen then
        promptSeen = true
        log("prompt: looking at our table, " .. tostring(changed) .. " text(s) replaced")
    end
end

local function installIndicatorHook()
    if indicatorHooked then return true end
    if not valid(StaticFindObject(INDICATOR_CLASS)) then return false end
    local ok, err = pcall(RegisterHook, INDICATOR_CLASS .. ":Tick", function(context, geometry, delta)
        local okDelta, dt = pcall(function() return delta:get() end)
        indicatorElapsed = indicatorElapsed + ((okDelta and type(dt) == "number") and dt or 0)
        if indicatorElapsed < 0.2 then return end
        indicatorElapsed = 0
        local okRefresh, refreshError = pcall(refreshIndicator, context:get())
        if not okRefresh then log("prompt rename error: " .. tostring(refreshError)) end
    end)
    if not ok then
        log("prompt hook failed: " .. tostring(err))
        return false
    end
    indicatorHooked = true
    log("prompt rename hook installed")
    return true
end

local function onInteract(context)
    local object = context:get()
    if not valid(object) then return end
    local id = modelId(object)
    if id ~= config.TABLE_ID then return end
    if config.USE_MENU then
        armed = nil
        scheduleOpenMenu()
        return
    end
    scheduleCloseVanillaScreen()
    local patients, reason = readPatients()
    if patients == nil then
        armed = nil
        tell("Trait Transplantation Table: " .. reason .. ".")
        return
    end
    armed = {
        expires = now() + config.CONFIRM_SECONDS,
        recipientId = patients.recipient.id,
        donorId = patients.donor.id,
    }
    local fee = tonumber(config.FEE_GOLD) or 0
    tell(string.format("Recipient %s %s <- donor %s %s. All traits will be swapped%s. Press %s within %d s to operate.",
        label(patients.recipient), traits(patients.recipient.passives),
        label(patients.donor), traits(patients.donor.passives),
        fee > 0 and string.format(" for %d gold", fee) or "",
        config.CONFIRM_KEY, config.CONFIRM_SECONDS))
end

RegisterHook("/Script/Engine.PlayerController:ClientRestart", function(context)
    local pc = context:get()
    if valid(pc) then
        controller = pc
        armed = nil
    end
end)

local hooked, hookError = pcall(RegisterHook, "/Script/Pal.PalMapObjectConcreteModelBase:OnTriggerInteract",
    function(context) pcall(onInteract, context) end)
if not hooked then log("interaction hook unavailable: " .. tostring(hookError)) end

local key = Key[config.CONFIRM_KEY]
if key == nil then
    log("unknown CONFIRM_KEY " .. tostring(config.CONFIRM_KEY) .. ", using F7")
    key = Key.F7
end
RegisterKeyBind(key, function()
    ExecuteInGameThread(function()
        local ok, err = pcall(operate)
        if not ok then log("operate error: " .. tostring(err)) end
    end)
end)

ExecuteInGameThread(function() pcall(runProbe) end)

ExecuteInGameThread(function()
    pcall(function() LoadAsset(INDICATOR_CLASS) end)
    pcall(installIndicatorHook)
end)
LoopAsync(2000, function()
    if indicatorHooked then return true end
    ExecuteInGameThread(function() pcall(installIndicatorHook) end)
    return false
end)

log("v" .. VERSION .. " loaded")

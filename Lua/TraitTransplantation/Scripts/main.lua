local launchMode = ...
local config = require("config")
local vanillaTexts = require("vanilla_texts")

local VERSION = "1.4.0"
local TAG = "[TraitTransplantation] "

local controller = nil
local probe = nil

local function log(message)
    print(TAG .. tostring(message) .. "\n")
end

local function readCost(key, default)
    if config.DEBUG_FREE_COSTS == true then return 0 end
    local count = tonumber(config[key])
    if count and count >= 0 and count <= 2147483647 and count % 1 == 0 then return count end
    if config[key] ~= nil then log("invalid " .. key .. "; using " .. default) end
    return default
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

local i18n = require("i18n")(config, log)
local t = i18n.t

local function renameMap(pairs_)
    local map = {}
    for vanillaKey, ourKey in pairs(pairs_) do
        for _, text in pairs(vanillaTexts[vanillaKey] or {}) do map[text] = t(ourKey) end
    end
    return map
end

local promptTexts, screenTexts = {}, {}

local function selectLanguage()
    pcall(i18n.select)
    promptTexts = renameMap({ table_name = "table_name", prompt_action = "prompt_action" })
    screenTexts = renameMap({ screen_title = "table_name", screen_info = "screen_info", tab = "tab", slot_hint = "slot_hint" })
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

local function speciesAllowed(recipient, donor, crossSpecies)
    if crossSpecies == nil then crossSpecies = config.ALLOW_CROSS_SPECIES == true end
    return crossSpecies or speciesKey(recipient.characterId) == speciesKey(donor.characterId)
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

local function collectPals(pc)
    pc = pc or localController()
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
    if recipient == nil or donor == nil then return t("reason_missing") end
    if recipient.passives == nil or donor.passives == nil then return t("reason_traits") end
    if recipient.id ~= nil and recipient.id == donor.id then return t("reason_same") end
    if not speciesAllowed(recipient, donor) then
        log("species differ: " .. tostring(recipient.characterId) .. " vs " .. tostring(donor.characterId))
        return t("reason_species")
    end
    return nil
end

local function findPatients(recipientId, donorId, requestedController)
    local list, pc, holder = collectPals(requestedController)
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

local function writeWithFunctions(parameter, current, target)
    local retained = {}
    for _, name in ipairs(target) do
        retained[name] = (retained[name] or 0) + 1
    end
    for _, name in ipairs(current) do
        if (retained[name] or 0) > 0 then
            retained[name] = retained[name] - 1
        else
            parameter:RemovePassiveSkill(FName(name))
        end
    end
    for _, name in ipairs(target) do
        if retained[name] > 0 then
            if probe.addArgs == 2 then
                parameter:AddPassiveSkill(FName(name), FName("None"))
            else
                parameter:AddPassiveSkill(FName(name))
            end
            retained[name] = retained[name] - 1
        end
    end
end

local function writeTraits(pal, target)
    if not valid(pal.parameter) or not probe.removeArgs or not probe.addArgs then
        return false, nil
    end
    local current = readPassives(pal.parameter)
    if current == nil then return false, nil end
    if sameList(current, target) then return true, "unchanged" end

    local ok, err = pcall(writeWithFunctions, pal.parameter, current, target)
    local after = readPassives(pal.parameter)
    if ok and sameList(after, target) then return true, "functions" end
    log(string.format("trait write on %s failed: ok=%s err=%s now=%s", label(pal),
        tostring(ok), tostring(err), traits(after)))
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

local function refreshEffects(patients)
    if not config.REFRESH_AFTER_SWAP then return end
    local shared = { holder = patients.holder, controller = patients.controller }
    pcall(function() shared.pawn = patients.controller.Pawn end)
    local perPal = {
        { who = "recipient", targets = palTargets(patients.recipient) },
        { who = "donor", targets = palTargets(patients.donor) },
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
    return ok and sickVerified
end

local MONEY = "Money"

local function wallet(pc)
    pc = pc or localController()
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

local function canCharge(w)
    local ok, authority = pcall(function()
        local owner = w.itemComponent:GetOwner()
        return valid(owner) and owner:HasAuthority()
    end)
    return ok and authority == true
end

local function readSlotGold(slot)
    if not valid(slot) then return nil end
    local ok, count = pcall(function()
        local quantity = slot:GetStackCount()
        if quantity == 0 then return 0 end
        if slot.ItemId.StaticId:ToString() == MONEY then return quantity end
        return 0
    end)
    return ok and type(count) == "number" and count or nil
end

local function collectPayment(w, fee)
    local guidLibrary = StaticFindObject("/Script/Engine.Default__KismetGuidLibrary")
    if not valid(guidLibrary) then return 0 end
    local paid = 0
    for _, entry in ipairs(goldSlots(w.inventory)) do
        local beforeSlot = readSlotGold(entry.slot)
        local beforeTotal = goldCount(w.inventory)
        if beforeSlot == nil or beforeTotal == nil then return paid end
        local take = math.min(fee - paid, beforeSlot)
        if take > 0 then
            local ok, err = pcall(function()
                local slotId = entry.slot:GetSlotId()
                w.itemComponent:RequestDispose_ToServer(guidLibrary:NewGuid(), { SlotId = slotId, Num = take })
            end)
            -- Only count a deduction from this request, verified immediately on the authority.
            local afterSlot = readSlotGold(entry.slot)
            local afterTotal = goldCount(w.inventory)
            local removed = afterSlot and (beforeSlot - afterSlot)
            if removed == nil or afterTotal == nil or removed ~= beforeTotal - afterTotal
                or removed < 0 or removed > take then
                log("payment: could not verify disposal for the selected gold slot")
                return paid
            end
            paid = paid + removed
            if not ok or removed ~= take then
                log("payment: incomplete disposal: " .. tostring(err))
                return paid, false
            end
            if paid == fee then return paid, true end
        end
    end
    return paid, false
end

local function refund(inventory, amount)
    local before = goldCount(inventory)
    local ok, err = pcall(function()
        inventory:AddItem_ServerInternal(FName(MONEY), amount, false, 0.0, true)
    end)
    local after = goldCount(inventory)
    local verified = ok and before ~= nil and after ~= nil and after - before == amount
    if not verified then log(string.format("REFUND UNVERIFIED: %d gold (%s)", amount, tostring(err))) end
    return verified and t("refunded") or t("refund_unverified")
end

local performSwap

local function startOperation(patients, report)
    report = report or tell
    local signatures = runProbe()
    if not signatures.removeArgs or not signatures.addArgs then
        log("transfer unavailable: supported trait functions were not found")
        report(t("failed_nothing_changed"))
        return
    end

    local fee = readCost("FEE_GOLD", 50000)
    if fee <= 0 then
        performSwap(patients, nil, { report = report })
        return
    end
    local w, walletError = wallet(patients.controller)
    if w == nil then
        log("wallet unavailable: " .. tostring(walletError))
        report(t("cancelled_gold_unreadable"))
        return
    end
    if not canCharge(w) then
        report(t("cancelled", t("reason_fee_requires_host")))
        return
    end
    local gold = goldCount(w.inventory)
    if gold == nil then
        report(t("cancelled_gold_unreadable"))
        return
    end
    if gold < fee then
        report(t("cancelled_not_enough_gold", fee, gold))
        return
    end

    local paid, verified = collectPayment(w, fee)
    if not verified then
        local note = paid > 0 and refund(w.inventory, paid) or ""
        report(t("cancelled_no_fee") .. note)
        return
    end

    local progress = { swapped = false }
    local ok, err = pcall(function()
        local current, reason = findPatients(patients.recipient.id, patients.donor.id, patients.controller)
        if current == nil then
            report(t("cancelled", reason or t("reason_party_changed")))
            return
        end
        performSwap(current, progress, { report = report })
    end)
    if not ok then
        log("finish error: " .. tostring(err))
        report(t(progress.swapped and "swapped_then_error" or "failed_after_payment"))
    end
    if not progress.swapped then report(refund(w.inventory, fee)) end
end

performSwap = function(patients, progress, options)
    local report = options and options.report or tell
    local recipientBefore = patients.recipient.passives
    local donorBefore = patients.donor.passives
    log("operate: recipient " .. label(patients.recipient) .. " " .. traits(recipientBefore)
        .. " | donor " .. label(patients.donor) .. " " .. traits(donorBefore))

    local okRecipient, howRecipient = writeTraits(patients.recipient, donorBefore)
    if not okRecipient then
        local restored = writeTraits(patients.recipient, recipientBefore)
        report(t(restored and "failed_nothing_changed" or "failed_rollback_unverified"))
        return false
    end
    local okDonor, howDonor = writeTraits(patients.donor, recipientBefore)
    if not okDonor then
        local restoredRecipient = writeTraits(patients.recipient, recipientBefore)
        local restoredDonor = writeTraits(patients.donor, donorBefore)
        report(t(restoredRecipient and restoredDonor and "failed_rolled_back" or "failed_rollback_unverified"))
        return false
    end
    refreshEffects(patients)

    local recipientAfter = readPassives(patients.recipient.parameter)
    local donorAfter = readPassives(patients.donor.parameter)
    if not sameList(recipientAfter, donorBefore) or not sameList(donorAfter, recipientBefore) then
        log("WARNING: traits changed during refresh | recipient " .. traits(recipientAfter)
            .. " | donor " .. traits(donorAfter))
        local restoredRecipient = writeTraits(patients.recipient, recipientBefore)
        local restoredDonor = writeTraits(patients.donor, donorBefore)
        report(t(restoredRecipient and restoredDonor and "failed_rolled_back" or "failed_rollback_unverified"))
        return false
    end
    if progress then progress.swapped = true end
    log(string.format("operate: done via %s/%s | recipient now %s | donor now %s",
        tostring(howRecipient), tostring(howDonor), traits(recipientAfter), traits(donorAfter)))
    local effects = ""
    if config.SIDE_EFFECTS and not (options and options.skipSideEffects) then
        local okRecipientEffects = applySideEffects(patients.recipient, "recipient")
        local okDonorEffects = applySideEffects(patients.donor, "donor")
        effects = (okRecipientEffects and okDonorEffects)
            and t("side_effects_applied")
            or t("side_effects_failed")
    end
    report(t("complete") .. effects)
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

local function findOpenScreen(expectedAddress, expectedName, checkingClose)
    local ok, list = pcall(FindAllOf, SURGERY_WIDGET_CLASS)
    if not ok or not list then return nil end
    local inViewport
    for index = #list, 1, -1 do
        local widget = list[index]
        if valid(widget) and (not expectedAddress or address(widget) == expectedAddress) then
            local matches = true
            if expectedName then
                local named, name = pcall(function() return widget:GetFullName() end)
                matches = named and name == expectedName
            end
            if matches then
                local checked, active = pcall(function() return widget:IsActivated() end)
                if checked and active == true then return widget end
                if not inViewport and (not checkingClose or not checked or type(active) ~= "boolean") then
                    local visible, shown = pcall(function() return widget:IsInViewport() end)
                    if visible and shown then inViewport = widget end
                end
            end
        end
    end
    return inViewport
end

local function closeScreen(widget, afterMethod)
    if not valid(widget) then return false end
    for index = (afterMethod or 0) + 1, #CLOSE_METHODS do
        local method = CLOSE_METHODS[index]
        if pcall(function() widget[method](widget) end) then
            log("menu: requested surgery screen close via " .. method)
            return index
        end
    end
    return false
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

local network, activeTableId
local function isRemote(pc)
    local ok, authority = pcall(function() return pc:HasAuthority() end)
    return ok and authority == false
end

local function remoteRules()
    return network and network.rules() or nil
end

local function allowCrossSpecies()
    if not isRemote(localController()) then return config.ALLOW_CROSS_SPECIES == true end
    local rules = remoteRules()
    return rules ~= nil and rules.crossSpecies
end

local function donorsFor(all, recipient)
    local list = {}
    local crossSpecies = allowCrossSpecies()
    for _, pal in ipairs(all) do
        if pal.id ~= recipient.id and pal.passives ~= nil and speciesAllowed(recipient, pal, crossSpecies) then
            table.insert(list, pal)
        end
    end
    return list
end

local function costText()
    if isRemote(localController()) then
        local rules = remoteRules()
        if not rules then return t("server_rules_pending") end
        return t("fee_line", rules.fee > 0 and t("fee_gold", rules.fee) or t("fee_none"))
    end
    local fee = readCost("FEE_GOLD", 50000)
    local lines = { t("fee_line", fee > 0 and t("fee_gold", fee) or t("fee_none")) }
    if config.SIDE_EFFECTS then
        table.insert(lines, t("side_effects_line", config.SANITY_DROP,
            config.SICKNESS == "DepressionSprain" and t("sickness_depression") or tostring(config.SICKNESS)))
    end
    table.insert(lines, t("disclaimer"))
    return table.concat(lines, "\n")
end

local operationInProgress = false
local function operateByIds(recipientId, donorId)
    if operationInProgress then return end
    operationInProgress = true
    local ok, err = pcall(function()
        local pc = localController()
        if not valid(pc) then return end
        if isRemote(pc) then
            if not network or not network.swap(pc, activeTableId, recipientId, donorId) then
                tell(t("server_swap_unavailable"))
            end
            return
        end
        if not pc:HasAuthority() then return end
        local patients, reason = findPatients(recipientId, donorId)
        if patients == nil then
            tell(t("cancelled", tostring(reason)))
            return
        end
        startOperation(patients)
    end)
    operationInProgress = false
    if not ok then log("operate error: " .. tostring(err)) end
end

if launchMode == "dedicated-server" then
    local networkModule = require("transplant_network")
    local applyCost = require("build_cost")(config.TABLE_ID, readCost, log, valid, toString)
    local recipeReady = false
    local function ensureServerRecipe()
        if not recipeReady then recipeReady = applyCost(function() return true end) end
        return recipeReady
    end
    local function applyRecipe(attempts)
        if ensureServerRecipe() then return end
        if attempts > 0 then
            ExecuteInGameThreadWithDelay(1000, function() applyRecipe(attempts - 1) end)
        else
            log("dedicated server build recipe could not be verified")
        end
    end
    local function atTable(pc, instanceId)
        if not valid(pc.Pawn) then return false end
        local player = pc.Pawn:K2_GetActorLocation()
        for _, model in ipairs(FindAllOf("PalMapObjectConcreteModelBase") or {}) do
            if valid(model) and not model.bDisposed and guidKey(model:GetInstanceId()) == instanceId
                and modelId(model) == config.TABLE_ID then
                local actor = model:GetActor()
                if valid(actor) and actor:HasAuthority() then
                    local position = actor:K2_GetActorLocation()
                    local dx, dy, dz = player.X - position.X, player.Y - position.Y, player.Z - position.Z
                    return dx * dx + dy * dy + dz * dz <= 650 * 650
                end
            end
        end
        return false
    end
    networkModule.serve({
        valid = valid,
        log = log,
        identity = function(pc)
            if not valid(pc.PlayerState) then return nil end
            return address(pc), address(pc.PlayerState)
        end,
        rules = function()
            if not ensureServerRecipe() then return nil end
            return string.format("%d %d %d %d %d", readCost("FEE_GOLD", 50000),
                config.ALLOW_CROSS_SPECIES == true and 1 or 0, readCost("BUILD_REFINED_INGOT_COUNT", 30),
                readCost("BUILD_HIGH_QUALITY_CLOTH_COUNT", 20), readCost("BUILD_CORROSIVE_SOLVENT_COUNT", 10))
        end,
        staleQuote = t("server_rules_expired"),
        failed = t("failed_nothing_changed"),
        transfer = function(pc, tableId, recipientId, donorId)
            if not atTable(pc, tableId) then return t("cancelled", t("reason_server_table")) end
            local patients, problem = findPatients(recipientId, donorId, pc)
            if not patients then return t("cancelled", problem) end
            if sameList(patients.recipient.passives, patients.donor.passives) then
                return t("cancelled", t("reason_identical_traits"))
            end
            local messages = {}
            startOperation(patients, function(message) messages[#messages + 1] = message end)
            return table.concat(messages, " ")
        end,
    })
    ExecuteInGameThread(function() applyRecipe(30) end)
    log("dedicated table transport ready")
    return
end

if launchMode == "dedicated-transfer-test" then
    return {
        log = log,
        probe = runProbe,
        transfer = function(pc)
            if not valid(pc) or not pc:HasAuthority() then return false, "controller has no authority" end
            local signatures = runProbe()
            if not signatures.addArgs or not signatures.removeArgs then return false, "trait functions unavailable" end
            local holder = partyHolder(pc)
            if not valid(holder) then return false, "player party is not available" end
            local recipient, donor = readPal(holder, 0), readPal(holder, 1)
            local problem = validatePair(recipient, donor)
            if problem then return false, problem end
            if not recipient.id or not donor.id then return false, "missing Pal instance ID" end
            if speciesKey(recipient.characterId) ~= speciesKey(donor.characterId) then
                return false, "the server test requires the same species"
            end
            if sameList(recipient.passives, donor.passives) then return false, "the two trait lists are identical" end

            local patients = { recipient = recipient, donor = donor, controller = pc, holder = holder }
            local progress = { swapped = false }
            local ok, changed = pcall(performSwap, patients, progress, { report = log, skipSideEffects = true })
            if not ok and not progress.swapped then
                local okRecipient, restoredRecipient = pcall(writeTraits, recipient, recipient.passives)
                local okDonor, restoredDonor = pcall(writeTraits, donor, donor.passives)
                local restored = okRecipient and restoredRecipient and okDonor and restoredDonor
                return false, "swap raised " .. tostring(changed) .. "; rolled back=" .. tostring(restored)
            end
            if progress.swapped then return true, "both trait lists verified on server" end
            return false, "trait transfer did not verify"
        end,
    }
end

local menu = require("menu")({
    log = log,
    valid = valid,
    toString = toString,
    label = label,
    traits = traits,
    collect = function() return sortPals((collectPals())) end,
    donorsFor = donorsFor,
    allowCrossSpecies = allowCrossSpecies,
    costText = costText,
    palFromHandle = function(handle) return readPalFromHandle(handle, "selected", nil) end,
    screenTexts = function() return screenTexts end,
    t = t,
    selectLanguage = selectLanguage,
    findScreen = findOpenScreen,
    closeScreen = closeScreen,
    windowFailed = function(message) tell(t(message or "window_failed")) end,
    logTextNames = config.LOG_TEXT_NAMES == true,
    tileWidth = config.TILE_WIDTH,
    tileHeight = config.TILE_HEIGHT,
    tileColumns = config.TILE_COLUMNS,
    palRowWidth = config.PAL_ROW_WIDTH,
    panelWidth = config.PANEL_WIDTH,
    operate = function(recipientId, donorId)
        ExecuteInGameThread(function() operateByIds(recipientId, donorId) end)
    end,
})

local openMenuPending = nil
local function scheduleOpenMenu()
    if openMenuPending then return end
    local request = {}
    openMenuPending = request
    local function attemptOpen(attempt)
        if openMenuPending ~= request then return end
        local widget = findOpenScreen()
        if widget then
            local ok, opened = pcall(menu.attach, widget)
            if ok and opened then
                openMenuPending = nil
                return
            end
            log("menu could not open: " .. tostring(opened))
        end
        local nextDelay = CLOSE_DELAYS_MS[attempt + 1]
        if nextDelay then
            ExecuteInGameThreadWithDelay(nextDelay - CLOSE_DELAYS_MS[attempt], function() attemptOpen(attempt + 1) end)
        else
            openMenuPending = nil
            closeScreen(widget)
            tell(t("window_failed"))
        end
    end
    ExecuteInGameThreadWithDelay(CLOSE_DELAYS_MS[1], function() attemptOpen(1) end)
end

local INDICATOR_CLASS = "/Game/Pal/Blueprint/UI/WBP_PalInteractiveObjectIndicatorCanvas.WBP_PalInteractiveObjectIndicatorCanvas_C"
local INDICATOR_POLL_SECONDS = 0.2
local PROMPT_RECHECK_SECONDS = 0.8
local indicatorHooked = false
local indicatorTime = 0
local nextIndicatorPoll = 0
local lastPromptCheck
local promptSeen = false
local prefetchBuildRules

local function focusedObject(canvas)
    local object = canvas["Interactive Object"]
    if object == nil then return nil end
    if valid(object) then return object end
    local library = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not valid(library) then return nil end
    object = library:Conv_InterfaceToObject(object)
    if valid(object) then return object end
    return nil
end

local function focusedIsOurs(object, depth)
    if depth > 2 or not valid(object) then return false end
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
    if not valid(canvas) then
        lastPromptCheck = nil
        return
    end
    local okFocus, object = pcall(focusedObject, canvas)
    if not okFocus or object == nil then
        lastPromptCheck = nil
        return
    end

    local canvasAddress, objectAddress = address(canvas), address(object)
    if canvasAddress and objectAddress and lastPromptCheck
        and lastPromptCheck.canvas == canvasAddress and lastPromptCheck.object == objectAddress
        and lastPromptCheck.texts == promptTexts and indicatorTime < lastPromptCheck.recheckAt then
        return
    end

    if focusedIsOurs(object, 0) then
        local changed = menu.replaceTexts(canvas, promptTexts, "prompt")
        if not promptSeen then
            promptSeen = true
            log("prompt: looking at our table, " .. tostring(changed) .. " text(s) replaced")
        end
    end
    -- Recheck periodically in case the same widget rebuilds or resets its prompt text.
    lastPromptCheck = {
        canvas = canvasAddress, object = objectAddress, texts = promptTexts,
        recheckAt = indicatorTime + PROMPT_RECHECK_SECONDS,
    }
end

local function installIndicatorHook()
    if indicatorHooked then return true end
    if not valid(StaticFindObject(INDICATOR_CLASS)) then return false end
    local ok, err = pcall(RegisterHook, INDICATOR_CLASS .. ":Tick", function(context, geometry, delta)
        local okDelta, dt = pcall(function() return delta:get() end)
        if not okDelta or type(dt) ~= "number" or not (dt > 0 and dt < math.huge) then return end
        indicatorTime = indicatorTime + dt
        if indicatorTime < nextIndicatorPoll then return end
        nextIndicatorPoll = indicatorTime + INDICATOR_POLL_SECONDS
        local canvas = context:get()
        if prefetchBuildRules and not remoteRules() then
            local okRules, rulesError = pcall(prefetchBuildRules, canvas)
            if not okRules then log("build rule prefetch error: " .. tostring(rulesError)) end
        end
        local okRefresh, refreshError = pcall(refreshIndicator, canvas)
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
    if id == config.TABLE_ID then
        local pc = localController()
        if network and isRemote(pc) then
            activeTableId = nil
            pcall(function() activeTableId = guidKey(object:GetInstanceId()) end)
            network.requestRules(pc)
        end
        scheduleOpenMenu()
    elseif id == "OperatingTable" and (openMenuPending or menu.isWatching()) then
        openMenuPending = nil
        menu.useVanillaScreen()
    end
end

local SERVER_BUILD_FIELDS = {
    BUILD_REFINED_INGOT_COUNT = "ingot",
    BUILD_HIGH_QUALITY_CLOTH_COUNT = "cloth",
    BUILD_CORROSIVE_SOLVENT_COUNT = "solvent",
}
local applyBuildCost = require("build_cost")(config.TABLE_ID, function(key, default)
    if not isRemote(localController()) then return readCost(key, default) end
    local rules = remoteRules()
    return rules and rules[SERVER_BUILD_FIELDS[key]] or default
end, log, valid, toString)

local function localPawnReady()
    local pc = localController()
    if pc == nil then return false end
    local ok, pawn = pcall(function() return pc.Pawn end)
    return ok and valid(pawn)
end

local buildCostRetries
local function refreshBuildCost()
    local pending = buildCostRetries ~= nil
    buildCostRetries = 30
    if pending then return end
    local function applyAfterLoad()
        if applyBuildCost(localPawnReady) then
            buildCostRetries = nil
        elseif buildCostRetries == 0 then
            buildCostRetries = nil
            log("custom build cost pending: world recipe has not loaded")
        else
            buildCostRetries = buildCostRetries - 1
            ExecuteInGameThreadWithDelay(1000, applyAfterLoad)
        end
    end
    ExecuteInGameThread(applyAfterLoad)
end

network = require("transplant_network").connect({
    address = address,
    log = log,
    report = tell,
    t = t,
    updated = function(speciesChanged)
        refreshBuildCost()
        menu.refreshSettings(speciesChanged)
    end,
})

local buildRulePrefetch
prefetchBuildRules = function(canvas)
    if buildRulePrefetch and (buildRulePrefetch.attempts == 3 or indicatorTime < buildRulePrefetch.retryAt) then return end
    if not valid(canvas) then return end
    local pc = localController()
    if not valid(pc) or not isRemote(pc) or not valid(pc.Pawn) or not valid(pc.PlayerState) then return end
    local owner = canvas:GetOwningPlayer()
    local pcAddress = address(pc)
    if pcAddress == nil or not valid(owner) or address(owner) ~= pcAddress then return end

    -- Wait until the local gameplay HUD is ticking and dispatch outside its widget callback.
    local state = buildRulePrefetch or { attempts = 0 }
    state.retryAt = indicatorTime + 6
    state.attempts = state.attempts + 1
    buildRulePrefetch = state
    ExecuteInGameThreadWithDelay(500, function()
        if buildRulePrefetch ~= state or remoteRules() or not valid(pc) or not isRemote(pc)
            or address(localController()) ~= pcAddress or not valid(pc.Pawn) or not valid(pc.PlayerState) then return end
        if network.requestRules(pc) then log("requested server build costs after gameplay HUD became ready") end
    end)
end

local function refreshSetting(key)
    if isRemote(localController()) then return end
    if key == "DEBUG_FREE_COSTS" or key:match("^BUILD_") then refreshBuildCost() end
    if key == "ALLOW_CROSS_SPECIES" or key == "FEE_GOLD" or key == "DEBUG_FREE_COSTS" then
        menu.refreshSettings(key == "ALLOW_CROSS_SPECIES")
    end
end

local dek = require("dek_settings")
local betterActive = false
if dek.betterEnabled() then
    config, betterActive = require("better_mod_manager")(config, log, refreshSetting)
end
dek.start("TraitTransplantation", betterActive, function(key) return config[key] end, function(key, value)
    if config[key] == value then return end
    config[key] = value
    refreshSetting(key)
end, log)

RegisterHook("/Script/Engine.PlayerController:ClientRestart", function() end, function(context)
    local pc = context:get()
    if valid(pc) and pc:IsLocalController() then
        controller = pc
        lastPromptCheck = nil
        activeTableId = nil
        buildRulePrefetch = nil
        network.reset(pc)
        refreshBuildCost()
    end
end)

local hooked, hookError = pcall(RegisterHook, "/Script/Pal.PalMapObjectConcreteModelBase:OnTriggerInteract",
    function(context) pcall(onInteract, context) end)
if not hooked then log("interaction hook unavailable: " .. tostring(hookError)) end

ExecuteInGameThread(function() pcall(runProbe) end)
ExecuteInGameThread(selectLanguage)
refreshBuildCost()

local function tryIndicatorHook()
    pcall(installIndicatorHook)
    if not indicatorHooked then ExecuteInGameThreadWithDelay(2000, tryIndicatorHook) end
end
ExecuteInGameThread(function()
    pcall(function() LoadAsset(INDICATOR_CLASS) end)
    tryIndicatorHook()
end)

log("v" .. VERSION .. " loaded")

local config = require("config")
local vanillaTexts = require("vanilla_texts")

local VERSION = "1.1.0"
local TAG = "[TraitTransplantation] "

local controller = nil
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
    "OnRep_SaveParameter",
    "OnRep_IndividualParameter",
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
    if recipient == nil or donor == nil then return t("reason_missing") end
    if recipient.passives == nil or donor.passives == nil then return t("reason_traits") end
    if recipient.id ~= nil and recipient.id == donor.id then return t("reason_same") end
    if speciesKey(recipient.characterId) ~= speciesKey(donor.characterId) then
        log("species differ: " .. tostring(recipient.characterId) .. " vs " .. tostring(donor.characterId))
        return t("reason_species")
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
    return ok and before ~= nil and after ~= nil and after - before >= fee
end

local performSwap
local startOperation

local function finishPaidOperation(expected, goldBefore, fee)
    local progress = { swapped = false }
    local refunded = false

    local function paidSoFar()
        local w = wallet()
        local now = w and goldCount(w.inventory) or nil
        if now == nil then return nil end
        return math.max(0, math.min(fee, goldBefore - now)), now
    end

    local function giveBack(amount, why)
        if refunded or amount == nil or amount <= 0 then return true end
        refunded = true
        local ok = refund(amount)
        if not ok then
            log(string.format("REFUND OWED: %d gold (%s)", amount, why))
        end
        return ok
    end

    local function refundNote(ok)
        return ok and t("refunded") or t("refund_unverified")
    end

    local ok, err = pcall(function()
        local paid, goldAfter = paidSoFar()
        log(string.format("payment: gold %s -> %s (expected %s)", tostring(goldBefore), tostring(goldAfter),
            tostring(goldBefore - fee)))
        if paid == nil or paid < fee then
            local back = giveBack(paid, "fee only partly taken")
            tell(t("cancelled_no_fee") .. ((paid or 0) > 0 and refundNote(back) or ""))
            return
        end
        local patients, reason = findPatients(expected.recipientId, expected.donorId)
        if patients == nil or patients.recipient.id ~= expected.recipientId or patients.donor.id ~= expected.donorId then
            tell(t("cancelled", reason or t("reason_party_changed"))
                .. refundNote(giveBack(fee, "patients changed after payment")))
            return
        end
        if not performSwap(patients, progress) and not progress.swapped then
            tell(refundNote(giveBack(fee, "swap failed after payment")))
        end
    end)
    if not ok then
        log("finish error: " .. tostring(err))
        if progress.swapped then
            tell(t("swapped_then_error"))
            return
        end
        local paid = paidSoFar()
        local back = giveBack(paid == nil and fee or paid, "error after payment: " .. tostring(err))
        tell(t("failed_after_payment") .. refundNote(back))
    end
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
        log("wallet unavailable: " .. tostring(walletError))
        tell(t("cancelled_gold_unreadable"))
        return
    end
    local goldBefore = goldCount(w.inventory)
    if goldBefore == nil then
        tell(t("cancelled_gold_unreadable"))
        return
    end
    if goldBefore < fee then
        tell(t("cancelled_not_enough_gold", fee, goldBefore))
        return
    end
    if not sendPayment(w, fee) then
        local w2 = wallet()
        local now2 = w2 and goldCount(w2.inventory) or nil
        if now2 ~= nil and now2 < goldBefore then refund(goldBefore - now2) end
        tell(t("cancelled_no_fee"))
        return
    end
    tell(t("fee_paid", fee))
    ExecuteWithDelay(config.PAYMENT_CHECK_MS, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(finishPaidOperation, expected, goldBefore, fee)
            if not ok then log("finish error: " .. tostring(err)) end
        end)
    end)
end

performSwap = function(patients, progress)
    local recipientBefore = patients.recipient.passives
    local donorBefore = patients.donor.passives
    log("operate: recipient " .. label(patients.recipient) .. " " .. traits(recipientBefore)
        .. " | donor " .. label(patients.donor) .. " " .. traits(donorBefore))

    local okRecipient, howRecipient = writeTraits(patients.recipient, donorBefore)
    if not okRecipient then
        writeTraits(patients.recipient, recipientBefore)
        tell(t("failed_nothing_changed"))
        return false
    end
    local okDonor, howDonor = writeTraits(patients.donor, recipientBefore)
    if not okDonor then
        local restored = writeTraits(patients.recipient, recipientBefore)
        writeTraits(patients.donor, donorBefore)
        tell(restored and t("failed_rolled_back") or t("failed_rollback_unverified"))
        return false
    end
    if progress then progress.swapped = true end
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
        tell(t("refresh_changed_traits"))
    end
    log(string.format("operate: done via %s/%s | recipient now %s | donor now %s",
        tostring(howRecipient), tostring(howDonor), traits(recipientAfter), traits(donorAfter)))
    local effects = ""
    if config.SIDE_EFFECTS then
        local okRecipientEffects = applySideEffects(patients.recipient, "recipient")
        local okDonorEffects = applySideEffects(patients.donor, "donor")
        effects = (okRecipientEffects and okDonorEffects)
            and t("side_effects_applied")
            or t("side_effects_failed")
    end
    tell(t("complete") .. effects)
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

local function costText()
    local fee = tonumber(config.FEE_GOLD) or 0
    local lines = { t("fee_line", fee > 0 and t("fee_gold", fee) or t("fee_none")) }
    if config.SIDE_EFFECTS then
        table.insert(lines, t("side_effects_line", config.SANITY_DROP,
            config.SICKNESS == "DepressionSprain" and t("sickness_depression") or tostring(config.SICKNESS)))
    end
    table.insert(lines, t("disclaimer"))
    return table.concat(lines, "\n")
end

local function operateByIds(recipientId, donorId)
    local patients, reason = findPatients(recipientId, donorId)
    if patients == nil then
        tell(t("cancelled", tostring(reason)))
        return
    end
    startOperation(patients)
end

local menu = require("menu")({
    log = log,
    valid = valid,
    toString = toString,
    label = label,
    traits = traits,
    collect = function() return sortPals((collectPals())) end,
    donorsFor = donorsFor,
    costText = costText,
    palFromHandle = function(handle) return readPalFromHandle(handle, "selected", nil) end,
    screenTexts = function() return screenTexts end,
    t = t,
    selectLanguage = selectLanguage,
    logTextNames = config.LOG_TEXT_NAMES == true,
    tileWidth = config.TILE_WIDTH,
    tileHeight = config.TILE_HEIGHT,
    tileColumns = config.TILE_COLUMNS,
    palRowWidth = config.PAL_ROW_WIDTH,
    panelWidth = config.PANEL_WIDTH,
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
                        local okOpen, opened = pcall(menu.attach, widget)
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
                    tell(t("window_failed"))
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
    if not valid(canvas) then return end
    local okFocus, object = pcall(focusedObject, canvas)
    if not okFocus or object == nil then return end
    if not focusedIsOurs(object, 0) then return end
    local changed = menu.replaceTexts(canvas, promptTexts, "prompt")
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
    if modelId(object) ~= config.TABLE_ID then return end
    scheduleOpenMenu()
end

RegisterHook("/Script/Engine.PlayerController:ClientRestart", function(context)
    local pc = context:get()
    if valid(pc) then controller = pc end
end)

local hooked, hookError = pcall(RegisterHook, "/Script/Pal.PalMapObjectConcreteModelBase:OnTriggerInteract",
    function(context) pcall(onInteract, context) end)
if not hooked then log("interaction hook unavailable: " .. tostring(hookError)) end

ExecuteInGameThread(function() pcall(runProbe) end)
ExecuteInGameThread(selectLanguage)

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

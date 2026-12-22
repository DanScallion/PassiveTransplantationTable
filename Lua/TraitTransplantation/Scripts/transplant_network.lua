local REQUEST = "[TraitTransplant:v1] "
local REPLY = "[TraitTransplant:reply:v1] "
local CHAT_RPC = "/Script/Pal.PalPlayerController:EnterChat_Receive"
local REPLY_RPC = "/Script/Engine.PlayerController:ClientMessage"
local GUID_PATTERN = string.rep("%x", 8) .. string.rep("%-" .. string.rep("%x", 8), 3)

local function read(argument)
    local value = argument:get()
    return type(value) == "string" and value or value:ToString()
end

local function parseRequest(message)
    local id = message:match("^rules (%x+)$")
    if id and #id == 8 then return id, "rules" end
    local token, quote, tableId, recipient, donor = message:match(
        "^swap (%x+) (%x+) (" .. GUID_PATTERN .. ") (" .. GUID_PATTERN .. ") (" .. GUID_PATTERN .. ")$")
    if not token or #token ~= 8 or not quote or #quote ~= 8 then return nil end
    return token, "swap", quote, tableId, recipient, donor
end

local function decodeRules(body)
    local fee, cross, ingot, cloth, solvent = body:match("^(%d+) ([01]) (%d+) (%d+) (%d+)$")
    if not fee then return nil end
    fee, ingot, cloth, solvent = tonumber(fee), tonumber(ingot), tonumber(cloth), tonumber(solvent)
    for _, value in ipairs({ fee, ingot, cloth, solvent }) do
        if value > 2147483647 then return nil end
    end
    return { fee = fee, crossSpecies = cross == "1", ingot = ingot, cloth = cloth, solvent = solvent }
end

local M = {}

function M.serve(ctx)
    -- Session state is keyed by the authoritative controller and expires after inactivity.
    local sessions = {}
    local function session(pc)
        local now = os.time()
        for key, entry in pairs(sessions) do
            if now - entry.updated > 300 then sessions[key] = nil end
        end
        local key, identity = ctx.identity(pc)
        if not key or not identity then return nil end
        local entry = sessions[key]
        if not entry or entry.identity ~= identity then
            entry = { identity = identity, updated = now }
            sessions[key] = entry
        end
        return entry, now
    end

    local function reply(pc, token, kind, body)
        pc:ClientMessage(REPLY .. token .. " " .. kind .. " " .. body, FName("None"), 0)
    end

    local function handle(pc, token, kind, quote, tableId, recipient, donor)
        if not ctx.valid(pc) or not pc:HasAuthority() then return end
        local entry, now = session(pc)
        if not entry then return end
        if kind == "rules" then
            if entry.quote == token then return end
            if entry.quotedAt and now - entry.quotedAt < 1 then return end
            local ruleText = ctx.rules()
            if not ruleText then return end
            entry.quote, entry.quotedAt = token, now
            entry.ruleText = ruleText
            reply(pc, token, "rules", entry.ruleText)
            ctx.log("dedicated transplant rules sent")
            return
        end

        if entry.lastSwap == token then return end
        if entry.swappedAt and now - entry.swappedAt < 2 then return end
        entry.lastSwap, entry.swappedAt, entry.updated = token, now, now
        if quote ~= entry.quote or not entry.quotedAt or now - entry.quotedAt > 120
            or entry.ruleText ~= ctx.rules() then
            reply(pc, token, "result", ctx.staleQuote)
            return
        end
        -- A quote authorizes one attempt. Retries require a fresh quote.
        entry.quote = nil
        local ok, message = pcall(ctx.transfer, pc, tableId, recipient, donor)
        if not ok then
            ctx.log("dedicated swap error: " .. tostring(message))
            message = ctx.failed
        end
        message = message or ctx.failed
        ctx.log("dedicated transplant result: " .. message)
        reply(pc, token, "result", message)
    end

    RegisterHook(CHAT_RPC, function(context, argument)
        local ok, err = pcall(function()
            local pc = context:get()
            if not ctx.valid(pc) or not pc:HasAuthority() then return end
            local message = read(argument)
            if #message > 200 or message:sub(1, #REQUEST) ~= REQUEST then return end
            local token, kind, quote, tableId, recipient, donor = parseRequest(message:sub(#REQUEST + 1))
            if not token then return end
            -- Leave native chat parameters untouched and handle the request after the RPC returns.
            ExecuteInGameThreadWithDelay(20, function()
                local handled, reason = pcall(handle, pc, token, kind, quote, tableId, recipient, donor)
                if not handled then ctx.log("dedicated request error: " .. tostring(reason)) end
            end)
        end)
        if not ok then ctx.log("dedicated request error: " .. tostring(err)) end
    end)
end

function M.connect(ctx)
    local pcAddress, quote, rules, waiting, sequence, quotedAt
    sequence = math.random(0, 0x7fffffff)
    local function requestId()
        sequence = (sequence + 1) & 0xffffffff
        return string.format("%08x", sequence)
    end

    local function reset(pc)
        pcAddress = pc and ctx.address(pc) or nil
        quote, rules, waiting, quotedAt = nil, nil, nil, nil
    end

    local function send(pc, kind, arguments)
        if waiting then return false end
        local token = requestId()
        local request = { token = token, kind = kind }
        waiting = request
        local body = REQUEST .. kind .. " " .. token .. (arguments and (" " .. arguments) or "")
        local ok, err = pcall(function() pc:EnterChat_Receive(body, 1) end)
        if not ok then
            waiting = nil
            ctx.log("could not send dedicated request: " .. tostring(err))
            return false
        end
        ExecuteInGameThreadWithDelay(5000, function()
            if waiting ~= request then return end
            waiting = nil
            ctx.log("dedicated transplant request timed out: " .. kind)
            if kind == "swap" then ctx.report(ctx.t("server_swap_unconfirmed")) end
        end)
        return true
    end

    local ok, err = pcall(RegisterHook, REPLY_RPC, function(context, argument)
        if not waiting then return end
        local success, reason = pcall(function()
            local incoming = context:get()
            if not pcAddress or ctx.address(incoming) ~= pcAddress then return end
            local message = read(argument)
            if message:sub(1, #REPLY) ~= REPLY then return end
            local token, kind, body = message:sub(#REPLY + 1):match("^(%x+) (%a+) (.*)$")
            if token ~= waiting.token then return end
            if kind == "rules" and waiting.kind == "rules" then
                local settings = decodeRules(body)
                if not settings then return end
                local speciesChanged = rules == nil or rules.crossSpecies ~= settings.crossSpecies
                quote, rules, waiting = token, settings, nil
                quotedAt = os.time()
                ctx.log("dedicated transplant rules received")
                ExecuteInGameThreadWithDelay(20, function() ctx.updated(speciesChanged) end)
            elseif kind == "result" and waiting.kind == "swap" then
                waiting = nil
                ExecuteInGameThreadWithDelay(20, function() ctx.report(body) end)
            end
        end)
        if not success then ctx.log("dedicated response error: " .. tostring(reason)) end
    end)
    if not ok then ctx.log("dedicated response hook unavailable: " .. tostring(err)) end

    return {
        reset = reset,
        rules = function() return rules end,
        requestRules = function(pc)
            if ctx.address(pc) ~= pcAddress then reset(pc) end
            if quote and os.time() - quotedAt < 30 then return true end
            return ok and send(pc, "rules")
        end,
        swap = function(pc, tableId, recipient, donor)
            if not ok or not quote or not tableId then return false end
            local previousQuote = quote
            if not send(pc, "swap", table.concat({ previousQuote, tableId, recipient, donor }, " ")) then return false end
            quote = nil
            return true
        end,
    }
end

return M

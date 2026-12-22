local function priceOption(config, key, label, description, default)
    return {
        key = key,
        type = "text",
        label = label,
        description = description,
        maxLength = 10,
        default = tostring(tonumber(config[key]) or default),
    }
end

return function(config, log, onChange)
    local source = debug.getinfo(1, "S").source
    local folder = source:match("^@(.*)[/\\][^/\\]+$")
    if not folder then return config, false end

    local ok, effective, registered = pcall(function()
        local library, loadError = loadfile(folder .. "/../../BetterModManager/Scripts/modconfig.lua")
        if not library then
            if loadError and loadError:find("cannot open", 1, true) then return config end
            error(loadError, 0)
        end

        local options = {
            { key = "ALLOW_CROSS_SPECIES", type = "toggle", label = "Allow Cross-Species Swaps",
                description = "Allow swaps between Pals of different species.", default = config.ALLOW_CROSS_SPECIES == true },
            { key = "DEBUG_FREE_COSTS", type = "toggle", label = "Debug Free Costs",
                description = "Make surgery and construction free for testing.", default = config.DEBUG_FREE_COSTS == true },
            { type = "header", label = "Prices" },
            priceOption(config, "FEE_GOLD", "Surgery Fee (Gold)", "Enter 0 for free surgery.", 50000),
            priceOption(config, "BUILD_REFINED_INGOT_COUNT", "Refined Ingots", "Enter 0 to remove this material.", 30),
            priceOption(config, "BUILD_HIGH_QUALITY_CLOTH_COUNT", "High Quality Cloth", "Enter 0 to remove this material.", 20),
            priceOption(config, "BUILD_CORROSIVE_SOLVENT_COUNT", "Corrosive Solvent", "Enter 0 to remove this material.", 10),
        }
        local result, byKey = {}, {}
        for key, value in pairs(config) do result[key] = value end
        for _, option in ipairs(options) do
            if option.key then byKey[option.key] = option end
        end

        local function update(key, value)
            local option = byKey[key]
            if not option then return false end
            if option.type == "text" then
                local count = tonumber(value)
                if count and count >= 0 and count <= 2147483647 and count % 1 == 0 then
                    value = count
                else
                    value = config[key]
                end
            elseif type(value) ~= "boolean" then
                return false
            end
            if result[key] == value then return false end
            result[key] = value
            return true
        end

        local settings = library().register({
            id = "TraitTransplantation",
            name = "Passive Transplantation Table",
            description = "Changes apply in the current session. Enter whole numbers for prices.",
            options = options,
            onChange = function(key, value)
                if update(key, value) then onChange(key) end
            end,
        })

        for key in pairs(byKey) do update(key, settings.values[key]) end
        return result, true
    end)
    if ok then return effective, registered == true end
    log("Better Mod Manager registration failed: " .. tostring(effective))
    return config, false
end

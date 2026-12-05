return function(config, log)
    local M = {}

    local english = require("lang.en")
    local active = english
    local activeCode = "en"

    local function load(code)
        if code == nil or code == "" then return nil end
        local ok, table_ = pcall(require, "lang." .. code)
        if ok and type(table_) == "table" then return table_ end
        return nil
    end

    local function gameCulture()
        local ok, tag = pcall(function()
            local library = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
            local okCulture, value = pcall(function() return library:GetCurrentCulture() end)
            if not okCulture or value == nil then value = library:GetCurrentLanguage() end
            if type(value) == "string" then return value end
            return value:ToString()
        end)
        if ok and type(tag) == "string" and tag ~= "" then return tag end
        return nil
    end

    function M.select()
        local wanted = config.LANGUAGE or "auto"
        if wanted == "auto" then wanted = gameCulture() or "en" end
        local tag = string.lower(wanted)
        local candidates = { tag, (string.gsub(tag, "_", "-")), string.match(tag, "^([a-z]+)") }
        for _, code in ipairs(candidates) do
            local found = code == "en" and english or load(code)
            if found then
                active, activeCode = found, code
                log("language: " .. code .. " (game culture " .. tostring(wanted) .. ")")
                return code
            end
        end
        active, activeCode = english, "en"
        log("language: no translation for " .. tostring(wanted) .. ", using English")
        return "en"
    end

    function M.t(key, ...)
        local text = active[key]
        if text == nil then text = english[key] end
        if text == nil then return key end
        if select("#", ...) > 0 then
            local ok, formatted = pcall(string.format, text, ...)
            if ok then return formatted end
            local okEnglish, fallback = pcall(string.format, english[key] or key, ...)
            return okEnglish and fallback or text
        end
        return text
    end

    function M.code() return activeCode end

    return M
end

local scripts = arg[1]
local code = arg[2]
if scripts == nil or code == nil then
    print("usage: lua check_translation.lua <path to Scripts folder> <language code, e.g. de>")
    os.exit(2)
end
package.path = scripts .. "/?.lua;" .. package.path

local okEnglish, english = pcall(require, "lang.en")
local okOther, other = pcall(require, "lang." .. code)
if not okEnglish then print("cannot load lang/en.lua: " .. tostring(english)) os.exit(2) end
if not okOther then print("cannot load lang/" .. code .. ".lua: " .. tostring(other)) os.exit(2) end

local problems = 0
local keys = {}
for key in pairs(english) do table.insert(keys, key) end
table.sort(keys)

local function placeholders(text)
    local list = {}
    for p in string.gmatch(text, "%%[ds]") do table.insert(list, p) end
    return table.concat(list, " ")
end

for _, key in ipairs(keys) do
    if other[key] == nil then
        print("missing (English will be shown): " .. key)
    elseif type(other[key]) ~= "string" then
        print("not a text: " .. key)
        problems = problems + 1
    elseif placeholders(other[key]) ~= placeholders(english[key]) then
        print(string.format("placeholders differ in %s: English has [%s], %s has [%s]", key,
            placeholders(english[key]), code, placeholders(other[key])))
        problems = problems + 1
    end
end
for key in pairs(other) do
    if english[key] == nil then
        print("unknown key (ignored by the mod): " .. key)
    end
end
print(problems == 0 and ("lang/" .. code .. ".lua is usable") or (problems .. " problem(s) in lang/" .. code .. ".lua"))
os.exit(problems == 0 and 0 or 1)

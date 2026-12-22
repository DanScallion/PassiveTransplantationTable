local TABLE_PATH = "/Game/Pal/DataTable/MapObject/Building/DT_BuildObjectDataTable.DT_BuildObjectDataTable"
local COUNT_FIELDS = { "Material1_Count", "Material2_Count", "Material3_Count" }

local function unwrap(value)
    local ok, result = pcall(function() return value:get() end)
    if ok then return result end
    return value
end

local function hasCounts(row, counts)
    if row == nil then return false end
    for index, field in ipairs(COUNT_FIELDS) do
        if row[field] ~= counts[index] then return false end
    end
    return true
end

local function readCounts(row)
    local counts = {}
    for index, field in ipairs(COUNT_FIELDS) do counts[index] = row[field] end
    return counts
end

local function writeCounts(row, counts)
    for index, field in ipairs(COUNT_FIELDS) do row[field] = counts[index] end
end

local function visitRecipe(map, id, toString, matchKey, visit)
    local matched
    map.BuildObjectDataIdMap:ForEach(function(keyRef, rowRef)
        if matched then return end
        local key = toString(unwrap(keyRef))
        local row = unwrap(rowRef)
        if key == nil or row == nil then return end
        if matchKey then
            if key ~= matchKey then return end
        elseif key ~= id and toString(row.MapObjectId) ~= id then
            return
        end
        matched = key
        visit(row, key)
        return true
    end)
    return matched
end

local function readWorldRecipe(map, key)
    return unwrap(map.BuildObjectDataIdMap:Find(FName(key)))
end

return function(buildingId, readCost, log, valid, toString)
    local lastError
    local changedDefaults = false
    return function(worldReady)
        local counts = {
            readCost("BUILD_REFINED_INGOT_COUNT", 30),
            readCost("BUILD_HIGH_QUALITY_CLOTH_COUNT", 20),
            readCost("BUILD_CORROSIVE_SOLVENT_COUNT", 10),
        }
        local custom = counts[1] ~= 30 or counts[2] ~= 20 or counts[3] ~= 10
        if not custom and not changedDefaults then return true end
        if not worldReady() then return false end

        local undo = {}
        local ok, ready = pcall(function()
            local dataTable = StaticFindObject(TABLE_PATH)
            if not valid(dataTable) then return false end

            local function findRecipe() return dataTable:FindRow(buildingId) end
            local recipe = findRecipe()
            if recipe == nil then return false end

            -- The game uses a separate recipe map after loading the world.
            local foundWorldRecipe = false
            for _, map in ipairs(FindAllOf("PalBuildObjectDataMap") or {}) do
                if valid(map) and not map:GetFullName():find("Default__", 1, true) then
                    local key = visitRecipe(map, buildingId, toString, nil, function(row, rowKey)
                        if hasCounts(row, counts) then return end
                        local before = readCounts(row)
                        undo[#undo + 1] = function()
                            assert(valid(map), "world recipe map disappeared before rollback")
                            local restored = visitRecipe(map, buildingId, toString, rowKey, function(current)
                                writeCounts(current, before)
                                assert(hasCounts(current, before), "could not restore world recipe counts")
                            end)
                            assert(restored, "world recipe disappeared before rollback")
                            assert(hasCounts(readWorldRecipe(map, rowKey), before),
                                "world recipe rollback read-back differs from original values")
                        end
                        writeCounts(row, counts)
                    end)
                    if key then
                        assert(hasCounts(readWorldRecipe(map, key), counts),
                            "world construction cost read-back differs from requested values")
                        foundWorldRecipe = true
                    end
                end
            end
            if not foundWorldRecipe then return false end

            if not hasCounts(recipe, counts) then
                local before = readCounts(recipe)
                undo[#undo + 1] = function()
                    local current = assert(findRecipe(), "table recipe disappeared before rollback")
                    writeCounts(current, before)
                    assert(hasCounts(findRecipe(), before), "could not restore table recipe counts")
                end
                writeCounts(recipe, counts)
            end
            assert(hasCounts(findRecipe(), counts), "table recipe cost read-back differs from requested values")
            changedDefaults = custom
            return true
        end)
        if ok then
            lastError = nil
            if ready and #undo > 0 then
                log(string.format("world build cost verified: %d refined ingots, %d high quality cloth, %d corrosive solvent",
                    counts[1], counts[2], counts[3]))
            end
            return ready
        end
        for index = #undo, 1, -1 do
            local restored, err = pcall(undo[index])
            if not restored then
                changedDefaults = true
                log("could not roll back custom build cost: " .. tostring(err))
            end
        end
        if ready ~= lastError then
            log("could not apply custom build cost: " .. tostring(ready))
            lastError = ready
        end
        return false
    end
end

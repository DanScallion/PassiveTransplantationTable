return function(ctx)
    local M = {}

    local BUTTON_CLASS = "/Game/Pal/Blueprint/UI/System/Style/WBP_PalInvisibleButton.WBP_PalInvisibleButton_C"
    local BUTTON_BASE = "/Game/Pal/Blueprint/UI/System/Style/WBP_PalCommonButtonBase.WBP_PalCommonButtonBase_C"
    local WINDOW_ROWS = 10
    local Z_ORDER = 600
    local RF_MARK_AS_ROOT_SET = 0x80

    local VISIBLE, COLLAPSED, HIT_TEST_INVISIBLE = 0, 1, 3
    local FILL, LEFT, CENTER = 0, 1, 2

    local COLOR = {
        dim = { R = 0, G = 0, B = 0, A = 0.92 },
        panel = { R = 0.006, G = 0.009, B = 0.014, A = 1 },
        row = { R = 0.02, G = 0.028, B = 0.04, A = 1 },
        rowHover = { R = 0.06, G = 0.085, B = 0.12, A = 1 },
        button = { R = 0.05, G = 0.07, B = 0.1, A = 1 },
        buttonHover = { R = 0.12, G = 0.16, B = 0.22, A = 1 },
        operate = { R = 0.55, G = 0.12, B = 0.06, A = 1 },
        operateHover = { R = 0.8, G = 0.2, B = 0.1, A = 1 },
        title = { R = 1, G = 0.55, B = 0.2, A = 1 },
        text = { R = 0.85, G = 0.87, B = 0.9, A = 1 },
        muted = { R = 0.45, G = 0.5, B = 0.56, A = 1 },
    }

    local log, valid, toString = ctx.log, ctx.valid, ctx.toString

    local buttons = {}
    local hooked = false
    local window = nil
    local panel = nil
    local watch = nil

    local function native(path)
        local object = StaticFindObject(path)
        if valid(object) then return object end
        return nil
    end

    local function loadClass(path)
        local class = native(path)
        if class then return class end
        pcall(LoadAsset, path)
        class = native(path)
        if class then
            pcall(function()
                local holder = StaticConstructObject(native("/Script/UMG.Image"), class:GetOuter(), FName("None"),
                    RF_MARK_AS_ROOT_SET)
                holder:SetBrushResourceObject(class)
            end)
        end
        return class
    end

    local function new(name, outer)
        local class = native("/Script/UMG." .. name)
        if not class then error("no UMG class " .. name) end
        return StaticConstructObject(class, outer, 0, 0, 0, nil, false, false, nil)
    end

    local function create(owner, class)
        return native("/Script/UMG.Default__WidgetBlueprintLibrary"):Create(owner, class, nil)
    end

    local function margin(l, t, r, b)
        return { Left = l, Top = t or l, Right = r or l, Bottom = b or t or l }
    end

    local function fill(slot)
        slot:SetHorizontalAlignment(FILL)
        slot:SetVerticalAlignment(FILL)
        return slot
    end

    local function children(widget)
        local list = {}
        pcall(function()
            for i = 0, widget:GetChildrenCount() - 1 do table.insert(list, widget:GetChildAt(i)) end
        end)
        return list
    end

    local function findIn(root, className)
        local class = native("/Script/UMG." .. className)
        if not class or not valid(root) then return nil end
        local queue = { root }
        local head = 1
        while queue[head] ~= nil and head < 3000 do
            local widget = queue[head]
            head = head + 1
            local okIs, is = pcall(function() return widget:IsA(class) end)
            if okIs and is then return widget end
            for _, child in ipairs(children(widget)) do table.insert(queue, child) end
        end
        return nil
    end

    local function treeRoot(owner)
        local ok, root = pcall(function() return owner.WidgetTree.RootWidget end)
        if ok and valid(root) then return root end
        return nil
    end

    local function property(object, name)
        local ok, value = pcall(function() return object[name] end)
        if ok and valid(value) then return value end
        return nil
    end

    local function isShown(widget)
        local ok, shown = pcall(function() return widget:IsVisible() end)
        return ok and shown == true
    end

    local function paint(image, color)
        pcall(function() image:SetColorAndOpacity(color) end)
    end

    local function tint(text, color)
        pcall(function() text:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end)
    end

    local function newText(env, content, size, color)
        local text = new("TextBlock", env.tree)
        pcall(function()
            if env.fontSource then text:SetFont(env.fontSource.Font) end
            local font = text.Font
            font.Size = size
            text:SetFont(font)
        end)
        text:SetText(FText(content or ""))
        tint(text, color or COLOR.text)
        return text
    end

    local function sized(env, content, width, height)
        local box = new("SizeBox", env.tree)
        if width then box:SetWidthOverride(width) end
        if height then box:SetHeightOverride(height) end
        box:SetContent(content)
        return box
    end

    local function register(button, entry)
        entry.button = button
        entry.name = button:GetFullName()
        buttons[button:GetAddress()] = entry
        return entry
    end

    local function entryOf(button)
        if not valid(button) then return nil end
        local entry = buttons[button:GetAddress()]
        if entry and valid(entry.button) and entry.name == button:GetFullName() then return entry end
        return nil
    end

    local function ensureHooks()
        if hooked then return true end
        if not loadClass(BUTTON_BASE) then
            log("menu: button base class not loaded")
            return false
        end
        local okClick, errClick = pcall(RegisterHook, BUTTON_BASE .. ":BP_OnClicked", function(context)
            local entry = entryOf(context:get())
            if entry and entry.action then
                local ok, err = pcall(entry.action)
                if not ok then log("menu click error: " .. tostring(err)) end
            end
        end)
        if not okClick then
            log("menu: click hook failed: " .. tostring(errClick))
            return false
        end
        pcall(RegisterHook, BUTTON_BASE .. ":BP_OnHovered", function(context)
            local entry = entryOf(context:get())
            if entry and entry.back then paint(entry.back, entry.hover) end
        end)
        pcall(RegisterHook, BUTTON_BASE .. ":BP_OnUnhovered", function(context)
            local entry = entryOf(context:get())
            if entry and entry.back then paint(entry.back, entry.color) end
        end)
        hooked = true
        return true
    end

    local function newButton(env, label, width, height, color, hover, action, size)
        local back = new("Image", env.tree)
        paint(back, color)
        local text = newText(env, label, size or 16, COLOR.text)
        text:SetVisibility(HIT_TEST_INVISIBLE)
        local button = create(env.owner, env.buttonClass)
        local stack = new("Overlay", env.tree)
        fill(stack:AddChildToOverlay(back))
        local textSlot = stack:AddChildToOverlay(text)
        textSlot:SetHorizontalAlignment(width and CENTER or LEFT)
        textSlot:SetVerticalAlignment(CENTER)
        textSlot:SetPadding(margin(12, 0))
        fill(stack:AddChildToOverlay(button))
        local entry = register(button, { back = back, text = text, color = color, hover = hover, action = action })
        entry.widget = sized(env, stack, width, height)
        return entry
    end

    local function setEntry(entry, label, action, visible)
        entry.text:SetText(FText(label or ""))
        entry.action = action
        paint(entry.back, entry.color)
        entry.widget:SetVisibility(visible and VISIBLE or COLLAPSED)
    end

    local function environment(owner)
        local env = { owner = owner, tree = owner.WidgetTree }
        env.fontSource = findIn(treeRoot(owner), "TextBlock")
        env.buttonClass = loadClass(BUTTON_CLASS)
        if not env.buttonClass then error("button class not loaded") end
        return env
    end

    local function closeOwner(owner)
        if window and valid(window.root) then pcall(function() window.root:SetVisibility(COLLAPSED) end) end
        if panel and valid(panel.root) then pcall(function() panel.root:SetVisibility(COLLAPSED) end) end
        if not valid(owner) then return end
        for _, method in ipairs({ "CloseAction", "Close", "DeactivateWidget" }) do
            if pcall(function() owner[method](owner) end) then return end
        end
    end

    local function palLine(pal)
        local where = pal.source == "party" and "[party] " or ""
        return string.format("%s%s   %s", where, ctx.label(pal), ctx.traits(pal.passives))
    end

    local function pageCount(list, rows)
        return math.max(1, math.ceil(#list / rows))
    end

    local function operateAndClose(view)
        local recipientId, donorId = view.flow.recipient.id, view.flow.donor.id
        closeOwner(view.env.owner)
        ctx.operate(recipientId, donorId)
    end

    local function buildList(env, column, rows, rowHeight, fontSize, view)
        view.rows = {}
        for i = 1, rows do
            local row = newButton(env, "", nil, rowHeight, COLOR.row, COLOR.rowHover, nil, fontSize)
            column:AddChildToVerticalBox(row.widget):SetPadding(margin(0, 2))
            view.rows[i] = row
        end
    end

    local function renderList(view, list, onPick, rows)
        local flow = view.flow
        local pages = pageCount(list, rows)
        flow.page = math.min(math.max(1, flow.page), pages)
        for i, row in ipairs(view.rows) do
            local pal = list[(flow.page - 1) * rows + i]
            if pal then
                setEntry(row, palLine(pal), function() onPick(pal) end, true)
            else
                setEntry(row, "", nil, false)
            end
        end
        setEntry(view.prev, "< Prev", function() flow.page = flow.page - 1; view.render() end, flow.page > 1)
        setEntry(view.next, "Next >", function() flow.page = flow.page + 1; view.render() end, flow.page < pages)
        view.page:SetText(FText(string.format("Page %d / %d", flow.page, pages)))
    end

    local function hideList(view)
        for _, row in ipairs(view.rows) do setEntry(row, "", nil, false) end
        setEntry(view.prev, "< Prev", nil, false)
        setEntry(view.next, "Next >", nil, false)
        view.page:SetText(FText(""))
    end

    local function buildWindow(owner)
        local canvas = findIn(treeRoot(owner), "CanvasPanel")
        if not canvas then error("no canvas in the surgery screen") end
        local env = environment(owner)
        local view = { env = env }
        local column = new("VerticalBox", env.tree)
        column:AddChildToVerticalBox(newText(env, "TRAIT TRANSPLANTATION TABLE\u{2122}", 26, COLOR.title))
        view.step = newText(env, "", 17, COLOR.text)
        column:AddChildToVerticalBox(view.step):SetPadding(margin(0, 10, 0, 14))
        view.summary = newText(env, "", 16, COLOR.text)
        pcall(function() view.summary:SetAutoWrapText(true) end)
        column:AddChildToVerticalBox(view.summary):SetPadding(margin(0, 0, 0, 10))
        buildList(env, column, WINDOW_ROWS, 38, 15, view)

        local nav = new("HorizontalBox", env.tree)
        view.prev = newButton(env, "< Prev", 110, 36, COLOR.button, COLOR.buttonHover, nil)
        view.page = newText(env, "", 15, COLOR.muted)
        view.next = newButton(env, "Next >", 110, 36, COLOR.button, COLOR.buttonHover, nil)
        view.back = newButton(env, "Back", 120, 36, COLOR.button, COLOR.buttonHover, nil)
        view.cancel = newButton(env, "Cancel", 120, 36, COLOR.button, COLOR.buttonHover, function() closeOwner(owner) end)
        view.operate = newButton(env, "Operate", 160, 36, COLOR.operate, COLOR.operateHover, nil)
        nav:AddChildToHorizontalBox(view.prev.widget)
        nav:AddChildToHorizontalBox(view.page):SetPadding(margin(14, 8, 14, 0))
        nav:AddChildToHorizontalBox(view.next.widget)
        nav:AddChildToHorizontalBox(view.back.widget):SetPadding(margin(40, 0, 0, 0))
        nav:AddChildToHorizontalBox(view.cancel.widget):SetPadding(margin(10, 0, 0, 0))
        nav:AddChildToHorizontalBox(view.operate.widget):SetPadding(margin(10, 0, 0, 0))
        column:AddChildToVerticalBox(nav):SetPadding(margin(0, 14, 0, 0))
        column:AddChildToVerticalBox(newText(env, "Esc closes the table.", 13, COLOR.muted)):SetPadding(margin(0, 12, 0, 0))

        local panelBack = new("Image", env.tree)
        paint(panelBack, COLOR.panel)
        local box = new("Overlay", env.tree)
        fill(box:AddChildToOverlay(panelBack))
        box:AddChildToOverlay(column):SetPadding(margin(28))
        local dim = new("Image", env.tree)
        paint(dim, COLOR.dim)
        view.root = new("Overlay", env.tree)
        fill(view.root:AddChildToOverlay(dim))
        local boxSlot = view.root:AddChildToOverlay(sized(env, box, 980, nil))
        boxSlot:SetHorizontalAlignment(CENTER)
        boxSlot:SetVerticalAlignment(CENTER)
        local rootSlot = canvas:AddChildToCanvas(view.root)
        rootSlot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
        rootSlot:SetOffsets(margin(0))
        rootSlot:SetZOrder(Z_ORDER)

        view.render = function()
            local flow = view.flow
            if flow == nil then return end
            view.summary:SetVisibility(flow.step == "confirm" and VISIBLE or COLLAPSED)
            setEntry(view.operate, "Operate", function() operateAndClose(view) end, flow.step == "confirm")
            if flow.step == "confirm" then
                hideList(view)
                setEntry(view.back, "Back", function()
                    flow.step, flow.page, flow.donor = "donor", 1, nil
                    view.render()
                end, true)
                view.step:SetText(FText("Step 3/3: confirm the operation"))
                view.summary:SetText(FText(ctx.summary(flow.recipient, flow.donor)))
                return
            end
            local list = flow.step == "recipient" and flow.all or flow.donors
            if flow.step == "recipient" then
                view.step:SetText(FText(string.format(
                    "Step 1/3: choose your favourite, the Pal that receives the traits (%d Pals)", #list)))
            elseif #list == 0 then
                view.step:SetText(FText("Step 2/3: no other " .. tostring(flow.recipient.characterId)
                    .. " found in your party or Palbox."))
            else
                view.step:SetText(FText(string.format("Step 2/3: choose the donor for %s (%d of the same species)",
                    ctx.label(flow.recipient), #list)))
            end
            renderList(view, list, function(pal)
                if flow.step == "recipient" then
                    flow.recipient = pal
                    flow.donors = ctx.donorsFor(flow.all, pal)
                    flow.step, flow.page = "donor", 1
                else
                    flow.donor = pal
                    flow.step = "confirm"
                end
                view.render()
            end, WINDOW_ROWS)
            setEntry(view.back, "Back", function()
                flow.step, flow.page, flow.recipient, flow.donors = "recipient", 1, nil, nil
                view.render()
            end, flow.step == "donor")
        end
        return view
    end

    local function chipFrame(host, exclude)
        local best, bestArea = nil, 0
        for _, child in ipairs(children(host)) do
            local info = { name = "?", class = "?" }
            pcall(function() info.name = toString(child:GetFName()) or "?" end)
            pcall(function() info.class = toString(child:GetClass():GetFName()) or "?" end)
            local okLayout = pcall(function()
                local data = child.Slot.LayoutData
                info.left, info.top = data.Offsets.Left, data.Offsets.Top
                info.width, info.height = data.Offsets.Right, data.Offsets.Bottom
                info.stretch = data.Anchors.Minimum.X ~= data.Anchors.Maximum.X
                    or data.Anchors.Minimum.Y ~= data.Anchors.Maximum.Y
            end)
            log(string.format("menu: chip layer child %s (%s) size=%s x %s stretch=%s", info.name, info.class,
                tostring(info.width), tostring(info.height), tostring(info.stretch)))
            local mine = exclude ~= nil and child:GetAddress() == exclude:GetAddress()
            if okLayout and not mine and not info.stretch and info.width and info.height
                and info.width >= 200 and info.height >= 200 then
                local area = info.width * info.height
                if area > bestArea then best, bestArea = child, area end
            end
        end
        return best
    end

    local PAL_ROW_CLASS = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/Pal/WBP_Menu_PalList.WBP_Menu_PalList_C"
    local CLEAR = { R = 0, G = 0, B = 0, A = 0 }
    local ROW_HOVER = { R = 1, G = 1, B = 1, A = 0.08 }

    local PASSIVE_CLASS = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/Pal/WBP_MainMenu_Pal_Skill_Passive.WBP_MainMenu_Pal_Skill_Passive_C"
    local SETTER_NAMES = { "SetPassiveSkill", "SetupPassiveSkill", "Setup", "SetSkill", "SetPassive", "Set Passive Skill" }
    local LOCAL_PREFIXES = { "CallFunc_", "K2Node_", "Temp_", "Local" }
    local passiveSetter = nil

    local function isLocalVariable(name)
        if name == "ReturnValue" then return true end
        for _, prefix in ipairs(LOCAL_PREFIXES) do
            if string.sub(name, 1, #prefix) == prefix then return true end
        end
        return false
    end

    local function findPassiveSetter(class)
        local functions = {}
        pcall(function()
            class:ForEachFunction(function(fn)
                local name = toString(fn:GetFName()) or "?"
                local params = {}
                pcall(function()
                    fn:ForEachProperty(function(prop)
                        local pname = toString(prop:GetFName()) or "?"
                        if not isLocalVariable(pname) then
                            table.insert(params, { name = pname, class = toString(prop:GetClass():GetFName()) or "?" })
                        end
                    end)
                end)
                functions[name] = params
                local shown = {}
                for _, p in ipairs(params) do table.insert(shown, p.name .. ":" .. p.class) end
                log("menu: passive tile fn " .. name .. "(" .. table.concat(shown, ", ") .. ")")
            end)
        end)
        for _, name in ipairs(SETTER_NAMES) do
            local params = functions[name]
            if params and #params == 1 and params[1].class == "NameProperty" then
                log("menu: passive tile setter " .. name .. "(" .. params[1].name .. ")")
                return name
            end
        end
        log("menu: no usable passive tile setter, traits stay as text")
        return false
    end

    local DEFAULT_TILE = { width = 280, height = 42 }
    local tileSize = nil
    local tileTraced = false
    local tileTraceCount = 0

    local function measureTile(owner)
        if tileSize then return tileSize end
        local page = property(owner, "WBP_OperatingTable_TabPage")
        local tile = page and property(page, "WBP_MainMenu_Pal_Skill_Passive")
        local size = nil
        if tile then
            pcall(function()
                local data = tile.Slot.LayoutData
                if data.Offsets.Right > 50 and data.Offsets.Bottom > 10 then
                    size = { width = data.Offsets.Right, height = data.Offsets.Bottom }
                end
            end)
            if size == nil then
                pcall(function()
                    local desired = tile:GetDesiredSize()
                    if desired.X > 50 and desired.Y > 10 then size = { width = desired.X, height = desired.Y } end
                end)
            end
        end
        tileSize = size or DEFAULT_TILE
        log(string.format("menu: trait tile size %.0f x %.0f (%s)", tileSize.width, tileSize.height,
            size and "measured" or "default"))
        return tileSize
    end

    local function traceTileEvents()
        if tileTraced then return end
        tileTraced = true
        local class = native(PASSIVE_CLASS)
        if not class then return end
        local names = {}
        pcall(function()
            class:ForEachFunction(function(fn)
                local name = toString(fn:GetFName()) or "?"
                if string.find(name, "AnmEvent_", 1, true) or name == "SetPassiveSkill" or name == "Clear" then
                    table.insert(names, name)
                end
            end)
        end)
        for _, name in ipairs(names) do
            pcall(RegisterHook, PASSIVE_CLASS .. ":" .. name, function(context)
                if tileTraceCount >= 120 then return end
                tileTraceCount = tileTraceCount + 1
                local okAddress, address = pcall(function() return context:get():GetAddress() end)
                log(string.format("tile trace %s on %s", name, okAddress and string.format("%x", address) or "?"))
            end)
        end
    end

    local function newTraitTiles(env, passives)
        local class = loadClass(PASSIVE_CLASS)
        if passiveSetter == nil then passiveSetter = class and findPassiveSetter(class) or false end
        if not passiveSetter or not class then return nil end
        if ctx.traceTiles then traceTileEvents() end
        local width = tonumber(ctx.tileWidth) or 230
        local height = tonumber(ctx.tileHeight) or 40
        local columns = tonumber(ctx.tileColumns) or 2
        local grid = new("UniformGridPanel", env.tree)
        pcall(function() grid:SetSlotPadding(margin(2)) end)
        for index, id in ipairs(passives or {}) do
            local ok, tile = pcall(function()
                local widget = create(env.owner, class)
                widget[passiveSetter](widget, FName(id))
                return widget
            end)
            if ok and tile then
                local row = (index - 1) // columns
                local column = (index - 1) % columns
                local placed, err = pcall(function()
                    grid:AddChildToUniformGrid(sized(env, tile, width, height), row, column)
                end)
                if not placed then log("menu: trait tile placement failed: " .. tostring(err)) end
            else
                log("menu: trait tile failed for " .. tostring(id) .. ": " .. tostring(tile))
            end
        end
        return grid
    end

    local function newPalRow(env, rowClass, pal, action)
        local palWidget = create(env.owner, rowClass)
        local bound, err = pcall(function() palWidget:BindFromHandle(pal.handle) end)
        if not bound then log("menu: BindFromHandle failed for " .. ctx.label(pal) .. ": " .. tostring(err)) end
        local okTiles, traitsWidget = pcall(newTraitTiles, env, pal.passives)
        if not okTiles or traitsWidget == nil then
            if not okTiles then log("menu: trait tiles failed: " .. tostring(traitsWidget)) end
            traitsWidget = newText(env, ctx.traits(pal.passives), 14, COLOR.text)
            pcall(function() traitsWidget:SetAutoWrapText(true) end)
        end
        local line = new("HorizontalBox", env.tree)
        line:AddChildToHorizontalBox(sized(env, palWidget, tonumber(ctx.palRowWidth) or 290, nil))
        local textSlot = line:AddChildToHorizontalBox(traitsWidget)
        textSlot:SetPadding(margin(16, 0, 8, 0))
        textSlot:SetVerticalAlignment(CENTER)
        local back = new("Image", env.tree)
        paint(back, CLEAR)
        local button = create(env.owner, env.buttonClass)
        local stack = new("Overlay", env.tree)
        fill(stack:AddChildToOverlay(back))
        stack:AddChildToOverlay(line)
        fill(stack:AddChildToOverlay(button))
        register(button, { back = back, color = CLEAR, hover = ROW_HOVER, action = action })
        return stack
    end

    local function buildPanel(owner, host)
        local env = environment(owner)
        env.palRowClass = loadClass(PAL_ROW_CLASS)
        local view = { env = env, host = host }
        local column = new("VerticalBox", env.tree)
        column:AddChildToVerticalBox(newText(env, "TRAIT TRANSPLANTATION", 20, COLOR.title))
        view.step = newText(env, "", 15, COLOR.text)
        pcall(function() view.step:SetAutoWrapText(true) end)
        column:AddChildToVerticalBox(view.step):SetPadding(margin(0, 6, 0, 10))
        view.summary = newText(env, "", 14, COLOR.text)
        pcall(function() view.summary:SetAutoWrapText(true) end)
        column:AddChildToVerticalBox(view.summary):SetPadding(margin(0, 0, 0, 8))
        view.scroll = new("ScrollBox", env.tree)
        local scrollSlot = column:AddChildToVerticalBox(view.scroll)
        pcall(function() scrollSlot:SetSize({ SizeRule = 1, Value = 1 }) end)

        local nav = new("HorizontalBox", env.tree)
        view.back = newButton(env, "Back", 110, 34, COLOR.button, COLOR.buttonHover, nil)
        view.operate = newButton(env, "Operate", 140, 34, COLOR.operate, COLOR.operateHover, nil)
        nav:AddChildToHorizontalBox(view.back.widget)
        nav:AddChildToHorizontalBox(view.operate.widget):SetPadding(margin(10, 0, 0, 0))
        column:AddChildToVerticalBox(nav):SetPadding(margin(0, 10, 0, 0))

        local back = new("Image", env.tree)
        paint(back, COLOR.panel)
        view.root = new("Overlay", env.tree)
        fill(view.root:AddChildToOverlay(back))
        fill(view.root:AddChildToOverlay(column)):SetPadding(margin(18))
        local slot = host:AddChildToCanvas(view.root)
        local frame = chipFrame(host, view.root)
        local placed = false
        if frame then
            placed = pcall(function() slot:SetLayout(frame.Slot.LayoutData) end)
            log("menu: panel placed over " .. tostring(toString(frame:GetFName())) .. (placed and "" or " FAILED"))
        end
        if not placed then
            slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
            slot:SetOffsets(margin(0))
        end
        slot:SetZOrder(Z_ORDER)

        local function addTo(widget, padding)
            pcall(function() view.scroll:AddChild(widget):SetPadding(padding or margin(0, 3)) end)
        end

        local function traitLine(caption, passives)
            local line = new("HorizontalBox", env.tree)
            local label = newText(env, caption, 14, COLOR.muted)
            local labelSlot = line:AddChildToHorizontalBox(sized(env, label, 70, nil))
            labelSlot:SetVerticalAlignment(CENTER)
            local okTiles, tiles = pcall(newTraitTiles, env, passives)
            if not okTiles or tiles == nil then
                tiles = newText(env, ctx.traits(passives), 14, COLOR.text)
            end
            line:AddChildToHorizontalBox(tiles)
            return line
        end

        local function palPreview(pal)
            local widget = create(env.owner, env.palRowClass)
            local bound, err = pcall(function() widget:BindFromHandle(pal.handle) end)
            if not bound then log("menu: BindFromHandle failed: " .. tostring(err)) end
            return sized(env, widget, tonumber(ctx.palRowWidth) or 290, nil)
        end

        local function fillConfirm()
            pcall(function() view.scroll:ClearChildren() end)
            local flow = view.flow
            for _, part in ipairs({
                { caption = "Your favourite", pal = flow.recipient, now = flow.recipient.passives, after = flow.donor.passives },
                { caption = "Donor", pal = flow.donor, now = flow.donor.passives, after = flow.recipient.passives },
            }) do
                addTo(newText(env, part.caption, 16, COLOR.title), margin(0, 8, 0, 2))
                local okPal, preview = pcall(palPreview, part.pal)
                if okPal then addTo(preview) else log("menu: preview failed: " .. tostring(preview)) end
                local okNow, nowLine = pcall(traitLine, "now", part.now)
                if okNow then addTo(nowLine) end
                local okAfter, afterLine = pcall(traitLine, "after", part.after)
                if okAfter then addTo(afterLine) end
            end
            local cost = newText(env, ctx.costText(), 14, COLOR.text)
            pcall(function() cost:SetAutoWrapText(true) end)
            addTo(cost, margin(0, 12, 0, 0))
        end

        local function fillDonors()
            pcall(function() view.scroll:ClearChildren() end)
            local flow = view.flow
            for _, pal in ipairs(flow.donors) do
                local ok, row = pcall(newPalRow, env, env.palRowClass, pal, function()
                    flow.donor = pal
                    flow.step, flow.filled = "confirm", nil
                    view.render()
                end)
                if ok then
                    pcall(function() view.scroll:AddChild(row):SetPadding(margin(0, 3)) end)
                else
                    log("menu: donor row failed: " .. tostring(row))
                end
            end
        end

        view.render = function()
            local flow = view.flow
            if flow == nil then return end
            local confirm = flow.step == "confirm"
            view.summary:SetVisibility(COLLAPSED)
            setEntry(view.operate, "Operate", function() operateAndClose(view) end, confirm)
            if not env.palRowClass then
                log("menu: Pal row class not loaded")
                return
            end
            if confirm then
                setEntry(view.back, "Back", function()
                    flow.step, flow.donor, flow.filled = "donor", nil, nil
                    view.render()
                end, true)
                view.step:SetText(FText("Confirm the transplant"))
                if flow.filled ~= "confirm" then
                    fillConfirm()
                    flow.filled = "confirm"
                end
                return
            end
            setEntry(view.back, "Back", nil, false)
            if #flow.donors == 0 then
                view.step:SetText(FText("No other Pal of the same species in your party or Palbox to take traits from."))
            else
                view.step:SetText(FText(string.format("Choose the donor (%d of the same species)", #flow.donors)))
            end
            if flow.filled ~= "donors" then
                fillDonors()
                flow.filled = "donors"
            end
        end
        return view
    end

    local function hostCanvas(owner)
        local itemCanvas = property(owner, "Canvas_ItemList")
        if not itemCanvas then return nil, nil end
        local canvasClass = native("/Script/UMG.CanvasPanel")
        local okIs, is = pcall(function() return itemCanvas:IsA(canvasClass) end)
        if okIs and is then return itemCanvas, itemCanvas end
        return findIn(itemCanvas, "CanvasPanel"), itemCanvas
    end

    local SURGERY_SCREEN = "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/OperatingTable/WBP_OperatingTable.WBP_OperatingTable_C"
    local screenHooked = false

    local function isAttached(owner)
        return watch ~= nil and valid(owner) and valid(watch.owner) and owner:GetAddress() == watch.owner:GetAddress()
    end

    local function showPanel(owner, recipient)
        local host = hostCanvas(owner)
        if not host then
            log("menu: Canvas_ItemList not found on the surgery screen")
            return false
        end
        local reuse = panel ~= nil and valid(panel.root) and panel.host ~= nil and valid(panel.host)
            and panel.host:GetAddress() == host:GetAddress()
        if not reuse then
            panel = buildPanel(owner, host)
        end
        if recipient == nil then
            panel.flow = { step = "donor", page = 1, recipient = { characterId = "?" }, donors = {} }
            panel.root:SetVisibility(VISIBLE)
            panel.render()
            panel.step:SetText(FText("Click the Pal you want to keep on the left first, then open this list again."))
            log("menu: chip list opened before a Pal was clicked")
            return true
        end
        local all = ctx.collect()
        panel.flow = { step = "donor", page = 1, recipient = recipient, donors = ctx.donorsFor(all, recipient) }
        panel.recipientId = recipient.id
        panel.root:SetVisibility(VISIBLE)
        panel.render()
        log(string.format("menu: donor panel for %s with %d donors", ctx.label(recipient), #panel.flow.donors))
        return true
    end

    local function textWidgets(root)
        local found = {}
        local classes = {}
        for _, name in ipairs({ "TextBlock", "RichTextBlock" }) do
            local class = native("/Script/UMG." .. name)
            if class then table.insert(classes, class) end
        end
        if not valid(root) then return found end
        local userWidgetClass = native("/Script/UMG.UserWidget")
        local queue, head = { root }, 1
        while queue[head] ~= nil and head < 4000 do
            local widget = queue[head]
            head = head + 1
            for _, class in ipairs(classes) do
                local okIs, is = pcall(function() return widget:IsA(class) end)
                if okIs and is then
                    table.insert(found, widget)
                    break
                end
            end
            for _, child in ipairs(children(widget)) do table.insert(queue, child) end
            if userWidgetClass then
                local okUser, isUser = pcall(function() return widget:IsA(userWidgetClass) end)
                if okUser and isUser then
                    local inner = treeRoot(widget)
                    if inner then table.insert(queue, inner) end
                end
            end
        end
        return found
    end

    local function replaceTexts(root, replacements, tag)
        local changed = 0
        for _, widget in ipairs(textWidgets(root)) do
            local okText, text = pcall(function() return widget:GetText():ToString() end)
            if okText and type(text) == "string" then
                local new = replacements[text]
                if new ~= nil and new ~= text then
                    if pcall(function() widget:SetText(FText(new)) end) then
                        changed = changed + 1
                        if ctx.logTextNames then
                            log(string.format("text %s: %s -> %s (%s)", tag, text, new,
                                tostring(toString(widget:GetFName()))))
                        end
                    end
                end
            end
        end
        return changed
    end

    M.replaceTexts = replaceTexts

    local function renameScreen(owner)
        if not ctx.screenTexts then return end
        local root = treeRoot(owner)
        if root then pcall(replaceTexts, root, ctx.screenTexts, "screen") end
    end

    local function onClickPalList(context, handleParam)
        local owner = context:get()
        if not isAttached(owner) then return end
        local okHandle, handle = pcall(function() return handleParam:get() end)
        if not okHandle or not valid(handle) then
            log("menu: clicked Pal unreadable")
            return
        end
        local recipient = ctx.palFromHandle(handle)
        watch.recipient = recipient
        renameScreen(owner)
        log("menu: recipient selected " .. (recipient and ctx.label(recipient) or "unreadable"))
        if recipient and panel and panel.flow and valid(panel.root) and isShown(panel.root) then
            pcall(showPanel, owner, recipient)
        end
    end

    local function onChipListOpened(context)
        local owner = context:get()
        if not isAttached(owner) then return end
        local ok, err = pcall(showPanel, owner, watch.recipient)
        if not ok then log("menu: donor panel failed: " .. tostring(err)) end
        renameScreen(owner)
    end

    local function ensureScreenHooks()
        if screenHooked then return true end
        local okClick, errClick = pcall(RegisterHook, SURGERY_SCREEN .. ":On Click Pal List", function(context, handle)
            local ok, err = pcall(onClickPalList, context, handle)
            if not ok then log("menu: pal click error: " .. tostring(err)) end
        end)
        local okChips, errChips = pcall(RegisterHook, SURGERY_SCREEN .. ":SetupPassiveChangeItem", function(context)
            local ok, err = pcall(onChipListOpened, context)
            if not ok then log("menu: chip list error: " .. tostring(err)) end
        end)
        if not okClick or not okChips then
            log("menu: surgery screen hooks failed: " .. tostring(errClick) .. " / " .. tostring(errChips))
            return false
        end
        screenHooked = true
        return true
    end

    local function hideGenderTab(owner)
        local tab = property(owner, "WBP_Buildup_TabButton_Gender")
        if tab then pcall(function() tab:SetVisibility(COLLAPSED) end) end
    end

    local SURGERY_CLASSES = {
        "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/OperatingTable/WBP_OperatingTable.WBP_OperatingTable_C",
        "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/OperatingTable/WBP_OperatingTable_TabPage.WBP_OperatingTable_TabPage_C",
        "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/OperatingTable/WBP_OperatingTable_ItemList.WBP_OperatingTable_ItemList_C",
        "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/Pal/WBP_Menu_PalList.WBP_Menu_PalList_C",
    }
    local described = false

    local function describeSurgeryClasses()
        if described then return end
        described = true
        for _, path in ipairs(SURGERY_CLASSES) do
            local class = native(path)
            local short = string.match(path, "%.([^.]+)$")
            if not class then
                log("discover " .. short .. ": class not loaded")
            else
                pcall(function()
                    class:ForEachProperty(function(prop)
                        log(string.format("discover %s var %s : %s", short, toString(prop:GetFName()) or "?",
                            toString(prop:GetClass():GetFName()) or "?"))
                    end)
                end)
                local names = {}
                pcall(function()
                    class:ForEachFunction(function(fn)
                        local name = toString(fn:GetFName()) or "?"
                        local params = {}
                        pcall(function()
                            fn:ForEachProperty(function(prop)
                                table.insert(params, (toString(prop:GetFName()) or "?") .. ":"
                                    .. (toString(prop:GetClass():GetFName()) or "?"))
                            end)
                        end)
                        log(string.format("discover %s fn %s(%s)", short, name, table.concat(params, ", ")))
                        table.insert(names, name)
                    end)
                end)
                for _, name in ipairs(names) do
                    if not string.find(name, "ExecuteUbergraph", 1, true) and not string.find(name, "Tick", 1, true)
                        and not string.find(name, "__DelegateSignature", 1, true) then
                        pcall(RegisterHook, path .. ":" .. name, function()
                            log("trace " .. short .. ":" .. name)
                        end)
                    end
                end
            end
        end
    end

    function M.attach(owner)
        if not ensureHooks() then return false end
        hideGenderTab(owner)
        if ctx.discoverOnly then
            pcall(describeSurgeryClasses)
            log("menu: discovery only, donor panel disabled")
            return true
        end
        if not property(owner, "Canvas_ItemList") then
            log("menu: the surgery screen has no Canvas_ItemList")
            return false
        end
        if not ensureScreenHooks() then return false end
        renameScreen(owner)
        if panel and valid(panel.root) then pcall(function() panel.root:SetVisibility(COLLAPSED) end) end
        watch = { owner = owner }
        log("menu: attached to the surgery screen")
        return true
    end

    function M.openWindow(owner)
        if not ensureHooks() then return false end
        local reuse = window ~= nil and valid(window.root) and window.env ~= nil
            and valid(window.env.owner) and window.env.owner:GetAddress() == owner:GetAddress()
        if not reuse then
            local ok, built = pcall(buildWindow, owner)
            if not ok then
                log("menu: window build failed: " .. tostring(built))
                window = nil
                return false
            end
            window = built
        end
        local all = ctx.collect()
        window.flow = { step = "recipient", page = 1, all = all }
        window.root:SetVisibility(VISIBLE)
        window.render()
        log(string.format("menu: window opened with %d Pals", #all))
        return true
    end

    return M
end

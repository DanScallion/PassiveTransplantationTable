return function(ctx)
    local M = {}

    local BUTTON_CLASS = "/Game/Pal/Blueprint/UI/System/Style/WBP_PalInvisibleButton.WBP_PalInvisibleButton_C"
    local BUTTON_BASE = "/Game/Pal/Blueprint/UI/System/Style/WBP_PalCommonButtonBase.WBP_PalCommonButtonBase_C"
    local Z_ORDER = 600
    local DONORS_PER_PAGE = 16
    local CLOSE_CHECK_MS = 100
    local RF_MARK_AS_ROOT_SET = 0x80

    local VISIBLE, COLLAPSED, HIDDEN, HIT_TEST_INVISIBLE = 0, 1, 2, 3
    local FILL, LEFT, CENTER = 0, 1, 2
    local NAV_LEFT, NAV_RIGHT, NAV_UP, NAV_DOWN = 0, 1, 2, 3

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
    local panel = nil
    local retiredRoot = nil
    local hiddenGender = nil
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
        entry.address = button:GetAddress()
        buttons[entry.address] = entry
        return entry
    end

    local function forgetDonorButtons(view)
        for _, entry in ipairs(view.donorButtons) do
            if buttons[entry.address] == entry then buttons[entry.address] = nil end
        end
        view.donorButtons = {}
    end

    local function clearScroll(view)
        forgetDonorButtons(view)
        if valid(view.scroll) then pcall(function() view.scroll:ClearChildren() end) end
    end

    local function retirePanel()
        if not panel then return end
        forgetDonorButtons(panel)
        for _, entry in ipairs({ panel.back, panel.operate, panel.previous, panel.next }) do
            if buttons[entry.address] == entry then buttons[entry.address] = nil end
        end
        retiredRoot = panel.rootId
        retiredRoot.pickerVisibility = panel.pickerVisibility
        panel = nil
    end

    local function findPanelRoot(host, identity)
        if not host or not identity then return nil end
        for _, widget in ipairs(children(host)) do
            if valid(widget) and widget:GetAddress() == identity.address
                and widget:GetFullName() == identity.name then return widget end
        end
        return nil
    end

    local function restorePickerHost(host, container, previous)
        if not previous then return end
        if previous.host ~= nil then host:SetVisibility(previous.host) end
        if previous.container ~= nil then container:SetVisibility(previous.container) end
    end

    local function removeRetiredRoot(host, container)
        local root = findPanelRoot(host, retiredRoot)
        if root then
            root:RemoveFromParent()
            restorePickerHost(host, container, retiredRoot.pickerVisibility)
        end
        retiredRoot = nil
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

    local function setFocusable(widget)
        if not valid(widget) then return false end
        local ok = pcall(function() widget:SetIsFocusable(true) end)
        if not ok then ok = pcall(function() widget:SetFocusable(true) end) end
        return ok
    end

    local navigationWarningLogged = false
    local function setNavigation(fromEntry, direction, toEntry)
        if not fromEntry or not toEntry or not valid(fromEntry.button) or not valid(toEntry.button) then return false end
        local ok, err = pcall(function() fromEntry.button:SetNavigationRuleExplicit(direction, toEntry.button) end)
        if not ok and not navigationWarningLogged then
            navigationWarningLogged = true
            log("menu: explicit gamepad navigation unavailable: " .. tostring(err))
        end
        return ok
    end

    local function focusEntry(entry)
        if not entry or not valid(entry.button) then return false end
        return pcall(function() entry.button:SetFocus() end)
    end

    local function newButton(env, label, width, height, color, hover, action, size)
        local back = new("Image", env.tree)
        paint(back, color)
        local text = newText(env, label, size or 16, COLOR.text)
        text:SetVisibility(HIT_TEST_INVISIBLE)
        local button = create(env.owner, env.buttonClass)
        setFocusable(button)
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

    local function hostCanvas(owner)
        local itemCanvas = property(owner, "Canvas_ItemList")
        if not itemCanvas then return nil end
        local canvasClass = native("/Script/UMG.CanvasPanel")
        local okIs, is = pcall(function() return itemCanvas:IsA(canvasClass) end)
        if okIs and is then return itemCanvas, itemCanvas end
        return findIn(itemCanvas, "CanvasPanel"), itemCanvas
    end

    local function showPicker(view, owner)
        local host, container = hostCanvas(owner)
        local root = findPanelRoot(host, view.rootId)
        if not root then return false end
        if not view.pickerVisibility then view.pickerVisibility = {} end
        local function reveal(widget, key)
            local visibility = widget:GetVisibility()
            if visibility ~= COLLAPSED and visibility ~= HIDDEN then return end
            if view.pickerVisibility[key] == nil then view.pickerVisibility[key] = visibility end
            widget:SetVisibility(VISIBLE)
        end
        reveal(container, "container")
        if host:GetAddress() ~= container:GetAddress() then reveal(host, "host") end
        root:SetVisibility(VISIBLE)
        return true
    end

    local function hidePicker(view, owner)
        local host, container = hostCanvas(owner)
        local root = findPanelRoot(host, view.rootId)
        if not root then return false end
        root:SetVisibility(COLLAPSED)
        restorePickerHost(host, container, view.pickerVisibility)
        view.pickerVisibility = nil
        return true
    end

    local function operateAndClose(view)
        if view.operating or not watch or panel ~= view then return end
        view.operating = true
        local session = watch
        local recipientId, donorId = view.flow.recipient.id, view.flow.donor.id
        ExecuteInGameThreadWithDelay(1, function()
            if watch ~= session or panel ~= view then return end
            local owner = ctx.findScreen(session.address, session.name)
            if owner == nil then
                watch = nil
                retirePanel()
                return
            end
            local ok, hidden = pcall(hidePicker, view, owner)
            if not ok or not hidden then
                view.operating = false
                ctx.windowFailed("close_failed")
                return
            end
            watch = nil

            local function restore(activeOwner)
                watch = session
                view.operating = false
                pcall(showPicker, view, activeOwner)
                ctx.windowFailed("close_failed")
            end

            local function requestClose(activeOwner, afterMethod)
                local method = ctx.closeScreen(activeOwner, afterMethod)
                if not method then
                    restore(activeOwner)
                    return
                end
                ExecuteInGameThreadWithDelay(CLOSE_CHECK_MS, function()
                    if watch ~= nil or panel ~= view then return end
                    local active = ctx.findScreen(session.address, session.name, true)
                    if active then
                        requestClose(active, method)
                    else
                        retirePanel()
                        ctx.operate(recipientId, donorId)
                    end
                end)
            end
            requestClose(owner)
        end)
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

    local function newTraitTiles(env, passives, compact)
        local class = loadClass(PASSIVE_CLASS)
        if passiveSetter == nil then passiveSetter = class and findPassiveSetter(class) or false end
        if not passiveSetter or not class then return nil end
        local width = compact and (tonumber(ctx.confirmTileWidth) or 360) or math.max(tonumber(ctx.tileWidth) or 260, 260)
        local height = compact and (tonumber(ctx.confirmTileHeight) or 40) or math.max(tonumber(ctx.tileHeight) or 40, 40)
        local columns = compact and (tonumber(ctx.confirmTileColumns) or 1) or math.min(tonumber(ctx.tileColumns) or 2, 2)
        local grid = new("UniformGridPanel", env.tree)
        pcall(function() grid:SetSlotPadding(margin(2)) end)
        for index, id in ipairs(passives or {}) do
            local ok, tile = pcall(function()
                local widget = create(env.owner, class)
                widget[passiveSetter](widget, FName(id))
                widget:SetVisibility(HIT_TEST_INVISIBLE)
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
        pcall(function() palWidget:SetVisibility(HIT_TEST_INVISIBLE) end)
        if not okTiles or traitsWidget == nil then
            if not okTiles then log("menu: trait tiles failed: " .. tostring(traitsWidget)) end
            traitsWidget = newText(env, ctx.traits(pal.passives), 14, COLOR.text)
            pcall(function() traitsWidget:SetAutoWrapText(true) end)
        end
        local line = new("HorizontalBox", env.tree)
        line:AddChildToHorizontalBox(sized(env, palWidget, math.max(tonumber(ctx.palRowWidth) or 290, 410), nil))
        local textSlot = line:AddChildToHorizontalBox(traitsWidget)
        textSlot:SetPadding(margin(16, 0, 8, 0))
        textSlot:SetVerticalAlignment(CENTER)
        local back = new("Image", env.tree)
        paint(back, CLEAR)
        local button = create(env.owner, env.buttonClass)
        setFocusable(button)
        local stack = new("Overlay", env.tree)
        fill(stack:AddChildToOverlay(back))
        stack:AddChildToOverlay(line)
        fill(stack:AddChildToOverlay(button))
        local entry = register(button, { back = back, color = CLEAR, hover = ROW_HOVER, action = action })
        return stack, entry
    end

    local function buildPanel(owner, host)
        local env = environment(owner)
        env.palRowClass = loadClass(PAL_ROW_CLASS)
        local view = { env = env, host = host, donorButtons = {} }
        local column = new("VerticalBox", env.tree)
        column:AddChildToVerticalBox(newText(env, ctx.t("panel_title"), 20, COLOR.title))
        view.step = newText(env, "", 15, COLOR.text)
        pcall(function() view.step:SetAutoWrapText(true) end)
        column:AddChildToVerticalBox(view.step):SetPadding(margin(0, 6, 0, 10))
        view.summary = newText(env, "", 14, COLOR.text)
        pcall(function() view.summary:SetAutoWrapText(true) end)
        column:AddChildToVerticalBox(view.summary):SetPadding(margin(0, 0, 0, 8))
        view.scroll = new("ScrollBox", env.tree)
        pcall(function() view.scroll:SetScrollWhenFocusChanges(1) end)
        local scrollSlot = column:AddChildToVerticalBox(view.scroll)
        pcall(function() scrollSlot:SetSize({ SizeRule = 1, Value = 1 }) end)

        local nav = new("HorizontalBox", env.tree)
        view.back = newButton(env, ctx.t("back"), 170, 34, COLOR.button, COLOR.buttonHover, nil)
        view.operate = newButton(env, ctx.t("operate"), 140, 34, COLOR.operate, COLOR.operateHover, nil)
        view.previous = newButton(env, ctx.t("donor_previous_page"), 130, 34, COLOR.button, COLOR.buttonHover, nil)
        view.next = newButton(env, ctx.t("donor_next_page"), 130, 34, COLOR.button, COLOR.buttonHover, nil)
        nav:AddChildToHorizontalBox(view.back.widget)
        nav:AddChildToHorizontalBox(view.operate.widget):SetPadding(margin(10, 0, 0, 0))
        nav:AddChildToHorizontalBox(view.previous.widget)
        nav:AddChildToHorizontalBox(view.next.widget):SetPadding(margin(10, 0, 0, 0))
        column:AddChildToVerticalBox(nav):SetPadding(margin(0, 10, 0, 0))

        local back = new("Image", env.tree)
        paint(back, COLOR.panel)
        view.root = new("Overlay", env.tree)
        view.rootId = { address = view.root:GetAddress(), name = view.root:GetFullName() }
        fill(view.root:AddChildToOverlay(back))
        fill(view.root:AddChildToOverlay(column)):SetPadding(margin(18))
        local slot = host:AddChildToCanvas(view.root)
        local frame = chipFrame(host, view.root)
        local placed = false
        if frame then
            placed = pcall(function() slot:SetLayout(frame.Slot.LayoutData) end)
            local width = tonumber(ctx.panelWidth)
            if placed and width then
                pcall(function()
                    local height = frame.Slot.LayoutData.Offsets.Bottom
                    slot:SetSize({ X = width, Y = height })
                end)
            end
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
            local label = newText(env, caption, 13, COLOR.text)
            local labelSlot = line:AddChildToHorizontalBox(sized(env, label, 70, nil))
            labelSlot:SetVerticalAlignment(1)
            labelSlot:SetPadding(margin(4, 0, 0, 0))
            local okTiles, tiles = pcall(newTraitTiles, env, passives, true)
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
            pcall(function() widget:SetVisibility(HIT_TEST_INVISIBLE) end)
            return sized(env, widget, tonumber(ctx.confirmPalRowWidth) or math.min(tonumber(ctx.palRowWidth) or 290, 230), nil)
        end

        local function fillConfirm()
            clearScroll(view)
            local flow = view.flow
            local review = new("HorizontalBox", env.tree)
            local function addSection(section, widget, padding)
                pcall(function() section:AddChildToVerticalBox(widget):SetPadding(padding or margin(0, 2)) end)
            end
            for _, part in ipairs({
                { caption = ctx.t("caption_recipient"), pal = flow.recipient, now = flow.recipient.passives, after = flow.donor.passives },
                { caption = ctx.t("caption_donor"), pal = flow.donor, now = flow.donor.passives, after = flow.recipient.passives },
            }) do
                local section = new("VerticalBox", env.tree)
                addSection(section, newText(env, part.caption, 15, COLOR.title), margin(0, 2, 0, 1))
                local okPal, preview = pcall(palPreview, part.pal)
                if okPal then addSection(section, preview, margin(0, 0, 0, 3)) else log("menu: preview failed: " .. tostring(preview)) end
                local okNow, nowLine = pcall(traitLine, ctx.t("now"), part.now)
                if okNow then
                    addSection(section, nowLine, margin(0, 1, 0, 2))
                    local divider = new("Image", env.tree)
                    paint(divider, { R = 0.45, G = 0.5, B = 0.56, A = 0.55 })
                    addSection(section, sized(env, divider, 440, 1), margin(0, 1, 0, 3))
                end
                local okAfter, afterLine = pcall(traitLine, ctx.t("after"), part.after)
                if okAfter then addSection(section, afterLine, margin(0, 1, 0, 3)) end
                local sectionSlot = review:AddChildToHorizontalBox(section)
                pcall(function() sectionSlot:SetSize({ SizeRule = 1, Value = 1 }) end)
                pcall(function() sectionSlot:SetPadding(margin(0, 0, 12, 0)) end)
            end
            addTo(review, margin(0, 2, 0, 3))
            local cost = newText(env, ctx.costText(), 13, COLOR.text)
            pcall(function() cost:SetAutoWrapText(true) end)
            addTo(cost, margin(0, 3, 0, 0))
        end
        local function fillDonors()
            clearScroll(view)
            local flow = view.flow
            local first = (flow.page - 1) * DONORS_PER_PAGE + 1
            local last = math.min(first + DONORS_PER_PAGE - 1, #flow.donors)
            for index = first, last do
                local pal = flow.donors[index]
                local ok, row, entry = pcall(newPalRow, env, env.palRowClass, pal, function()
                    if view.flow ~= flow or flow.step ~= "donor" then return end
                    flow.donor = pal
                    flow.focusDonorId = pal.id
                    flow.step, flow.filled = "confirm", nil
                    flow.focusAfterRender = true
                    view.render()
                end)
                if ok then
                    entry.palId = pal.id
                    table.insert(view.donorButtons, entry)
                    pcall(function() view.scroll:AddChild(row):SetPadding(margin(0, 3)) end)
                else
                    log("menu: donor row failed: " .. tostring(row))
                end
            end
            pcall(function() view.scroll:ScrollToStart() end)
        end

        local function configureNavigation(confirm, pages)
            local back, operate = view.back, view.operate
            local previous, nextPage = view.previous, view.next
            if confirm then
                setNavigation(back, NAV_LEFT, operate)
                setNavigation(back, NAV_RIGHT, operate)
                setNavigation(operate, NAV_LEFT, back)
                setNavigation(operate, NAV_RIGHT, back)
                setNavigation(back, NAV_UP, back)
                setNavigation(back, NAV_DOWN, operate)
                setNavigation(operate, NAV_UP, back)
                setNavigation(operate, NAV_DOWN, operate)
                return
            end

            local firstAction = (pages > 1 and previous) or back
            local lastAction = (pages > 1 and nextPage) or back
            local actionEntries = { back }
            if pages > 1 then
                actionEntries = { previous, nextPage, back }
                setNavigation(previous, NAV_LEFT, back)
                setNavigation(previous, NAV_RIGHT, nextPage)
                setNavigation(nextPage, NAV_LEFT, previous)
                setNavigation(nextPage, NAV_RIGHT, back)
                setNavigation(back, NAV_LEFT, nextPage)
                setNavigation(back, NAV_RIGHT, previous)
            else
                setNavigation(back, NAV_LEFT, back)
                setNavigation(back, NAV_RIGHT, back)
            end
            for _, entry in ipairs(view.donorButtons) do
                setNavigation(entry, NAV_UP, entry)
                setNavigation(entry, NAV_DOWN, entry)
                setNavigation(entry, NAV_LEFT, firstAction)
                setNavigation(entry, NAV_RIGHT, lastAction)
            end
            for index, entry in ipairs(view.donorButtons) do
                local above = view.donorButtons[index - 1] or view.donorButtons[#view.donorButtons]
                local below = view.donorButtons[index + 1] or view.donorButtons[1]
                setNavigation(entry, NAV_UP, above)
                setNavigation(entry, NAV_DOWN, below)
            end
            for _, entry in ipairs(actionEntries) do
                setNavigation(entry, NAV_UP, view.donorButtons[#view.donorButtons] or entry)
                setNavigation(entry, NAV_DOWN, view.donorButtons[1] or entry)
            end
        end

        local function focusDonorTarget(flow)
            local target = nil
            for _, entry in ipairs(view.donorButtons) do
                if flow.focusDonorId and entry.palId == flow.focusDonorId then target = entry; break end
            end
            target = target or view.donorButtons[1]
            if target then focusEntry(target) else focusEntry(view.back) end
        end

        view.render = function()
            local flow = view.flow
            if flow == nil then return end
            local confirm = flow.step == "confirm"
            view.summary:SetVisibility(COLLAPSED)
            setEntry(view.operate, ctx.t("operate"), function() operateAndClose(view) end, confirm)
            local pages = math.max(1, (#flow.donors + DONORS_PER_PAGE - 1) // DONORS_PER_PAGE)
            local function changePage(delta)
                local page = math.max(1, math.min(pages, flow.page + delta))
                if page == flow.page then return end
                flow.page = page
                flow.focusDonorId = nil
                flow.filled = nil
                flow.focusAfterRender = true
                view.render()
            end
            setEntry(view.previous, ctx.t("donor_previous_page"), function() changePage(-1) end, not confirm and pages > 1)
            setEntry(view.next, ctx.t("donor_next_page"), function() changePage(1) end, not confirm and pages > 1)
            if not env.palRowClass then
                log("menu: Pal row class not loaded")
                return
            end
            if confirm then
                setEntry(view.back, ctx.t("back"), function()
                    if view.operating then return end
                    flow.step, flow.donor, flow.filled = "donor", nil, nil
                    flow.focusAfterRender = true
                    view.render()
                end, true)
                view.step:SetText(FText(ctx.t("step_confirm")))
                if flow.filled ~= "confirm" then
                    fillConfirm()
                    flow.filled = "confirm"
                end
                configureNavigation(true, pages)
                if flow.focusAfterRender then
                    flow.focusAfterRender = false
                    focusEntry(view.back)
                end
                return
            end
            setEntry(view.back, ctx.t("donor_pick_recipient"), function()
                if not watch or panel ~= view then return end
                local active = ctx.findScreen(watch.address, watch.name)
                if not active or not hidePicker(view, active) then return end
                clearScroll(view)
                view.flow = nil
            end, flow.recipient.id ~= nil)
            if pages > 1 then
                view.summary:SetText(FText(ctx.t("donor_page", flow.page, pages)))
                view.summary:SetVisibility(VISIBLE)
            end
            local crossSpecies = ctx.allowCrossSpecies()
            if #flow.donors == 0 then
                view.step:SetText(FText(ctx.t(crossSpecies and "step_no_donor_any_species" or "step_no_donor")))
            else
                local key = crossSpecies and "step_choose_donor_any_species" or "step_choose_donor"
                view.step:SetText(FText(ctx.t(key, #flow.donors)))
            end
            if flow.filled ~= "donors" then
                fillDonors()
                flow.filled = "donors"
            end
            configureNavigation(false, pages)
            if flow.focusAfterRender then
                flow.focusAfterRender = false
                focusDonorTarget(flow)
            end
        end
        return view
    end

    local SURGERY_SCREEN = "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/OperatingTable/WBP_OperatingTable.WBP_OperatingTable_C"
    local clickHooked, chipHooked, genderHooked = false, false, false

    local function isAttached(owner)
        return watch ~= nil and valid(owner) and owner:GetAddress() == watch.address and owner:GetFullName() == watch.name
    end

    local function selectPassiveTab(owner, session)
        session.switchingTab = true
        local selected, err = pcall(function() owner:SwitchPassive() end)
        session.switchingTab = false
        if not selected then log("menu: could not select passive tab: " .. tostring(err)) end

        local gender = property(owner, "WBP_Buildup_TabButton_Gender")
        if not gender then return selected end
        if not hiddenGender or hiddenGender.address ~= session.address or hiddenGender.name ~= session.name then
            local read, visibility = pcall(function() return gender:GetVisibility() end)
            hiddenGender = { address = session.address, name = session.name, visibility = read and visibility or VISIBLE }
        end
        pcall(function() gender:SetVisibility(COLLAPSED) end)
        return selected
    end

    local function onGenderSwitched(context)
        if context == nil or not watch or watch.switchingTab or watch.tabResetPending then return end
        local owner = context:get()
        if not isAttached(owner) then return end
        local session = watch
        session.tabResetPending = true
        ExecuteInGameThreadWithDelay(1, function()
            session.tabResetPending = false
            if watch ~= session then return end
            local active = ctx.findScreen(session.address, session.name, true)
            if active and selectPassiveTab(active, session) then
                if panel and panel.flow and not panel.operating then pcall(showPicker, panel, active) end
                log("menu: restored the passive tab after a gender tab switch")
            end
        end)
    end

    local function showPanel(owner, recipient)
        local host, container = hostCanvas(owner)
        if not host then
            log("menu: Canvas_ItemList not found on the surgery screen")
            return false
        end
        local reuse = panel ~= nil and valid(panel.root) and panel.host ~= nil and valid(panel.host)
            and panel.host:GetAddress() == host:GetAddress()
        if not reuse then
            retirePanel()
            removeRetiredRoot(host, container)
            panel = buildPanel(owner, host)
        end
        if recipient == nil then
            panel.flow = { step = "donor", page = 1, recipient = { characterId = "?" }, donors = {}, focusAfterRender = false }
            if not showPicker(panel, owner) then return false end
            panel.render()
            panel.step:SetText(FText(ctx.t("step_click_first")))
            log("menu: chip list opened before a Pal was clicked")
            return true
        end
        local all = ctx.collect()
        panel.flow = { step = "donor", page = 1, recipient = recipient, donors = ctx.donorsFor(all, recipient), focusAfterRender = true }
        panel.recipientId = recipient.id
        if not showPicker(panel, owner) then return false end
        panel.render()
        log(string.format("menu: donor panel for %s with %d donors", ctx.label(recipient), #panel.flow.donors))
        return true
    end

    local function textWidgets(root, excluded)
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
            for _, child in ipairs(children(widget)) do
                if valid(child) and not (excluded and child:GetAddress() == excluded.address
                    and child:GetFullName() == excluded.name) then
                    table.insert(queue, child)
                end
            end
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

    local function replaceTexts(root, replacements, tag, excluded)
        local changed = 0
        for _, widget in ipairs(textWidgets(root, excluded)) do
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
        local root = treeRoot(owner)
        if root then pcall(replaceTexts, root, ctx.screenTexts(), "screen", panel and panel.rootId or retiredRoot) end
    end

    local function showDonorPanel(owner)
        local session = watch
        local ok, opened = pcall(showPanel, owner, session.recipient)
        if ok and opened then return true end
        log("menu: donor panel failed: " .. tostring(opened))
        ExecuteInGameThreadWithDelay(1, function()
            if watch ~= session then return end
            watch = nil
            retirePanel()
            local active = ctx.findScreen(session.address, session.name)
            if active then ctx.closeScreen(active) end
            ctx.windowFailed()
        end)
        return false
    end

    local function queueDonorPanel(session)
        if session.donorsPending or session.recipient == nil then return end
        session.donorsPending = true
        ExecuteInGameThreadWithDelay(1, function()
            if watch ~= session then return end
            local owner = ctx.findScreen(session.address, session.name)
            if owner then
                local ok, err = pcall(function()
                    if selectPassiveTab(owner, session) and showDonorPanel(owner) then
                        renameScreen(owner)
                    end
                end)
                if not ok then log("menu: donor update failed: " .. tostring(err)) end
            end
            session.donorsPending = false
        end)
    end

    local function onClickPalList(context, handleParam)
        if context == nil or (watch and watch.switchingTab) then return end
        local owner = context:get()
        if not isAttached(owner) then return end
        local okHandle, handle = pcall(function() return handleParam:get() end)
        if not okHandle or not valid(handle) then
            log("menu: clicked Pal unreadable")
            return
        end
        local recipient = ctx.palFromHandle(handle)
        if not recipient or not recipient.id then return end
        local session = watch
        session.recipient = recipient
        log("menu: recipient selected " .. ctx.label(recipient))
        if panel and panel.flow and panel.flow.recipient.id == recipient.id
            and valid(panel.root) and isShown(panel.root) then return end
        queueDonorPanel(session)
    end

    local function onChipListOpened(context)
        if context == nil or (watch and (watch.switchingTab or watch.donorsPending)) then return end
        local owner = context:get()
        if not isAttached(owner) then return end
        local recipientId = watch.recipient and watch.recipient.id
        if panel and panel.flow and panel.flow.step == "donor" and panel.flow.recipient.id == recipientId
            and valid(panel.root) and isShown(panel.root) then return end
        queueDonorPanel(watch)
    end

    local function ensureScreenHooks()
        if not clickHooked then
            local ok, result = pcall(RegisterHook, SURGERY_SCREEN .. ":On Click Pal List", function(context, handle)
                local ran, err = pcall(onClickPalList, context, handle)
                if not ran then log("menu: pal click error: " .. tostring(err)) end
            end)
            clickHooked = ok and result ~= nil
            if not clickHooked then log("menu: Pal selection hook unavailable: " .. tostring(result)) end
        end
        if not chipHooked then
            local ok, result = pcall(RegisterHook, SURGERY_SCREEN .. ":SetupPassiveChangeItem", function(context)
                local ran, err = pcall(onChipListOpened, context)
                if not ran then log("menu: chip list error: " .. tostring(err)) end
            end)
            chipHooked = ok and result ~= nil
            if not chipHooked then log("menu: donor list hook unavailable: " .. tostring(result)) end
        end
        if not genderHooked then
            local ok, result = pcall(RegisterHook, SURGERY_SCREEN .. ":SwitchGender", function(context)
                local ran, err = pcall(onGenderSwitched, context)
                if not ran then log("menu: gender tab redirect failed: " .. tostring(err)) end
            end)
            genderHooked = ok and result ~= nil
            if not genderHooked then log("menu: gender tab hook unavailable: " .. tostring(result)) end
        end
        return clickHooked and chipHooked
    end

    function M.useVanillaScreen()
        watch = nil
        retirePanel()
        local state = hiddenGender
        if not state then return end
        local function restore(attemptsLeft)
            if watch or hiddenGender ~= state then return end
            local owner = ctx.findScreen(state.address, state.name, true)
            if owner then
                local tab = property(owner, "WBP_Buildup_TabButton_Gender")
                if tab then pcall(function() tab:SetVisibility(state.visibility) end) end
                if retiredRoot then
                    local host, container = hostCanvas(owner)
                    if host then removeRetiredRoot(host, container) end
                end
                hiddenGender = nil
            elseif attemptsLeft > 0 then
                ExecuteInGameThreadWithDelay(150, function() restore(attemptsLeft - 1) end)
            end
        end
        ExecuteInGameThreadWithDelay(50, function() restore(3) end)
    end

    function M.isWatching()
        return watch ~= nil or hiddenGender ~= nil
    end

    function M.refreshSettings(speciesChanged)
        if not watch or not panel or not panel.flow or not panel.flow.recipient.id then return end
        local owner = ctx.findScreen(watch.address, watch.name)
        if not owner or not valid(panel.root) or not isShown(panel.root) then return end
        if speciesChanged then
            showDonorPanel(owner)
        elseif panel.flow.step == "confirm" then
            panel.flow.filled = nil
            panel.render()
        end
    end

    function M.attach(owner)
        if not ensureHooks() then return false end
        pcall(ctx.selectLanguage)
        if not property(owner, "Canvas_ItemList") then
            log("menu: the surgery screen has no Canvas_ItemList")
            return false
        end
        if not ensureScreenHooks() then return false end
        retirePanel()
        if retiredRoot then
            local host, container = hostCanvas(owner)
            if host then removeRetiredRoot(host, container) end
        end
        watch = { address = owner:GetAddress(), name = owner:GetFullName() }
        selectPassiveTab(owner, watch)
        renameScreen(owner)
        log("menu: attached to the surgery screen")
        return true
    end

    return M
end

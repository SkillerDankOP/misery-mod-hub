local MiseryUI = require("MiseryUI")
local Settings = require("settings")
local Loader = require("loader")
local Keys = require("keys")
local Logbook = require("logbook")
local T = require("lang").hub

local TAG = "[MiseryModHub] "
local function log(message) print(TAG .. message .. "\n") end

local MENU_BUTTON_CLICK = "/Game/SurvivalGameKitV2/Blueprints/Widgets/BP_MenuButton.BP_MenuButton_C:BndEvt__RootButton_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"
local VISIBLE, COLLAPSED, SELF_HIT_TEST_INVISIBLE = 0, 1, 4
local valid, try, nameOf = MiseryUI.valid, MiseryUI.try, MiseryUI.nameOf

local function address(object)
    return valid(object) and object:GetAddress() or nil
end

local function isInstance(object)
    if not valid(object) then return false end
    local name = try(function() return object:GetFullName() end) or ""
    return not name:find("Default__", 1, true)
end

local state = {
    menu = nil, button = nil, buttonAddress = nil, page = nil, rowsBox = nil, canvas = nil,
    open = false, rows = {}, rowButtons = {}, hidden = {}, hookRegistered = false, scanTick = 0, frame = 0, view = "mods",
}

local LOG_LINES = 120
local SEVERITY_COLORS = {
    error = { R = 0.86, G = 0.42, B = 0.36, A = 1 },
    warning = { R = 0.86, G = 0.72, B = 0.42, A = 1 },
    info = { R = 0.74, G = 0.73, B = 0.7, A = 1 },
}
local PROBLEM_COLOR = { R = 0.78, G = 0.55, B = 0.4, A = 1 }

local function displayValue(entry, value)
    if entry.type == "toggle" then return value and T("On") or T("Off") end
    if entry.type == "choice" then
        for _, choice in ipairs(entry.choices or {}) do
            if choice.value == value then return choice.label or tostring(value) end
        end
        return tostring(value)
    end
    if entry.type == "number" then
        if entry.display == "percent" then return string.format("%d%%", math.floor(value * 100 + 0.5)) end
        if (entry.step or 1) >= 1 then return string.format("%d", math.floor(value + 0.5)) end
        return string.format("%.2f", value)
    end
    return tostring(value)
end

local function stepValue(entry, value, direction)
    if entry.type == "toggle" then return not value end
    if entry.type == "choice" then
        local choices = entry.choices or {}
        local index = 1
        for position, choice in ipairs(choices) do if choice.value == value then index = position end end
        index = (index - 1 + direction) % #choices + 1
        return choices[index].value
    end
    if entry.type == "number" then
        local step = entry.step or 1
        local stepped = math.floor((value + direction * step) / step + 0.5) * step
        if entry.min then stepped = math.max(entry.min, stepped) end
        if entry.max then stepped = math.min(entry.max, stepped) end
        return stepped
    end
    return value
end

local CONFIRM_SECONDS = 3

local function confirmed(row, needed)
    if not needed then return true end
    if row.armedUntil and os.clock() <= row.armedUntil then
        row.armedUntil = nil
        return true
    end
    row.armedUntil = os.clock() + CONFIRM_SECONDS
    MiseryUI.setText(row.text, T("Click again"))
    return false
end

local function storeValue(mod, key, value)
    local all = Settings.readAll()
    all[mod] = all[mod] or {}
    all[mod][key] = value
    Settings.writeAll(all)
end

local function keybindPress(mod, entry)
    return function(row)
        MiseryUI.setText(row.text, T("Press a key"))
        Keys.capture(function(combo)
            if combo then
                row.value = combo
                storeValue(mod, entry.key, combo)
            end
            if valid(row.text) then MiseryUI.setText(row.text, Keys.display(row.value)) end
        end)
    end
end

local function settingAccessor(record, entry)
    local mod = record.id
    local accessor = {
        label = entry.label or entry.key,
        get = function()
            local all = Settings.readAll()
            return Settings.clamp(entry, all[mod] and all[mod][entry.key])
        end,
        set = function(value) storeValue(mod, entry.key, value) end,
        display = function(value) return displayValue(entry, value) end,
        step = function(value, direction) return stepValue(entry, value, direction) end,
    }
    if entry.restart then
        accessor.pending = function(value) return value ~= record.startup[entry.key] end
    end
    if entry.type == "keybind" then
        accessor.display = Keys.display
        accessor.press = keybindPress(mod, entry)
    elseif entry.type == "button" then
        accessor.display = function() return entry.text or T("Run") end
        accessor.press = function(row)
            if confirmed(row, entry.confirm) then
                MiseryUI.setText(row.text, accessor.display())
                Settings.press(record, entry.key)
            end
        end
    end
    return accessor
end

local function resetAccessor(record)
    return {
        label = T("Reset to defaults"),
        get = function() return nil end,
        display = function() return T("Reset") end,
        press = function(row)
            if confirmed(row, true) then
                Settings.reset(record.id)
                state.refill = true
            end
        end,
    }
end

local STATUS_TEXT = { loaded = "On", disabled = "Off", error = "Error", pending = "Missing", outdated = "Outdated", external = "Elsewhere" }
local DETAIL_LIMIT = 160

local function problemText(record)
    local text = tostring(record.problem or "")
    text = text:gsub("[%w:]?[^%s\"']*[\\/]([^\\/%s]+%.lua:%d+:)", "%1")
    if #text > DETAIL_LIMIT then text = text:sub(1, DETAIL_LIMIT - 3) .. "..." end
    if record.status == "error" then text = text .. "  " .. T("(details in the mod log)") end
    return text
end

local function showView(view)
    return function()
        state.view = view
        state.refill = true
    end
end

local function logAccessor()
    local label = T("Mod log")
    if Logbook.errors > 0 then label = label .. "  " .. T("(%d errors)", Logbook.errors) end
    return { label = label, get = function() return nil end, display = function() return T("Show") end, press = showView("log") }
end

local function buttonAccessor(label, text, press)
    return { label = label, get = function() return nil end, display = function() return text end, press = press }
end

local function modAccessor(record)
    local initial = record.enabled
    return {
        label = record.name,
        version = record.version,
        get = function() return Loader.isEnabled(record.id) end,
        set = function(value) Loader.setEnabled(record.id, value) end,
        display = function(value)
            if value ~= initial then return T("Restart") end
            if record.update then return T("Update") end
            return STATUS_TEXT[record.status] and T(STATUS_TEXT[record.status]) or record.status
        end,
        step = function(value) return not value end,
    }
end

local function videoTemplate()
    local video = try(function() return state.menu.BP_VideoSettings end)
    local root = valid(video) and MiseryUI.treeRoot(video)
    if not root then return nil end
    local selector = MiseryUI.find(root, "WindowModeSelector")
    local selectorBox = selector and try(function() return selector:GetParent() end)
    local rowBox = valid(selectorBox) and try(function() return selectorBox:GetParent() end)
    local row = valid(rowBox) and try(function() return rowBox:GetParent() end)
    local list = valid(row) and try(function() return row:GetParent() end)
    if not valid(row) or not valid(list) then return nil end
    local label = MiseryUI.children(rowBox)[1]
    local rowIndex = try(function() return list:GetChildIndex(row) end) or 0
    local spacer = try(function() return list:GetChildAt(rowIndex + 1) end)
    local selectorRoot = MiseryUI.treeRoot(selector)
    return {
        page = video, root = root, row = row, list = list, label = label,
        labelName = nameOf(label), listName = nameOf(list),
        selectorBox = selectorBox, selectorBoxName = nameOf(selectorBox),
        spacer = (MiseryUI.className(spacer) == "Spacer") and spacer or nil,
        title = MiseryUI.find(root, "Title_1"),
        back = selectorRoot and nameOf(MiseryUI.find(selectorRoot, "BackButton")) or "BackButton",
        next = selectorRoot and nameOf(MiseryUI.find(selectorRoot, "NextButton")) or "NextButton",
        value = selectorRoot and nameOf(MiseryUI.find(selectorRoot, "ScalerText")) or "ScalerText",
    }
end

local function menuButtonAnchor()
    local settings = try(function() return state.menu.BP_InGameSettingsMenu end)
    local anchor = valid(settings) and try(function() return settings.BP_MenuButton_Difficulty end)
    return valid(anchor) and anchor or nil
end

local function createMenuButton(anchor, label)
    local class = try(function() return anchor:GetClass() end)
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local controller = try(function() return state.menu:GetOwningPlayer() end)
    if not valid(class) or not valid(library) then return nil end
    local button = library:Create(state.menu, class, valid(controller) and controller or nil)
    if not valid(button) then return nil end
    pcall(function() button.ButtonText = FText(label) end)
    pcall(function() button.ButtonStyle = anchor.ButtonStyle end)
    pcall(function() button.TextFont = anchor.TextFont end)
    pcall(function() button.TextColor = anchor.TextColor end)
    pcall(function() button.NormalStyle = anchor.NormalStyle end)
    pcall(function() button.RootButton:SetStyle(anchor.RootButton.WidgetStyle) end)
    local text, source = try(function() return button.Text end), try(function() return anchor.Text end)
    if valid(text) and valid(source) then MiseryUI.copyStyle(text, source) end
    MiseryUI.setText(text, label)
    return button, text
end

local function addVersion(template, rowBox, selector, version)
    local text = MiseryUI.clone(template.label, state.menu)
    if not valid(text) then return end
    MiseryUI.setText(text, version)
    pcall(function() text:SetColorAndOpacity({ SpecifiedColor = { R = 1, G = 1, B = 1, A = 0.55 }, ColorUseRule = 0 }) end)
    rowBox:RemoveChild(selector)
    local slot = rowBox:AddChild(text)
    MiseryUI.copySlot(slot, template.label)
    pcall(function() slot:SetSize({ SizeRule = 0, Value = 1 }) end)
    pcall(function() slot:SetVerticalAlignment(2) end)
    local gap = template.spacer and (try(function() return template.spacer.Size.Y end) or 0) or 0
    local padding = try(function() return template.label.Slot.Padding end)
    pcall(function()
        slot:SetPadding({ Left = gap * 2, Top = padding and padding.Top or 0, Right = gap * 2, Bottom = padding and padding.Bottom or 0 })
    end)
    MiseryUI.copySlot(rowBox:AddChild(selector), template.selectorBox)
end

local function selectorWidth(template)
    if template.width == nil then
        template.width = false
        pcall(function() template.selectorBox:ForceLayoutPrepass() end)
        local size = try(function() return template.selectorBox:GetDesiredSize() end)
        if size and size.X and size.X > 0 then template.width = size.X end
    end
    return template.width
end

local function sized(widget, width)
    if not width then return widget end
    local box = MiseryUI.make(state.menu, "SizeBox")
    if not valid(box) then return widget end
    pcall(function() box:SetWidthOverride(width) end)
    local slot = box:AddChild(widget)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    return box
end

local function rowLabel(accessor, value)
    if accessor.pending and accessor.pending(value) then return accessor.label .. " (" .. T("restart") .. ")" end
    return accessor.label
end

local function addSettingRow(template, accessor)
    local wrap = { [template.labelName] = function(text) return MiseryUI.fitText(state.menu, text) end }
    local row, map = MiseryUI.clone(template.row, state.menu, { wrap = wrap })
    if not valid(row) then return end
    local value = accessor.get()
    MiseryUI.setText(map[template.labelName], rowLabel(accessor, value))
    MiseryUI.setText(map[template.value], accessor.display(value))
    MiseryUI.copySlot(state.rowsBox:AddChild(row), template.row)
    if template.spacer then
        local spacer = MiseryUI.clone(template.spacer, state.menu)
        MiseryUI.copySlot(state.rowsBox:AddChild(spacer), template.spacer)
    end
    local entry = {
        accessor = accessor, value = value, text = map[template.value], labelText = map[template.labelName],
        back = map[template.back], next = map[template.next], backDown = false, nextDown = false,
    }
    local selector = map[template.selectorBoxName]
    local rowBox = valid(selector) and try(function() return selector:GetParent() end)
    if valid(rowBox) and accessor.version then addVersion(template, rowBox, selector, accessor.version) end
    if valid(rowBox) and accessor.press then
        local anchor = menuButtonAnchor()
        local button, text = nil, nil
        if anchor then button, text = createMenuButton(anchor, accessor.display(value)) end
        if valid(button) then
            selector:SetVisibility(COLLAPSED)
            MiseryUI.copySlot(rowBox:AddChild(sized(button, selectorWidth(template))), template.selectorBox)
            entry.text, entry.back, entry.next, entry.button = text, nil, nil, button
            state.rowButtons[button:GetAddress()] = entry
        end
    end
    state.rows[#state.rows + 1] = entry
end

local function addHeaderRow(template, title)
    local header = MiseryUI.clone(template.label, state.menu)
    if not valid(header) then return end
    MiseryUI.setText(header, title)
    pcall(function() header:SetColorAndOpacity({ SpecifiedColor = { R = 0.92, G = 0.9, B = 0.82, A = 1 }, ColorUseRule = 0 }) end)
    local slot = state.rowsBox:AddChild(header)
    MiseryUI.copySlot(slot, template.label)
    local rowPadding = try(function() return template.label.Slot.Padding end)
    local top = template.spacer and (try(function() return template.spacer.Size.Y end) or 0) or 0
    pcall(function() slot:SetPadding({ Left = rowPadding and rowPadding.Left or 0, Top = top * 2, Right = 0, Bottom = top }) end)
end

local function listWidth(template)
    if template.listWidth == nil then
        template.listWidth = false
        pcall(function() template.list:ForceLayoutPrepass() end)
        local size = try(function() return template.list:GetDesiredSize() end)
        if size and size.X and size.X > 0 then template.listWidth = size.X end
    end
    return template.listWidth
end

local function smallLine(template, text, color)
    local line = MiseryUI.clone(template.label, state.menu)
    if not valid(line) then return nil end
    MiseryUI.setText(line, text)
    pcall(function()
        local font = line.Font
        font.Size = math.max(8, math.floor(font.Size * 0.8 + 0.5))
        line:SetFont(font)
    end)
    pcall(function() line:SetColorAndOpacity({ SpecifiedColor = color or PROBLEM_COLOR, ColorUseRule = 0 }) end)
    return line
end

local function textWidth(line)
    pcall(function() line:ForceLayoutPrepass() end)
    local size = try(function() return line:GetDesiredSize() end)
    return size and size.X or 0
end

local function splitText(text, limit)
    local lines, current = {}, ""
    for word in text:gmatch("%S+") do
        while utf8.len(word) and utf8.len(word) > limit do
            local cut = utf8.offset(word, limit + 1)
            if current ~= "" then lines[#lines + 1] = current; current = "" end
            lines[#lines + 1] = word:sub(1, cut - 1)
            word = word:sub(cut)
        end
        local joined = current == "" and word or (current .. " " .. word)
        if (utf8.len(joined) or #joined) > limit and current ~= "" then
            lines[#lines + 1] = current
            current = word
        else
            current = joined
        end
    end
    if current ~= "" then lines[#lines + 1] = current end
    return lines
end

local function addDetailRow(template, text, color, indent, gapScale)
    local rowPadding = try(function() return template.label.Slot.Padding end)
    local gap = template.spacer and (try(function() return template.spacer.Size.Y end) or 0) or 0
    local left = (rowPadding and rowPadding.Left or 0) * (indent or 2)
    local function place(line, last)
        local slot = state.rowsBox:AddChild(line)
        MiseryUI.copySlot(slot, template.label)
        local bottom = last and gap * (gapScale or 1) or 0
        pcall(function() slot:SetPadding({ Left = left, Top = 0, Right = left, Bottom = bottom }) end)
        return slot
    end
    local first = smallLine(template, text, color)
    if not first then return end
    local firstSlot = place(first, true)
    local room = (listWidth(template) or 0) - left * 2
    local measured = textWidth(first)
    if room <= 0 or measured <= room then return end
    local length = utf8.len(text) or #text
    local pieces = splitText(text, math.max(8, math.floor(length * room / measured)))
    MiseryUI.setText(first, pieces[1])
    if #pieces > 1 then pcall(function() firstSlot:SetPadding({ Left = left, Top = 0, Right = left, Bottom = 0 }) end) end
    for index = 2, #pieces do
        local line = smallLine(template, pieces[index], color)
        if valid(line) then place(line, index == #pieces) end
    end
end

local function fillLog(template)
    MiseryUI.clear(state.rowsBox)
    state.rows, state.rowButtons = {}, {}
    addHeaderRow(template, T("Mod log"))
    pcall(addSettingRow, template, buttonAccessor(T("Installed mods"), T("Back"), showView("mods")))
    pcall(addSettingRow, template, buttonAccessor(T("Newest first, last %d lines", LOG_LINES), T("Refresh"), showView("log")))
    local entries = Logbook.recent(LOG_LINES)
    if #entries == 0 then addHeaderRow(template, T("None found")) end
    for _, entry in ipairs(entries) do
        local text = entry.text:gsub("%a:[\\/][^%s\"']*[\\/]", "...\\")
        local line = entry.time .. "  " .. entry.source .. ":  " .. text
        pcall(addDetailRow, template, line, SEVERITY_COLORS[entry.severity], 1, 0.4)
    end
end

local function fillRows(template)
    MiseryUI.clear(state.rowsBox)
    state.rows, state.rowButtons = {}, {}
    addHeaderRow(template, T("Installed mods"))
    for _, update in ipairs(Loader.updates) do
        if update.id == Loader.hubId then pcall(addDetailRow, template, T("MISERY Mod Hub %s downloaded; restart the game to use it", update.version)) end
    end
    local mods = Loader.list()
    if #mods == 0 then addHeaderRow(template, T("None found")) end
    for _, record in ipairs(mods) do
        local ok, problem = pcall(addSettingRow, template, modAccessor(record))
        if not ok then log("row " .. record.id .. " failed: " .. tostring(problem)) end
        if record.update then
            pcall(addDetailRow, template, T("%s downloaded; restart the game to use it", record.update))
        elseif record.problem and record.status ~= "loaded" then
            pcall(addDetailRow, template, problemText(record))
        elseif record.overlap then
            pcall(addDetailRow, template, record.overlap, SEVERITY_COLORS.warning)
        end
    end
    pcall(addSettingRow, template, logAccessor())
    for _, record in ipairs(Settings.registered()) do
        addHeaderRow(template, record.title or record.id)
        for _, entry in ipairs(record.schema) do
            local ok, problem = pcall(addSettingRow, template, settingAccessor(record, entry))
            if not ok then log("row " .. record.id .. "." .. tostring(entry.key) .. " failed: " .. tostring(problem)) end
        end
        local hasValues = false
        for _, entry in ipairs(record.schema) do hasValues = hasValues or entry.type ~= "button" end
        if hasValues then pcall(addSettingRow, template, resetAccessor(record)) end
    end
end

local function buildPage()
    local template = videoTemplate()
    if not template then return false end
    local canvas = try(function() return template.page:GetParent() end)
    if not valid(canvas) then return false end
    local root, map = MiseryUI.clone(template.root, state.menu, {
        leaf = { [template.listName] = true },
        hide = function(_, _, kind) return kind == "Button" end,
    })
    if not valid(root) or not valid(map[template.listName]) then return false end
    if template.title then MiseryUI.setText(map[nameOf(template.title)], T("MODS")) end
    local slot = canvas:AddChildToCanvas(root)
    MiseryUI.copySlot(slot, template.page)
    root:SetVisibility(COLLAPSED)
    state.page, state.rowsBox, state.canvas, state.template = root, map[template.listName], canvas, template
    return true
end

local function settingsMenu()
    local settings = try(function() return state.menu.BP_InGameSettingsMenu end)
    if valid(settings) then return settings end
end

local function buildButton()
    local anchor = menuButtonAnchor()
    local list = anchor and try(function() return anchor:GetParent() end)
    if not valid(list) then return false end
    local button = createMenuButton(anchor, T("Mods"))
    if not valid(button) then return false end
    MiseryUI.copySlot(list:AddChildToVerticalBox(button), anchor)
    state.button, state.buttonAddress, state.buttonLabel = button, button:GetAddress(), T("Mods")
    return true
end

local function centerPages()
    local pages = {}
    if not valid(state.canvas) then return pages end
    for _, child in ipairs(MiseryUI.children(state.canvas)) do
        if address(child) ~= address(state.page) then
            local anchors = try(function() return child.Slot:GetAnchors() end)
            local minimum = anchors and anchors.Minimum.X
            local maximum = anchors and anchors.Maximum.X
            local centered = minimum and minimum > 0.2 and minimum < 0.4 and maximum > 0.6
            local playersList = MiseryUI.className(child) == "SizeBox" and minimum == 0.5 and maximum == 0.5
            if centered or playersList then pages[#pages + 1] = child end
        end
    end
    return pages
end

local function isShown(widget)
    local visibility = try(function() return widget:GetVisibility() end)
    return visibility == VISIBLE or visibility == SELF_HIT_TEST_INVISIBLE or visibility == 3
end

local function restoreHidden(entries)
    for _, entry in ipairs(entries) do
        if valid(entry.widget) then pcall(function() entry.widget:SetVisibility(entry.visibility) end) end
    end
end

local function closePage(restoreNow)
    if not state.open then return end
    state.open = false
    Keys.cancelCapture()
    if valid(state.page) then state.page:SetVisibility(COLLAPSED) end
    if restoreNow then
        restoreHidden(state.hidden)
    else
        state.pendingRestore, state.restoreFrames = state.hidden, 5
    end
    state.hidden = {}
end

local function settlePendingRestore()
    if not state.pendingRestore then return end
    state.restoreFrames = state.restoreFrames - 1
    if state.restoreFrames > 0 then return end
    for _, page in ipairs(centerPages()) do
        if isShown(page) then state.pendingRestore = nil; return end
    end
    restoreHidden(state.pendingRestore)
    state.pendingRestore = nil
end

local function openPage()
    if not valid(state.page) and not buildPage() then log("page build failed"); return end
    state.hidden = {}
    for _, page in ipairs(centerPages()) do
        if isShown(page) then
            state.hidden[#state.hidden + 1] = { widget = page, visibility = page:GetVisibility() }
            page:SetVisibility(COLLAPSED)
        end
    end
    state.view = "mods"
    fillRows(state.template)
    state.page:SetVisibility(SELF_HIT_TEST_INVISIBLE)
    state.open = true
end

local function registerHook()
    if state.hookRegistered then return end
    local ok, problem = pcall(function()
        RegisterHook(MENU_BUTTON_CLICK, function(context)
            local clicked = context:get()
            local entry = valid(clicked) and state.rowButtons[clicked:GetAddress()]
            if entry then
                local ok, problem = pcall(entry.accessor.press, entry, 1)
                if not ok then log("button failed: " .. tostring(problem)) end
                return
            end
            if valid(clicked) and clicked:GetAddress() == state.buttonAddress then
                if state.open then closePage(true) else openPage() end
            elseif state.open then
                closePage(false)
            end
        end)
    end)
    state.hookRegistered = ok
    if not ok then log("hook failed: " .. tostring(problem)) end
end

local function findMenu()
    for _, menu in ipairs(FindAllOf("BP_InGameMenu_C") or {}) do
        if isInstance(menu) and try(function() return menu:IsInViewport() end) == true then return menu end
    end
end

local function pollRows()
    if state.refill then
        state.refill = false
        if state.view == "log" then fillLog(state.template) else fillRows(state.template) end
        local scroll = try(function() return state.rowsBox:GetParent() end)
        if valid(scroll) and MiseryUI.className(scroll) == "ScrollBox" then pcall(function() scroll:ScrollToStart() end) end
        return
    end
    for _, row in ipairs(state.rows) do
        if row.armedUntil and os.clock() > row.armedUntil then
            row.armedUntil = nil
            MiseryUI.setText(row.text, row.accessor.display(row.value))
        end
        for _, side in ipairs({ { button = row.back, flag = "backDown", direction = -1 }, { button = row.next, flag = "nextDown", direction = 1 } }) do
            local down = valid(side.button) and try(function() return side.button:IsPressed() end) == true
            if down and not row[side.flag] then
                if row.accessor.press then
                    row.accessor.press(row, side.direction)
                else
                    row.value = row.accessor.step(row.value, side.direction)
                    row.accessor.set(row.value)
                    MiseryUI.setText(row.text, row.accessor.display(row.value))
                    if row.accessor.pending then MiseryUI.setText(row.labelText, rowLabel(row.accessor, row.value)) end
                end
            end
            row[side.flag] = down
        end
    end
end

local function tick()
    state.frame = state.frame + 1
    if valid(state.menu) and not state.open and state.frame % 30 == 0 and try(function() return state.menu:IsInViewport() end) ~= true then
        state.menu = nil
    end
    if not valid(state.menu) then
        state.scanTick = state.scanTick + 1
        if state.scanTick % 30 ~= 0 then return end
        local menu = findMenu()
        if not menu then return end
        state.menu = menu
        if address(menu) ~= state.menuAddress then
            state.menuAddress = address(menu)
            state.button, state.buttonAddress, state.page, state.rowsBox, state.open, state.rows = nil, nil, nil, nil, false, {}
        end
    end
    settlePendingRestore()
    if valid(state.button) then
        local label = #Loader.updates > 0 and T("Mods (update)") or T("Mods")
        if state.buttonLabel ~= label then
            state.buttonLabel = label
            MiseryUI.setText(try(function() return state.button.Text end), label)
        end
    end
    if not state.open and valid(state.button) then return end
    local settings = settingsMenu()
    if not valid(state.button) and settings and isShown(settings) then
        registerHook()
        if buildButton() then log("Mods button added") end
    end
    if not state.open then return end
    if not settings or not isShown(settings) or try(function() return state.menu:IsInViewport() end) ~= true then
        closePage(false)
        return
    end
    if state.frame % 5 == 0 then
        for _, page in ipairs(centerPages()) do
            if isShown(page) then closePage(false); return end
        end
    end
    pollRows()
end

LoopInGameThreadAfterFrames(1, function()
    local ok, problem = pcall(tick)
    if not ok and not state.reported then
        state.reported = true
        log("tick failed: " .. tostring(problem))
    end
end)

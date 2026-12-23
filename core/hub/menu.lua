local MiseryUI = require("MiseryUI")
local Settings = require("settings")
local Loader = require("loader")
local Keys = require("keys")
local Logbook = require("logbook")
local World = require("world")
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
    open = false, rows = {}, rowButtons = {}, retired = {}, hidden = {}, hookRegistered = false, scanTick = 0, frame = 0,
    view = "list", filter = "all", scrolls = {}, folds = {}, tail = nil, footer = nil, footerText = nil, searchPlate = nil,
    search = nil, searchPinned = false, queryText = "", queryKey = "", typing = false, build = nil, shownView = nil,
}

local Layout, Modal, Changelog = require("layout"), require("MiseryModal"), require("changelog")
local CrashFind = require("crashfind")
local HUB_FOLDER = (debug.getinfo(1, "S").source or ""):match("^@(.+)\\hub\\[^\\]+$")
local WHATS_NEW_VERSIONS, FRESH_SECONDS, NOTE_GAP = 3, 2, 0.6
Keys.setBypass(function()
    if state.open or Modal.isOpen() then return true end
    local screen = Layout.screen()
    return not screen.ready or screen.inventory or screen.paused or screen.fullscreen
end)

local SEVERITY_COLORS = {
    error = { R = 0.86, G = 0.42, B = 0.36, A = 1 },
    warning = { R = 0.86, G = 0.72, B = 0.42, A = 1 },
    info = { R = 0.74, G = 0.73, B = 0.7, A = 1 },
}
local PROBLEM_COLOR = { R = 0.78, G = 0.55, B = 0.4, A = 1 }
local HEADER_COLOR = { R = 0.92, G = 0.9, B = 0.82, A = 1 }
local GROUP_COLOR = { R = 0.8, G = 0.76, B = 0.64, A = 1 }

local function fold(text)
    return (tostring(text or ""):lower():gsub("\208([\129\144-\175])", function(byte)
        local code = byte:byte()
        if code == 129 then return "\209\145" end
        if code < 160 then return "\208" .. string.char(code + 32) end
        return "\209" .. string.char(code - 32)
    end))
end

local function trim(text)
    return (tostring(text or ""):match("^%s*(.-)%s*$"))
end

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
            if valid(row.text) then row.show(row) end
        end)
    end
end

local function settingAccessor(record, entry)
    local mod = record.id
    local accessor = {
        label = entry.label or entry.key,
        description = type(entry.description) == "string" and entry.description ~= "" and entry.description or nil,
        get = function()
            local all = Settings.readAll()
            return Settings.clamp(entry, all[mod] and all[mod][entry.key])
        end,
        set = function(value) storeValue(mod, entry.key, value) end,
        display = function(value) return displayValue(entry, value) end,
        step = function(value, direction) return stepValue(entry, value, direction) end,
        default = entry.default, lever = entry.type == "toggle", repeats = entry.type == "number",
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
                state.scroll, state.refill = "keep", true
            end
        end,
    }
end

local DETAIL_LIMIT = 160
local HUB_NAME = "MISERY Mod Hub"
local LOG_PAGE, PREVIEW_LINES, SCROLL_FRAMES = 40, 3, 2
local BUILD_SECONDS = 0.03
local CHANGED_COLOR, FAINT_COLOR = { R = 0.95, G = 0.8, B = 0.45, A = 1 }, { R = 1, G = 1, B = 1, A = 0.55 }
local LEVER_SCALE, LEVER_HEIGHT, LEVER_DROP, STRETCH_USER, OPEN_WIDTH, LEVER_ROOM = 0.75, 50, 41, 7, 170, 190
local TITLE_PADDING = { Left = 35, Top = 25, Right = 35, Bottom = 30 }
local LEVER_WIDTH, RESET_WIDTH, SCROLLBAR_WIDTH, FOLD_SETTINGS, HOLD_SECONDS, REPEAT_SECONDS = 100, 92, 24, 10, 0.4, 0.07
local LIST_FILTERS = { "all", "problems", "updates", "off" }
local LOG_FILTERS = { "all", "errors" }
local LOG_FILTERS_MOD = { "all", "errors", "mod" }
local FILTER_TEXT = { all = "All", problems = "Problems", updates = "Updates", off = "Off", errors = "Errors", mod = "This mod" }
local SOURCE_TEXT = { workshop = "Workshop", ["local"] = "Local" }

local function problemText(record)
    local text = tostring(record.problem or "")
    text = text:gsub("[%w:]?[^%s\"']*[\\/]([^\\/%s]+%.lua:%d+:)", "%1")
    if #text > DETAIL_LIMIT then text = text:sub(1, DETAIL_LIMIT - 3) .. "..." end
    if record.status == "error" then text = text .. "  " .. T("(details in the mod log)") end
    return text
end

local function scrollBox()
    if not valid(state.rowsBox) then return nil end
    if MiseryUI.className(state.rowsBox) == "ScrollBox" then return state.rowsBox end
    local parent = try(function() return state.rowsBox:GetParent() end)
    if valid(parent) and MiseryUI.className(parent) == "ScrollBox" then return parent end
end

local function scrollOffset()
    local scroll = scrollBox()
    local offset = scroll and try(function() return scroll:GetScrollOffset() end)
    return type(offset) == "number" and offset or nil
end

local function scrollTo(offset)
    local scroll = scrollBox()
    if not scroll then return end
    if offset and pcall(function() scroll:SetScrollOffset(offset) end) then return end
    pcall(function() scroll:ScrollToStart() end)
end

local function navigate(view, scroll)
    state.scrolls[state.view] = scrollOffset()
    state.view, state.scroll, state.refill = view, scroll, true
end

local function openMod(id)
    state.modId = id
    navigate("mod", "start")
end

local function backToList()
    navigate("list", state.scrolls.list or "start")
end

local function openLog(id)
    state.logMod, state.logFilter, state.logPage, state.logReturn = id, id and "mod" or "all", 0, state.view
    navigate("log", "start")
end

local function backFromLog()
    if state.logReturn == "mod" then
        navigate("mod", state.scrolls.mod or "start")
    else
        backToList()
    end
end

local function hubEntry()
    return { id = Loader.hubId, name = HUB_NAME, version = Loader.hubVersion or "", status = "loaded", update = Loader.hubUpdate, hub = true, folder = HUB_FOLDER }
end

local HEAVY_RATE, HEAVY_LONGEST, OWNERS_SECONDS = 50, 100, 2
local STATUS_TONES = {
    New = { R = 0.92, G = 0.78, B = 0.45, A = 1 }, Check = { R = 0.92, G = 0.65, B = 0.35, A = 1 },
    Update = { R = 0.92, G = 0.78, B = 0.45, A = 1 }, ["Restart pending"] = { R = 0.92, G = 0.78, B = 0.45, A = 1 },
    Error = { R = 0.9, G = 0.42, B = 0.36, A = 1 }, Off = { R = 0.6, G = 0.58, B = 0.55, A = 1 },
    Elsewhere = { R = 0.6, G = 0.58, B = 0.55, A = 1 },
}

local function gameBindings()
    if state.gameBindings then return state.gameBindings end
    local list = {}
    pcall(function()
        StaticFindObject("/Script/Engine.Default__InputSettings").ActionMappings:ForEach(function(_, element)
            local mapping = element:get()
            local name = Keys.fromEngine(mapping.Key.KeyName:ToString())
            if name then
                local prefix = (mapping.bCtrl and "Ctrl+") or (mapping.bShift and "Shift+") or (mapping.bAlt and "Alt+") or ""
                list[#list + 1] = { combo = prefix .. name, text = T("Game: %s", mapping.ActionName:ToString()) }
            end
        end)
    end)
    state.gameBindings = list
    return list
end

local function keyOwners()
    if state.keyOwners and os.clock() - state.keyOwnersAt < OWNERS_SECONDS then return state.keyOwners end
    local owners, all = {}, Settings.readAll()
    local function add(combo, owner)
        if not combo or combo == "" then return end
        owners[combo] = owners[combo] or {}
        table.insert(owners[combo], owner)
    end
    for _, record in ipairs(Settings.registered()) do
        local name = record.title or record.id
        for _, entry in ipairs(record.schema) do
            if entry.type == "keybind" then
                add(Settings.clamp(entry, all[record.id] and all[record.id][entry.key]), { id = record.id, key = entry.key, text = name .. ": " .. (entry.label or entry.key) })
            end
        end
    end
    for _, binding in ipairs(gameBindings()) do add(binding.combo, binding) end
    state.keyOwners, state.keyOwnersAt = owners, os.clock()
    return owners
end

local function keyConflicts(id, key)
    local found = {}
    for _, owners in pairs(keyOwners()) do
        local mine = false
        for _, owner in ipairs(owners) do
            if owner.id == id and (key == nil or owner.key == key) then mine = true end
        end
        if mine then
            for _, owner in ipairs(owners) do
                if not (owner.id == id and (key == nil or owner.key == key)) then found[#found + 1] = owner.text end
            end
        end
    end
    return found
end

local function heavy(id)
    local rate, longest = Logbook.cost(id)
    return rate and (rate >= HEAVY_RATE or longest >= HEAVY_LONGEST), rate, longest
end

local function needsLook(record)
    if record.hub or record.status ~= "loaded" then return false end
    return heavy(record.id) or #keyConflicts(record.id) > 0
end

local function unseen(record)
    if not record.id or not record.version or record.version == "" or record.status == "external" then return {} end
    return Changelog.unseen(record.id, record.version, record.folder)
end

local function entries()
    local list = { hubEntry() }
    for _, record in ipairs(Loader.list()) do list[#list + 1] = record end
    return list
end

local function findEntry(id)
    for _, record in ipairs(entries()) do
        if record.id == id then return record end
    end
end

local function restartPending(record, enabled)
    return not record.hub and record.status ~= "external" and enabled ~= (record.status ~= "disabled")
end

local function statusKey(record)
    if record.status == "external" then return "Elsewhere" end
    if restartPending(record, Loader.isEnabled(record.id)) then return "Restart pending" end
    if record.update then return "Update" end
    if record.status == "loaded" then return "On" end
    if record.status == "disabled" then return "Off" end
    return "Error"
end

local LIST_MATCH = {
    all = function() return true end,
    problems = function(record) return record.problem ~= nil or record.overlap ~= nil or statusKey(record) == "Error" or needsLook(record) end,
    updates = function(record) return record.update ~= nil end,
    off = function(record) return not record.hub and not Loader.isEnabled(record.id) end,
}

local function isError(entry) return entry.severity == "error" end

local function modMatch(id)
    local mention = "%f[%w_]" .. id .. "%f[^%w_]"
    return function(entry)
        if entry.source == id then return true end
        return id ~= Loader.hubId and entry.source == Loader.hubId and entry.text:find(mention) ~= nil
    end
end

local function errorCount(match)
    local _, count = Logbook.select(function(entry) return isError(entry) and (not match or match(entry)) end, 0, 0)
    return count
end

local function logMatch()
    if state.logFilter == "errors" then return isError end
    if state.logFilter == "mod" and state.logMod then return modMatch(state.logMod) end
    return nil
end

local function logLine(entry)
    local text = entry.text:gsub("%a:[\\/][^%s\"']*[\\/]", "...\\")
    return entry.time .. "  " .. entry.source .. ":  " .. text
end

local function buttonAccessor(label, text, press)
    return { label = label, get = function() return nil end, display = function() return text end, press = press }
end

local function choiceAccessor(label, values, current, apply)
    return {
        label = label,
        get = current,
        set = apply,
        display = function(value) return T(FILTER_TEXT[value] or tostring(value)) end,
        step = function(value, direction)
            local index = 1
            for position, item in ipairs(values) do if item == value then index = position end end
            return values[(index - 1 + direction) % #values + 1]
        end,
    }
end

local function entryAccessor(record)
    local fresh = (state.whatsNew and state.whatsNew[record.id]) == nil and #unseen(record) > 0
    local key = statusKey(record)
    if key == "On" and needsLook(record) then key = "Check" elseif key == "On" and fresh then key = "New" end
    return {
        label = record.name,
        version = record.version or "",
        status = T(key),
        tone = STATUS_TONES[key],
        get = function() return nil end,
        display = function() return T("Open") end,
        press = function() openMod(record.id) end,
    }
end

local function enabledAccessor(record)
    return {
        label = T("Enabled"),
        lever = true,
        get = function() return Loader.isEnabled(record.id) end,
        set = function(value) Loader.setEnabled(record.id, value) end,
        display = function(value) return value and T("On") or T("Off") end,
        step = function(value) return not value end,
        pending = function(value) return restartPending(record, value) end,
    }
end

local function logAccessor(id)
    local label = T("Mod log")
    local errors = errorCount(id and modMatch(id))
    if errors > 0 then label = label .. "  " .. T("(%d errors)", errors) end
    return buttonAccessor(label, T("Show"), function() openLog(id) end)
end

local function sourceText(record)
    local full = not record.hub and Loader.get(record.id)
    local legacy = full and full.manifest and full.manifest.legacy
    if legacy then return T(legacy) end
    local source = SOURCE_TEXT[record.source]
    if record.source == "local" and not Loader.devCopy then source = "Manual install" end
    return source and T(source)
end

local function settingsRecord(id)
    for _, record in ipairs(Settings.registered()) do
        if record.id == id then return record end
    end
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
    local scroll = list
    if MiseryUI.className(list) ~= "ScrollBox" then
        local parent = try(function() return list:GetParent() end)
        scroll = valid(parent) and MiseryUI.className(parent) == "ScrollBox" and parent or nil
    end
    local color = MiseryUI.structValue(label, "ColorAndOpacity", "slateColor")
    local tint = color and color.SpecifiedColor
    local footer = try(function() return video.RefreshButton end)
    local footerText = valid(footer) and MiseryUI.children(footer)[1]
    local value = selectorRoot and MiseryUI.find(selectorRoot, "ScalerText")
    local inset = value
    while valid(inset) and MiseryUI.className(inset) ~= "Border" do
        local child = inset
        inset = try(function() return child:GetParent() end)
    end
    return {
        labelColor = tint and { R = tint.R, G = tint.G, B = tint.B, A = tint.A } or { R = 1, G = 1, B = 1, A = 1 },
        footer = valid(footerText) and nameOf(footer) or nil, footerText = valid(footerText) and nameOf(footerText) or nil,
        inset = valid(inset) and inset or nil,
        page = video, root = root, row = row, list = list, label = label,
        labelName = nameOf(label), listName = nameOf(list), scrollName = scroll and nameOf(scroll) or nil,
        selectorBox = selectorBox, selectorBoxName = nameOf(selectorBox),
        spacer = (MiseryUI.className(spacer) == "Spacer") and spacer or nil,
        title = MiseryUI.find(root, "Title_1"),
        back = selectorRoot and nameOf(MiseryUI.find(selectorRoot, "BackButton")) or "BackButton",
        next = selectorRoot and nameOf(MiseryUI.find(selectorRoot, "NextButton")) or "NextButton",
        value = value and nameOf(value) or "ScalerText",
    }
end

local function spacerGap(template)
    local height = template.spacer and try(function() return template.spacer.Size.Y end)
    return type(height) == "number" and height or 0
end

local function labelInset(template)
    local slot = try(function() return template.label.Slot end)
    local padding = valid(slot) and MiseryUI.structValue(slot, "Padding", "margin")
    return padding and padding.Left or 0
end

local HOSTS = {
    { class = "BP_InGameMenu_C", settings = "BP_InGameSettingsMenu", anchor = "BP_MenuButton_Difficulty" },
    { class = "BP_MainMenu_C", settings = "BP_SettingsMenu", anchor = "BP_WidgetToggleButton_3" },
}

local function hostSettings()
    local host = state.host
    local settings = host and try(function() return state.menu[host.settings] end)
    if valid(settings) then return settings end
end

local function menuButtonAnchor()
    local settings = hostSettings()
    local anchor = settings and try(function() return settings[state.host.anchor] end)
    return valid(anchor) and anchor or nil
end

local function createMenuButton(anchor, label, beside)
    local class = try(function() return anchor:GetClass() end)
    local library = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local controller = try(function() return state.menu:GetOwningPlayer() end)
    if not valid(class) or not valid(library) then return nil end
    local button = library:Create(state.menu, class, valid(controller) and controller or nil)
    if not valid(button) then return nil end
    if beside then MiseryUI.copyStyle(button, anchor) end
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

local function playerHud()
    local inventory = World.player()
    local hud = inventory and try(function() return inventory.PlayerHUD end)
    return valid(hud) and hud or nil
end

local function makeSearchBox(template)
    local box = MiseryUI.make(state.menu, "EditableTextBox")
    if not valid(box) then return nil end
    local hud = playerHud()
    local lock = hud and try(function() return hud.BP_CodeLockPanel end)
    local source = valid(lock) and try(function() return lock.TextBox end)
    if not valid(source) then
        local naming = try(function() return state.menu.BP_SingleplayerNewGameMenu end)
        source = valid(naming) and try(function() return naming.EditableTextBox_SaveName end)
    end
    if valid(source) then MiseryUI.copyStyle(box, source) end
    local font = MiseryUI.structValue(template.label, "Font", "font")
    pcall(function()
        local style = box.WidgetStyle
        if template.inset then
            for _, key in ipairs({ "BackgroundImageNormal", "BackgroundImageHovered", "BackgroundImageFocused", "BackgroundImageReadOnly" }) do style[key].DrawAs = 0 end
            style.Padding = { Left = 0, Top = 0, Right = 0, Bottom = 0 }
        end
        if font then
            pcall(function() style.TextStyle.Font = font end)
            pcall(function() style.Font = font end)
        end
        box.WidgetStyle = style
    end)
    local color = MiseryUI.structValue(template.label, "ColorAndOpacity", "slateColor")
    if color then pcall(function() box:SetForegroundColor(color.SpecifiedColor) end) end
    pcall(function() box:SetHintText(FText(T("Search mods and settings"))) end)
    pcall(function() box:SetJustification(0) end)
    pcall(function() box:SetText(FText(state.queryText or "")) end)
    pcall(function() box:SetVisibility(VISIBLE) end)
    return box
end

local function searchPadding(template, scrollbar)
    return { Left = 0, Top = 0, Right = scrollbar, Bottom = spacerGap(template) }
end

local function searchPlate(template, box)
    local plate = template.inset and MiseryUI.make(state.menu, "Border")
    if not valid(plate) then return box end
    MiseryUI.copyStyle(plate, template.inset)
    pcall(function() plate:SetVisibility(VISIBLE) end)
    local slot = plate:AddChild(box)
    local gap = spacerGap(template)
    pcall(function()
        slot:SetHorizontalAlignment(0)
        slot:SetVerticalAlignment(2)
        slot:SetPadding({ Left = labelInset(template), Top = gap, Right = labelInset(template), Bottom = gap })
    end)
    return plate
end

local function pinSearch(template, scroll)
    if state.searchPinned then return nil end
    local column = MiseryUI.make(state.menu, "VerticalBox")
    if not valid(column) then return nil end
    local box = makeSearchBox(template)
    if not valid(box) then return nil end
    local plate = searchPlate(template, box)
    local top = column:AddChildToVerticalBox(plate)
    if valid(top) then pcall(function() top:SetPadding(searchPadding(template, SCROLLBAR_WIDTH)) end) end
    local fill = column:AddChildToVerticalBox(scroll)
    if valid(fill) then pcall(function() fill:SetSize({ SizeRule = 1, Value = 1 }) end) end
    pcall(function() column:SetVisibility(SELF_HIT_TEST_INVISIBLE) end)
    state.search, state.searchPlate, state.searchPinned = box, plate, true
    return column
end

local function searchFocused()
    local box = state.search
    if not state.open or state.view ~= "list" or not valid(box) then return false end
    return try(function() return box:HasKeyboardFocus() end) == true
        or try(function() return box:HasFocusedDescendants() end) == true
end

local function addSearchRow(template)
    if not valid(state.search) then state.search = makeSearchBox(template) end
    local box = state.search
    if not valid(box) or not valid(state.rowsBox) then return end
    local slot = state.rowsBox:AddChild(box)
    if valid(slot) then pcall(function() slot:SetPadding(searchPadding(template, 0)) end) end
    if state.typing then pcall(function() box:SetKeyboardFocus() end) end
end

local function addVersion(template, rowBox, selector, accessor)
    local gap = spacerGap(template)
    rowBox:RemoveChild(selector)
    for _, part in ipairs({ { accessor.version, FAINT_COLOR, gap }, { accessor.status, accessor.tone or FAINT_COLOR, gap * 2 } }) do
        local text = part[1] and part[1] ~= "" and MiseryUI.clone(template.label, state.menu)
        if valid(text) then
            MiseryUI.setText(text, part[1])
            pcall(function() text:SetColorAndOpacity({ SpecifiedColor = part[2], ColorUseRule = 0 }) end)
            local slot = rowBox:AddChild(text)
            pcall(function()
                slot:SetSize({ SizeRule = 0, Value = 1 })
                slot:SetVerticalAlignment(2)
                slot:SetPadding({ Left = gap, Top = 0, Right = part[3], Bottom = 0 })
            end)
        end
    end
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

local function paint(block, color)
    if valid(block) and color then pcall(function() block:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 }) end) end
end

local function pressedNow(button)
    return valid(button) and try(function() return button:IsPressed() end) == true
end

local function tailGap(gap)
    if (state.tail or gap) >= gap then return end
    local spacer = MiseryUI.make(state.menu, "Spacer")
    if not valid(spacer) then return end
    pcall(function() spacer:SetSize({ X = 1, Y = gap - state.tail }) end)
    state.rowsBox:AddChild(spacer)
    state.tail = gap
end

local function differs(accessor, value)
    local default = accessor.default
    if default == nil then return false end
    if type(default) == "number" and type(value) == "number" then return math.abs(default - value) > 1e-6 end
    return default ~= value
end

local function showValue(row)
    MiseryUI.setText(row.text, row.accessor.display(row.value))
    if row.accessor.pending then MiseryUI.setText(row.labelText, rowLabel(row.accessor, row.value)) end
    if row.accessor.default == nil then return end
    local changed = differs(row.accessor, row.value)
    paint(row.labelText, changed and CHANGED_COLOR or row.labelColor)
    if valid(row.reset) then row.reset:SetVisibility(changed and SELF_HIT_TEST_INVISIBLE or COLLAPSED) end
end

local function storeRow(row)
    if not row.unsaved then return end
    row.unsaved = false
    row.accessor.set(row.value)
end

local function lever(value)
    local source = try(function() return state.menu.BP_ControlsSettings.CheckBox_InvertAxis end)
    if not valid(source) or try(function() return type(source.WidgetStyle.Padding.Left) == "number" end) ~= true then return nil end
    local box = MiseryUI.make(state.menu, "CheckBox")
    if not valid(box) then return nil end
    local ok = pcall(function()
        box.WidgetStyle = source.WidgetStyle
        box.IsFocusable = false
        box:SetIsChecked(value == true)
    end)
    return ok and box or nil
end

local function leverHolder(template, box, entry, value, text)
    local line, frame = MiseryUI.make(state.menu, "HorizontalBox"), MiseryUI.make(state.menu, "SizeBox")
    local label = MiseryUI.clone(template.label, state.menu)
    if not valid(line) or not valid(frame) or not valid(label) then return nil end
    MiseryUI.setText(label, text)
    pcall(function() label:SetJustification(2) end)
    local textSlot = line:AddChild(label)
    pcall(function()
        textSlot:SetSize({ SizeRule = 1, Value = 1 })
        textSlot:SetVerticalAlignment(2)
        textSlot:SetPadding({ Left = 0, Top = 0, Right = spacerGap(template) * 2, Bottom = 0 })
    end)
    local shrink = MiseryUI.make(state.menu, "ScaleBox")
    if not valid(shrink) then return nil end
    pcall(function()
        frame:SetWidthOverride(LEVER_WIDTH * LEVER_SCALE)
        frame:SetHeightOverride(LEVER_HEIGHT)
        shrink:SetStretch(STRETCH_USER)
        shrink:SetUserSpecifiedScale(LEVER_SCALE)
    end)
    local boxSlot = shrink:AddChild(box)
    pcall(function() boxSlot:SetPadding({ Left = 0, Top = LEVER_DROP, Right = 0, Bottom = 0 }) end)
    frame:AddChild(shrink)
    pcall(function() line:AddChild(frame):SetVerticalAlignment(0) end)
    entry.lever, entry.text, entry.value = box, label, value
    return line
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

local function addDetailRow(template, text, color, indent, gapScale, bullet)
    if not valid(state.rowsBox) then return end
    local line = smallLine(template, text, color)
    if not line then return end
    pcall(function() line:SetAutoWrapText(true) end)
    local inset, gap = labelInset(template), spacerGap(template)
    local content = line
    local mark = bullet and smallLine(template, bullet, color)
    if mark then
        content = MiseryUI.make(state.menu, "HorizontalBox")
        if not valid(content) then return end
        pcall(function() content:SetVisibility(SELF_HIT_TEST_INVISIBLE) end)
        local markSlot = content:AddChild(mark)
        pcall(function() markSlot:SetPadding({ Left = 0, Top = 0, Right = gap, Bottom = 0 }) end)
        local lineSlot = content:AddChild(line)
        pcall(function() lineSlot:SetSize({ SizeRule = 1, Value = 1 }) end)
    end
    local bottom = gap * (gapScale or 1)
    local slot = state.rowsBox:AddChild(content)
    pcall(function()
        slot:SetHorizontalAlignment(0)
        slot:SetPadding({ Left = inset * (indent or 1), Top = 0, Right = inset, Bottom = bottom })
    end)
    state.tail = bottom
end

local function addReset(template, rowBox, selector, entry)
    local anchor = menuButtonAnchor()
    if not anchor then return end
    local button, text = createMenuButton(anchor, T("Reset"))
    local holder = valid(button) and MiseryUI.make(state.menu, "SizeBox")
    if not valid(holder) then return end
    paint(text, CHANGED_COLOR)
    pcall(function() holder:SetWidthOverride(RESET_WIDTH) end)
    holder:AddChild(button)
    rowBox:RemoveChild(selector)
    local slot = rowBox:AddChild(holder)
    pcall(function()
        slot:SetVerticalAlignment(2)
        slot:SetPadding({ Left = spacerGap(template), Top = 0, Right = spacerGap(template), Bottom = 0 })
    end)
    MiseryUI.copySlot(rowBox:AddChild(selector), template.selectorBox)
    entry.reset = holder
    state.rowButtons[button:GetAddress()] = { accessor = { press = function()
        entry.unsaved = false
        entry.value = entry.accessor.default
        entry.accessor.set(entry.value)
        showValue(entry)
    end } }
end

local function addSettingRow(template, accessor)
    if not valid(state.rowsBox) then return end
    tailGap(spacerGap(template))
    local wrap = { [template.labelName] = function(text) return MiseryUI.fitText(state.menu, text) end }
    local row, map = MiseryUI.clone(template.row, state.menu, { wrap = wrap })
    if not valid(row) then return end
    local value = accessor.get()
    MiseryUI.setText(map[template.labelName], rowLabel(accessor, value))
    MiseryUI.setText(map[template.value], accessor.display(value))
    MiseryUI.copySlot(state.rowsBox:AddChild(row), template.row)
    state.tail = 0
    if accessor.description then
        pcall(addDetailRow, template, accessor.description, SEVERITY_COLORS.info, 1, 1)
    else
        tailGap(spacerGap(template))
    end
    local entry = {
        show = showValue, accessor = accessor, value = value, text = map[template.value], labelText = map[template.labelName],
        labelColor = template.labelColor,
        back = map[template.back], next = map[template.next], backDown = false, nextDown = false,
    }
    local selector = map[template.selectorBoxName]
    local rowBox = valid(selector) and try(function() return selector:GetParent() end)
    if valid(rowBox) then
        pcall(function()
            local rowSlot = rowBox.Slot
            local padding = MiseryUI.structValue(rowSlot, "Padding", "margin")
            local half = (padding.Top + padding.Bottom) / 2
            rowSlot:SetPadding({ Left = padding.Left, Top = half, Right = padding.Right, Bottom = half })
        end)
    end
    if valid(rowBox) and accessor.version then addVersion(template, rowBox, selector, accessor) end
    if valid(rowBox) and accessor.lever then
        local box = lever(value)
        local holder = box and leverHolder(template, box, entry, value, accessor.display(value))
        if holder then
            selector:SetVisibility(COLLAPSED)
            MiseryUI.copySlot(rowBox:AddChild(sized(holder, LEVER_ROOM)), template.selectorBox)
            entry.back, entry.next = nil, nil
        end
    elseif valid(rowBox) and accessor.default ~= nil then
        addReset(template, rowBox, selector, entry)
    end
    if valid(rowBox) and accessor.press then
        local anchor = menuButtonAnchor()
        local button, text = nil, nil
        if anchor then button, text = createMenuButton(anchor, accessor.display(value)) end
        if valid(button) then
            selector:SetVisibility(COLLAPSED)
            MiseryUI.copySlot(rowBox:AddChild(sized(button, accessor.version and OPEN_WIDTH or selectorWidth(template))), template.selectorBox)
            entry.text, entry.back, entry.next, entry.button = text, nil, nil, button
            state.rowButtons[button:GetAddress()] = entry
        end
    end
    if accessor.default ~= nil then showValue(entry) end
    state.rows[#state.rows + 1] = entry
end

local function addHeaderRow(template, title, color)
    if not valid(state.rowsBox) then return end
    local header = MiseryUI.clone(template.label, state.menu)
    if not valid(header) then return end
    MiseryUI.setText(header, title)
    paint(header, color or HEADER_COLOR)
    local gap = spacerGap(template)
    tailGap(gap)
    local slot = state.rowsBox:AddChild(header)
    MiseryUI.copySlot(slot, template.label)
    pcall(function() slot:SetPadding({ Left = labelInset(template), Top = gap, Right = 0, Bottom = gap }) end)
    state.tail = gap
end

local function addRow(template, accessor, name)
    local ok, problem = pcall(addSettingRow, template, accessor)
    if not ok then log("row " .. tostring(name or accessor.label) .. " failed: " .. tostring(problem)) end
end

local function put(fn, ...)
    local build = state.build
    if build then build.queue[#build.queue + 1] = table.pack(fn, ...) end
end

local function addFooter(template, label, press, rowName)
    if not valid(state.footer) then
        put(addRow, template, buttonAccessor(rowName or label, rowName and label or T("Open"), press))
        return
    end
    MiseryUI.setText(state.footerText, label)
    state.rows[#state.rows + 1] = {
        accessor = { press = press, display = function() return label end },
        text = state.footerText, back = state.footer, backDown = pressedNow(state.footer),
    }
end

local function addFold(template, key, label, open)
    if state.folds[key] ~= nil then open = state.folds[key] end
    put(addRow, template, buttonAccessor(label, open and T("Hide") or T("Show"), function()
        state.folds[key] = not open
        state.scroll, state.refill = "keep", true
    end))
    return open
end

local function addLogLines(template, lines)
    for _, entry in ipairs(lines) do
        put(addDetailRow, template, logLine(entry), SEVERITY_COLORS[entry.severity], 1, 0.4)
    end
end

local function matches(words, needle)
    for _, word in ipairs(words) do
        if fold(word):find(needle, 1, true) then return true end
    end
    return false
end

local function entryWords(record, index, entry)
    local words = { tostring(entry.label or entry.key) }
    if type(entry.group) == "string" then words[#words + 1] = entry.group end
    for _, choice in ipairs(type(entry.choices) == "table" and entry.choices or {}) do
        if choice.label ~= nil then words[#words + 1] = tostring(choice.label) end
    end
    for _, word in ipairs(record.english and record.english[index] or {}) do words[#words + 1] = word end
    return words
end

local function fillSearch(template, needle)
    put(addHeaderRow, template, T("Search results"))
    local names, found = {}, 0
    for _, record in ipairs(entries()) do
        names[record.id] = record.name
        if matches({ record.name, record.id }, needle) then
            found = found + 1
            put(addRow, template, entryAccessor(record), record.id)
        end
    end
    for _, settings in ipairs(Settings.registered()) do
        local headed = false
        for index, entry in ipairs(settings.schema) do
            if matches(entryWords(settings, index, entry), needle) then
                if not headed then
                    headed = true
                    put(addHeaderRow, template, names[settings.id] or settings.title or settings.id)
                end
                found = found + 1
                put(addRow, template, settingAccessor(settings, entry), settings.id .. "." .. tostring(entry.key))
            end
        end
    end
    if found == 0 then put(addHeaderRow, template, T("No matches")) end
end

local PROFILE_FILE, PROFILE_SLOTS = "hub.profiles.txt", { 1, 2, 3 }

local function readProfiles()
    local profiles = {}
    local text = Settings.readStored(Settings.dataPath(PROFILE_FILE)) or ""
    for slot, kind, list in text:gmatch("(%d+)%s+(%a+)=([^\r\n]*)") do
        local profile = profiles[tonumber(slot)] or { on = {}, off = {} }
        profiles[tonumber(slot)] = profile
        for id in list:gmatch("[%w_]+") do
            if kind == "on" then profile.on[#profile.on + 1] = id elseif kind == "off" then profile.off[#profile.off + 1] = id end
        end
    end
    return profiles
end

local function writeProfiles(profiles)
    local lines = {}
    for _, slot in ipairs(PROFILE_SLOTS) do
        local profile = profiles[slot]
        if profile then
            lines[#lines + 1] = slot .. " on=" .. table.concat(profile.on, ",")
            lines[#lines + 1] = slot .. " off=" .. table.concat(profile.off, ",")
        end
    end
    return Settings.writeFile(Settings.dataPath(PROFILE_FILE), table.concat(lines, "\n") .. "\n")
end

local function addProfiles(template)
    state.profileSlot = state.profileSlot or 1
    put(addHeaderRow, template, T("Mod sets"), GROUP_COLOR)
    put(addDetailRow, template, T("Saves which mods are on or off. Switching changes them after a restart; mods added later stay as they are."), SEVERITY_COLORS.info)
    local profiles = readProfiles()
    local picker = choiceAccessor(T("Set"), PROFILE_SLOTS, function() return state.profileSlot end, function(value)
        state.profileSlot = value
        navigate("list", "keep")
    end)
    picker.display = function(value)
        local profile = profiles[value]
        if not profile then return T("Set %d (empty)", value) end
        return T("Set %d (%d on, %d off)", value, #profile.on, #profile.off)
    end
    put(addRow, template, picker)
    local save = buttonAccessor(T("Save current mods to this set"), T("Save"), nil)
    save.display = function() return state.profileSaved == state.profileSlot and T("Saved") or T("Save") end
    save.press = function()
        local profile = { on = {}, off = {} }
        for _, record in ipairs(Loader.list()) do
            if record.status ~= "external" then
                local list = Loader.isEnabled(record.id) and profile.on or profile.off
                list[#list + 1] = record.id
            end
        end
        local all = readProfiles()
        all[state.profileSlot] = profile
        state.profileSaved = writeProfiles(all) and state.profileSlot or nil
        navigate("list", "keep")
    end
    put(addRow, template, save)
    if profiles[state.profileSlot] then
        local use = buttonAccessor(T("Switch to this set"), T("Use"), nil)
        use.press = function(row)
            if not confirmed(row, true) then return end
            local profile = readProfiles()[state.profileSlot]
            if not profile then return end
            for _, id in ipairs(profile.on) do if Loader.get(id) then Loader.setEnabled(id, true) end end
            for _, id in ipairs(profile.off) do if Loader.get(id) then Loader.setEnabled(id, false) end end
            navigate("list", "keep")
        end
        put(addRow, template, use)
    end
end

local function modName(id)
    local record = findEntry(id)
    return record and record.name or id
end

local function crashButton(label, text, confirm, run)
    local accessor = buttonAccessor(label, text, nil)
    accessor.press = function(row)
        if not confirmed(row, confirm) then return end
        local ok, problem = run()
        if ok == false then log("crash finder: " .. tostring(problem)) end
        navigate("list", "start")
    end
    return accessor
end

local function addCrashFinder(template)
    local found = CrashFind.state()
    local info = SEVERITY_COLORS.info
    if not found then
        put(addHeaderRow, template, T("Find the crashing mod"), GROUP_COLOR)
        put(addDetailRow, template, T("Checks first whether the game crashes with all mods off, then switches half of them off at a time and asks after each restart whether it crashed. The last mod left is tested on its own before it is named. Your on and off choices come back at the end or when you cancel."), info)
        put(addRow, template, crashButton(T("Find the crashing mod"), T("Start"), true, CrashFind.start))
        return
    end
    local cancel = crashButton(T("Cancel and restore my mods"), T("Cancel"), true, CrashFind.cancel)
    if found.step ~= "test" then
        local close = crashButton(T("Crash finder"), T("Close"), false, CrashFind.cancel)
        if found.step == "found" then
            local name = modName(found.result)
            put(addHeaderRow, template, T("Crash finder: probably %s", name), SEVERITY_COLORS.warning)
            put(addDetailRow, template, T("The game crashed with only %s and the mods it needs on, and ran fine with all mods off. Switch it off on its page, or send its author a report from there.", name), info)
        elseif found.step == "unclear" then
            local name = modName(found.result)
            put(addHeaderRow, template, T("Crash finder: no clear answer"), SEVERITY_COLORS.warning)
            put(addDetailRow, template, T("The search ended at %s, but the game ran fine with only that mod on. The crash may need several mods together, or it happens at random. Do not blame this mod yet; you can run the search again.", name), info)
        elseif found.step == "outside" then
            put(addHeaderRow, template, T("Crash finder: not one of these mods"), SEVERITY_COLORS.warning)
            put(addDetailRow, template, T("The game also crashed with all of these mods off. The cause is the game, UE4SS, the Hub itself or a mod the Hub does not run. Open the Hub's own page below, upload a report there and post the link on its Workshop page."), info)
        else
            put(addHeaderRow, template, T("Crash finder: no single mod found"), SEVERITY_COLORS.warning)
            put(addDetailRow, template, T("The game did not crash in any round. The crash may need several mods together, or it happens at random."), info)
        end
        put(addDetailRow, template, T("Restart the game once more to get your mods back as they were."), info)
        if found.result then
            put(addRow, template, buttonAccessor(modName(found.result), T("Open"), function() openMod(found.result) end))
        elseif found.step == "outside" then
            put(addRow, template, buttonAccessor("MISERY Mod Hub", T("Open"), function() openMod(Loader.hubId) end))
        end
        put(addRow, template, close)
        return
    end
    put(addHeaderRow, template, T("Crash finder: round %d", found.round), SEVERITY_COLORS.warning)
    if found.phase == "none" then
        put(addDetailRow, template, T("First check: all mods are off for this round, to see whether the game crashes without them."), info)
    elseif found.phase == "alone" then
        put(addDetailRow, template, T("Last check: only %s and the mods it needs are on for this round.", modName(found.suspects[1])), info)
    else
        put(addDetailRow, template, T("%d mods on for this round, %d left under suspicion.", #found.innocent + #found.testing, #found.suspects), info)
    end
    if not CrashFind.restarted() then
        put(addDetailRow, template, T("Restart the game and play until the crash usually happens. Then come back here and answer."), SEVERITY_COLORS.warning)
    else
        if CrashFind.newReports() > 0 then
            put(addDetailRow, template, T("The game wrote a crash report during the last session, so it most likely crashed."), SEVERITY_COLORS.warning)
        end
        put(addDetailRow, template, T("Did the game crash in the last session?"), info)
        put(addRow, template, crashButton(T("Yes, the game crashed"), T("Crashed"), false, function() return CrashFind.answer(true) end))
        put(addRow, template, crashButton(T("No, it ran fine"), T("No crash"), false, function() return CrashFind.answer(false) end))
    end
    put(addRow, template, cancel)
end

local WORKSHOP_BROWSE = "https://steamcommunity.com/workshop/browse/?appid=2119830&searchtext="
local WORKSHOP_ITEM = "https://steamcommunity.com/sharedfiles/filedetails/?id="

local function urlEncode(text)
    return (text:gsub("[^%w%-%._~]", function(char) return string.format("%%%02X", char:byte()) end))
end

local function showAddress(url)
    local spec = {
        title = T("Steam overlay is off"), text = T("Open this address in a browser. Click it, then press Ctrl+A and Ctrl+C to copy it."),
        input = { value = url }, confirm = T("Close"), cancel = false,
    }
    if not Modal.open(state.menu, spec) and not Modal.open(spec) then Layout.notify(url) end
end

local function openInOverlay(url)
    local friends = StaticFindObject("/Script/SteamCorePro.Default__SteamProFriends")
    local utils = StaticFindObject("/Script/SteamCorePro.Default__SteamProUtils")
    local called, problem = false, "SteamCorePro not found"
    if valid(friends) then called, problem = pcall(function() friends:ActivateGameOverlayToWebPage(url, 0) end) end
    local overlay = valid(utils) and try(function() return utils:IsOverlayEnabled() end)
    log(string.format("workshop page %s: overlay call %s, overlay %s", url, called and "ok" or "failed (" .. tostring(problem) .. ")",
        overlay == true and "on" or "off"))
    if not called or overlay ~= true then showAddress(url) end
end

-- WHY: Lua numbers lose 64-bit Workshop ids, so the id is the digits of the Steam install folder name, kept as a string.
local function workshopId(record)
    if record.source ~= "workshop" or type(record.folder) ~= "string" then return nil end
    return record.folder:match("[\\/](%d+)[\\/]?$")
end

local function fillList(template)
    if not state.searchPinned then put(addSearchRow, template) end
    addFooter(template, T("Browse Workshop"), function() openInOverlay(WORKSHOP_BROWSE .. urlEncode(trim(state.queryText or ""))) end)
    if state.queryKey ~= "" then return fillSearch(template, state.queryKey) end
    local finding = CrashFind.state()
    if finding then addCrashFinder(template) end
    put(addHeaderRow, template, T("Installed mods"))
    put(addRow, template, choiceAccessor(T("Filter"), LIST_FILTERS, function() return state.filter end, function(value)
        state.filter = value
        navigate("list", "start")
    end))
    local match, shown = LIST_MATCH[state.filter] or LIST_MATCH.all, 0
    for _, record in ipairs(entries()) do
        if match(record) then
            shown = shown + 1
            put(addRow, template, entryAccessor(record), record.id)
        end
    end
    if shown == 0 then put(addHeaderRow, template, T("None found")) end
    put(addRow, template, logAccessor(nil))
    if not finding then addCrashFinder(template) end
    addProfiles(template)
end

local function addVersionNotes(template, entry, color)
    put(addDetailRow, template, T("Version %s", entry.version), color, nil, NOTE_GAP)
    for _, note in ipairs(entry.notes) do put(addDetailRow, template, note, SEVERITY_COLORS.info, nil, NOTE_GAP, "-") end
end

local function openChanges()
    navigate("changes", "start")
end

local function addChanges(template, record)
    state.whatsNew = state.whatsNew or {}
    if state.whatsNew[record.id] == nil then
        state.whatsNew[record.id] = unseen(record)
        Changelog.markSeen(record.id, record.version)
    end
    local fresh, all = state.whatsNew[record.id], Changelog.read(record.folder)
    if #fresh == 0 and #all == 0 then return end
    if not addFold(template, "changes:" .. record.id, #fresh > 0 and T("What's new") or T("Latest changes"), #fresh > 0) then return end
    if require("lang").code == "ru" then put(addDetailRow, template, T("Change notes are in English."), SEVERITY_COLORS.info) end
    local shown = 0
    for _, entry in ipairs(#fresh > 0 and fresh or { all[1] }) do
        if shown >= WHATS_NEW_VERSIONS then break end
        shown = shown + 1
        addVersionNotes(template, entry, #fresh > 0 and SEVERITY_COLORS.warning or nil)
    end
    if #all > shown then put(addRow, template, buttonAccessor(T("All changes"), T("Show"), openChanges)) end
end

local Report = require("report")

local function reportRows(template, record)
    local id = not record.hub and record.id or nil
    state.reportLinks = state.reportLinks or {}
    put(addHeaderRow, template, T("Report a problem"), GROUP_COLOR)
    put(addDetailRow, template, T("Saves the mod list and the recent mod log, with your Windows user name removed. Paste the link or the file into a Workshop comment."), SEVERITY_COLORS.info)
    put(addRow, template, buttonAccessor(T("Save report"), T("Save"), function()
        local text, problem = Report.build(nil, id)
        local path = text and Report.save(text)
        if path then Report.open(path) else log("report failed: " .. tostring(problem)) end
    end))
    local upload = buttonAccessor(T("Upload report and copy link"), T("Upload"), nil)
    upload.press = function(row)
        if Report.busy() then return end
        if not confirmed(row, true) then return end
        local text = Report.build(nil, id)
        local path = text and Report.save(text)
        if not path then return end
        MiseryUI.setText(row.text, T("Uploading..."))
        local started = Report.upload(path, function(url, problem)
            if url then
                Report.copy(url)
                state.reportLinks[record.id] = url
                log("report uploaded: " .. url)
            else
                log("report upload failed: " .. tostring(problem))
            end
            if valid(row.text) then MiseryUI.setText(row.text, url and T("Link copied") or T("Upload failed")) end
        end)
        if not started then MiseryUI.setText(row.text, T("Upload failed")) end
    end
    put(addRow, template, upload)
    local link = state.reportLinks[record.id]
    if link then put(addDetailRow, template, T("Link: %s (copied)", link), SEVERITY_COLORS.warning) end
    put(addDetailRow, template, T("Uploads go to dpaste.com and expire after 90 days."), SEVERITY_COLORS.info)
end

local function fillChanges(template)
    local record = findEntry(state.modId)
    addFooter(template, T("Back"), function() navigate("mod", state.scrolls.mod or "start") end, record and record.name or T("Installed mods"))
    if not record then return end
    put(addHeaderRow, template, T("%s: changes", record.name))
    if require("lang").code == "ru" then put(addDetailRow, template, T("Change notes are in English."), SEVERITY_COLORS.info) end
    for _, entry in ipairs(Changelog.read(record.folder)) do addVersionNotes(template, entry) end
end

local function fillMod(template)
    local record = findEntry(state.modId)
    addFooter(template, T("Back"), backToList, T("Installed mods"))
    if not record then
        put(addHeaderRow, template, T("None found"))
        return
    end
    put(addHeaderRow, template, record.name)
    local settings = settingsRecord(record.id)
    local info = SEVERITY_COLORS.info
    local summary = settings and settings.schema.description
    if type(summary) ~= "string" or summary == "" then summary = record.description end
    if summary then put(addDetailRow, template, summary, info) end
    if record.author then put(addDetailRow, template, T("Author: %s", record.author), info) end
    local source = sourceText(record)
    if source then put(addDetailRow, template, T("Source: %s", source), info) end
    local slow, rate, longest = heavy(record.id)
    if rate and not record.hub and record.status == "loaded" then
        put(addDetailRow, template, T("Performance: %.1f ms per second, longest call %d ms", rate, math.floor(longest + 0.5)), slow and SEVERITY_COLORS.warning or info)
        if slow then put(addDetailRow, template, T("This mod takes more time than most; if the game stutters, try switching it off."), SEVERITY_COLORS.warning) end
    end
    if record.problem then put(addDetailRow, template, problemText(record)) end
    if record.overlap then put(addDetailRow, template, record.overlap, SEVERITY_COLORS.warning) end
    if record.update then
        local notice = record.hub and T("MISERY Mod Hub %s downloaded; restart the game to use it", record.update)
            or T("%s downloaded; restart the game to use it", record.update)
        put(addDetailRow, template, notice)
    end
    if not record.hub then put(addRow, template, enabledAccessor(record), record.id) end
    local published = workshopId(record)
    if published then
        put(addRow, template, buttonAccessor(T("Workshop page"), T("Open"), function() openInOverlay(WORKSHOP_ITEM .. published) end))
    end
    if settings then
        local hasValues, group, shown = false, nil, true
        for _, entry in ipairs(settings.schema) do
            local name = type(entry.group) == "string" and entry.group ~= "" and entry.group or nil
            if name ~= group then
                shown = true
                if name and #settings.schema > FOLD_SETTINGS then
                    shown = addFold(template, "group:" .. settings.id .. ":" .. name, name, true)
                elseif name then
                    put(addHeaderRow, template, name, GROUP_COLOR)
                end
            end
            group = name
            if shown then
                put(addRow, template, settingAccessor(settings, entry), settings.id .. "." .. tostring(entry.key))
                if entry.type == "keybind" then
                    local others = keyConflicts(settings.id, entry.key)
                    if #others > 0 then put(addDetailRow, template, T("Also used by %s", table.concat(others, ", ")), SEVERITY_COLORS.warning) end
                end
            end
            hasValues = hasValues or entry.type ~= "button"
        end
        if hasValues then put(addRow, template, resetAccessor(settings)) end
    end
    addChanges(template, record)
    put(addRow, template, logAccessor(record.id))
    addLogLines(template, (Logbook.select(modMatch(record.id), 0, PREVIEW_LINES)))
    reportRows(template, record)
end

local function pageButton(label, text, step)
    return buttonAccessor(label, text, function()
        state.logPage = math.max(0, (state.logPage or 0) + step)
        navigate("log", "start")
    end)
end

local function fillLog(template)
    put(addHeaderRow, template, T("Mod log"))
    local origin = state.logReturn == "mod" and findEntry(state.modId)
    addFooter(template, T("Back"), backFromLog, origin and origin.name or T("Installed mods"))
    put(addRow, template, choiceAccessor(T("Filter"), state.logMod and LOG_FILTERS_MOD or LOG_FILTERS, function() return state.logFilter end, function(value)
        state.logFilter, state.logPage = value, 0
        navigate("log", "start")
    end))
    local match = logMatch()
    state.logPage = state.logPage or 0
    local lines, total = Logbook.select(match, state.logPage * LOG_PAGE, LOG_PAGE)
    if #lines == 0 and state.logPage > 0 then
        state.logPage = 0
        lines, total = Logbook.select(match, 0, LOG_PAGE)
    end
    local first = state.logPage * LOG_PAGE
    local range = T("Newest first, lines %d-%d of %d", math.min(first + 1, total), first + #lines, total)
    put(addRow, template, buttonAccessor(range, T("Refresh"), function() navigate("log", "start") end))
    if state.logPage > 0 then put(addRow, template, pageButton(T("Newer lines"), T("Newer"), -1)) end
    if first + #lines < total then put(addRow, template, pageButton(T("Older lines"), T("Older"), 1)) end
    if #lines == 0 then put(addHeaderRow, template, T("None found")) end
    addLogLines(template, lines)
end

local FILLS = { list = fillList, mod = fillMod, log = fillLog, changes = fillChanges }

local function retireButtons()
    for _, row in ipairs(state.rows) do storeRow(row) end
    state.tail = nil
    state.retired = state.rowButtons
    state.rows, state.rowButtons, state.pendingScroll, state.build = {}, {}, nil, nil
end

local function stepBuild()
    local build = state.build
    if not build then return end
    local deadline = os.clock() + BUILD_SECONDS
    while build.index <= #build.queue do
        local item = build.queue[build.index]
        build.index = build.index + 1
        local ok, problem = pcall(item[1], table.unpack(item, 2, item.n))
        if not ok then log("page " .. tostring(state.view) .. " row failed: " .. tostring(problem)) end
        if state.build ~= build or os.clock() >= deadline then return end
    end
    state.build = nil
    local offset = type(build.scroll) == "number" and build.scroll > 0 and build.scroll or nil
    scrollTo(offset)
    state.pendingScroll = offset and { offset = offset, frames = SCROLL_FRAMES } or nil
end

local function showSearch()
    local box = state.search
    if not valid(box) then return end
    if state.searchPinned and valid(state.searchPlate) then
        pcall(function() state.searchPlate:SetVisibility(state.view == "list" and VISIBLE or COLLAPSED) end)
    end
    if state.view == "list" and state.shownView ~= "list" then pcall(function() box:SetText(FText(state.queryText)) end) end
end

local function templateAlive()
    local template = state.template
    return template ~= nil and valid(template.row) and valid(template.label) and valid(template.selectorBox)
end

local function render()
    local scroll = state.scroll
    if scroll == "keep" then scroll = scrollOffset() end
    state.scroll = nil
    Keys.cancelCapture()
    retireButtons()
    MiseryUI.clear(state.rowsBox)
    showSearch()
    state.shownView = state.view
    state.build = { queue = {}, index = 1, scroll = scroll }
    local ok, problem = pcall(FILLS[state.view] or fillList, state.template)
    if not ok then log("page " .. tostring(state.view) .. " failed: " .. tostring(problem)) end
    stepBuild()
end

local function buildPage()
    local template = videoTemplate()
    if not template then return false end
    local canvas = try(function() return template.page:GetParent() end)
    if not valid(canvas) then return false end
    state.search, state.searchPinned = nil, false
    local wrap = {}
    if template.scrollName and template.scrollName ~= "" then
        wrap[template.scrollName] = function(scroll) return pinSearch(template, scroll) end
    end
    local root, map = MiseryUI.clone(template.root, state.menu, {
        leaf = { [template.listName] = true },
        hide = function(_, name, kind) return kind == "Button" and name ~= template.footer end,
        wrap = wrap,
    })
    if not valid(root) or not valid(map[template.listName]) then return false end
    local title = template.title and map[nameOf(template.title)]
    if valid(title) then
        MiseryUI.setText(title, T("MODS"))
        pcall(function() title:GetParent().Slot:SetPadding(TITLE_PADDING) end)
    end
    state.footer, state.footerText = template.footer and map[template.footer], template.footerText and map[template.footerText]
    local font = MiseryUI.structValue(template.label, "Font", "font")
    if valid(state.footerText) and font then pcall(function() state.footerText:SetFont(font) end) end
    paint(state.footerText, template.labelColor)
    local slot = canvas:AddChildToCanvas(root)
    MiseryUI.copySlot(slot, template.page)
    root:SetVisibility(COLLAPSED)
    state.page, state.rowsBox, state.canvas, state.template = root, map[template.listName], canvas, template
    if not state.searchPinned then log("search box goes inside the list") end
    return true
end

local function settingsMenu()
    return hostSettings()
end

local function buildButton()
    local anchor = menuButtonAnchor()
    local list = anchor and try(function() return anchor:GetParent() end)
    if not valid(list) then return false end
    local button = createMenuButton(anchor, T("Mods"), true)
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
    state.open, state.refill, state.typing, state.shownView = false, false, false, nil
    Keys.cancelCapture()
    Keys.setMuted(false)
    retireButtons()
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
    if valid(state.page) and not templateAlive() then
        pcall(function() state.page:SetVisibility(COLLAPSED) end)
        state.page = nil
    end
    if not valid(state.page) and not buildPage() then log("page build failed"); return end
    state.hidden = {}
    for _, page in ipairs(centerPages()) do
        if isShown(page) then
            state.hidden[#state.hidden + 1] = { widget = page, visibility = page:GetVisibility() }
            page:SetVisibility(COLLAPSED)
        end
    end
    state.view, state.scroll, state.scrolls, state.refill = "list", "start", {}, false
    state.queryText, state.queryKey, state.shownView, state.profileSaved = "", "", nil, nil
    render()
    state.page:SetVisibility(SELF_HIT_TEST_INVISIBLE)
    state.open = true
end

local function registerHook()
    if state.hookRegistered then return end
    local ok, problem = pcall(function()
        RegisterHook(MENU_BUTTON_CLICK, function(context)
            if not valid(state.known) then return end
            local clicked = context:get()
            local key = valid(clicked) and clicked:GetAddress() or nil
            local entry = key and state.rowButtons[key]
            if entry then
                if state.refill then return end
                local ok, problem = pcall(entry.accessor.press, entry, 1)
                if not ok then log("button failed: " .. tostring(problem)) end
                return
            end
            if key and state.retired[key] then return end
            if key and key == state.buttonAddress then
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
    for _, host in ipairs(HOSTS) do
        for _, menu in ipairs(FindAllOf(host.class) or {}) do
            if isInstance(menu) and try(function() return menu:IsInViewport() end) == true then return menu, host end
        end
    end
end

local function pollSearch()
    local box = state.search
    if state.view ~= "list" or state.build or not valid(box) then return end
    local text = try(function() return box:GetText():ToString() end)
    if type(text) ~= "string" or text == state.queryText then return end
    state.queryText = text
    local key = fold(trim(text))
    if key == state.queryKey then return end
    state.queryKey = key
    state.scroll, state.refill = "start", true
end

local SIDES = { { name = "back", flag = "backDown", direction = -1 }, { name = "next", flag = "nextDown", direction = 1 } }

local function pollRows()
    if state.refill then
        state.refill = false
        if templateAlive() then render() else closePage(false) end
        return
    end
    if state.build then stepBuild() end
    local pending = state.pendingScroll
    if pending then
        pending.frames = pending.frames - 1
        if pending.frames <= 0 then
            state.pendingScroll = nil
            scrollTo(pending.offset)
        end
    end
    for _, row in ipairs(state.rows) do
        if row.armedUntil and os.clock() > row.armedUntil then
            row.armedUntil = nil
            MiseryUI.setText(row.text, row.accessor.display(row.value))
        end
        if valid(row.lever) then
            local on = try(function() return row.lever:IsChecked() end)
            if type(on) == "boolean" and on ~= row.value then
                row.value = on
                row.accessor.set(on)
                showValue(row)
            end
        end
        for _, side in ipairs(SIDES) do
            local button = row[side.name]
            local down = button ~= nil and pressedNow(button)
            local now = os.clock()
            if down and (not row[side.flag] or (row.accessor.repeats and now >= (row.repeatAt or math.huge))) then
                if row.accessor.press then
                    row.accessor.press(row, side.direction)
                else
                    row.repeatAt = now + (row[side.flag] and REPEAT_SECONDS or HOLD_SECONDS)
                    row.value = row.accessor.step(row.value, side.direction)
                    if row[side.flag] then row.unsaved = true else row.accessor.set(row.value) end
                    showValue(row)
                end
            elseif row[side.flag] and not down then
                storeRow(row)
            end
            row[side.flag] = down
        end
        if state.refill then return end
    end
end

local function forgetMenu()
    state.menu, state.known, state.menuAddress = nil, nil, nil
    state.button, state.buttonAddress, state.page, state.rowsBox, state.open, state.refill = nil, nil, nil, nil, false, false
    state.rows, state.rowButtons, state.retired, state.pendingScroll, state.build = {}, {}, {}, nil, nil
    state.search, state.searchPinned, state.shownView, state.template, state.canvas = nil, false, nil, nil, nil
    state.footer, state.footerText, state.searchPlate = nil, nil, nil
end

local function update()
    state.frame = state.frame + 1
    if valid(state.menu) and not state.open and state.frame % 30 == 0 and try(function() return state.menu:IsInViewport() end) ~= true then
        state.menu = nil
    end
    if not valid(state.menu) then
        if state.menuAddress and not valid(state.known) then forgetMenu() end
        state.scanTick = state.scanTick + 1
        if state.scanTick % 30 ~= 0 then return end
        local menu, host = findMenu()
        if not menu then return end
        state.menu, state.host = menu, host
        if address(menu) ~= state.menuAddress then
            forgetMenu()
            state.menu, state.host, state.known, state.menuAddress = menu, host, menu, address(menu)
        end
    end
    settlePendingRestore()
    if valid(state.button) then
        if not state.freshAt or os.clock() - state.freshAt > FRESH_SECONDS then
            state.freshAt, state.freshCount = os.clock(), 0
            for _, record in ipairs(entries()) do
                if (state.whatsNew and state.whatsNew[record.id]) == nil and #unseen(record) > 0 then state.freshCount = state.freshCount + 1 end
            end
        end
        local label = #Loader.updates > 0 and T("Mods (update)") or (state.freshCount > 0 and T("Mods (%d new)", state.freshCount)) or T("Mods")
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
        pollSearch()
    end
    state.typing = searchFocused()
    pollRows()
end

local function tick()
    state.typing = false
    update()
end

LoopInGameThreadAfterFrames(1, function()
    local ok, problem = pcall(tick)
    Keys.setMuted(state.typing)
    if not ok and not state.reported then
        state.reported = true
        log("tick failed: " .. tostring(problem))
    end
end)

local DEV_VIEWS = { mod = "mod", changes = "changes", log = "log" }
if HUB_FOLDER and Settings.readFile(HUB_FOLDER .. "\\dev.txt") then
    local commandPath = Settings.dataPath("hub.menu.txt")
    LoopInGameThreadWithDelay(500, function()
        local command = Settings.readFile(commandPath)
        if not command then return end
        os.remove(commandPath)
        local verb, id = command:match("^%s*(%a+)%s*([%w_]*)")
        if verb == "open" and not state.open then
            openPage()
        elseif verb == "close" and state.open then
            closePage(true)
        elseif DEV_VIEWS[verb] and id ~= "" then
            state.modId = id
            navigate(DEV_VIEWS[verb], "start")
        elseif verb == "list" then
            navigate("list", "start")
        elseif verb == "crash" then
            local actions = {
                start = CrashFind.start, cancel = CrashFind.cancel,
                yes = function() return CrashFind.answer(true) end, no = function() return CrashFind.answer(false) end,
            }
            local result, problem = true, nil
            if actions[id] then result, problem = actions[id]() end
            local found = CrashFind.state()
            log(string.format("crash finder %s: %s %s; step=%s round=%s testing=%s suspects=%s result=%s reports=%d", id, tostring(result), tostring(problem or ""),
                found and found.step or "none", found and found.round or 0, found and table.concat(found.testing, ",") or "",
                found and table.concat(found.suspects, ",") or "", found and tostring(found.result) or "", CrashFind.newReports()))
            if state.open then navigate("list", "start") end
        elseif verb == "report" then
            local text, problem = Report.build(nil, id ~= "" and id or nil)
            local path = text and Report.save(text)
            log(string.format("menu report: %s", path and (#text .. " chars -> " .. path) or tostring(problem)))
        end
        log(string.format("menu command %q: open=%s view=%s", command:gsub("%s+$", ""), tostring(state.open), tostring(state.view)))
    end)
end

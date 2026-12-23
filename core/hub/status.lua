local MiseryUI = require("MiseryUI")
local Loader = require("loader")
local Settings = require("settings")
local World = require("world")
local Layout = require("layout")
local CrashFind = require("crashfind")
local Recovery = require("recovery")
local T = require("lang").hub

local Status = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local POLL_SECONDS, SEARCH_SECONDS, TEXT_SCALE, MIN_SIZE, MAX_SIZE = 1, 0.25, 0.6, 15, 20
local QUIET = { SpecifiedColor = { R = 0.78, G = 0.75, B = 0.68, A = 0.95 }, ColorUseRule = 0 }
local SHADOW, SHADOW_OFFSET = { R = 0, G = 0, B = 0, A = 0.9 }, { X = 2, Y = 2 }
local WARN = { SpecifiedColor = { R = 0.92, G = 0.65, B = 0.35, A = 1 }, ColorUseRule = 0 }
local PLACES = {
    pause = { class = "BP_InGameMenu_C", page = "BP_InGameStartMenu", flow = true, justify = 1 },
    main = {
        class = "BP_MainMenu_C", page = "BP_StartMenu",
        anchors = { Minimum = { X = 0, Y = 1 }, Maximum = { X = 0, Y = 1 } },
        offsets = { Left = 28, Top = -20, Right = 680, Bottom = 48 }, alignment = { X = 0, Y = 1 }, justify = 0, wrap = 680,
    },
}

local state = { context = nil, polledAt = -100, shown = {}, verified = nil, running = nil, checked = false }

local function readBuilds()
    if state.checked then return end
    state.checked = true
    local core = state.context and state.context.core
    state.verified = core and (Settings.readFile(core .. "\\verified.txt") or ""):match("(%d+)")
    local ok, directories = pcall(IterateGameDirectories)
    local game = ok and directories and directories.Game
    local root = type(game) == "table" and Loader.normalize(game.__absolute_path or "") or ""
    local steamapps = root:match("^(.*)\\common\\[^\\]+\\[^\\]+$")
    local manifest = steamapps and Settings.readFile(steamapps .. "\\appmanifest_2119830.acf")
    state.running = manifest and manifest:match('"buildid"%s+"(%d+)"')
end

function Status.installOutdated()
    if state.outdated == nil then
        local context = state.context or {}
        local shipped = context.core and Settings.readFile(context.core .. "\\install\\payload\\bootstrap\\main.lua")
        local installed = context.home and Settings.readFile(context.home .. "\\Scripts\\main.lua")
        local function starter(text) return tonumber(text:match("local STARTER%s*=%s*(%d+)")) or 1 end
        state.outdated = shipped ~= nil and installed ~= nil and starter(shipped) > starter(installed)
    end
    return state.outdated
end

function Status.gameUpdated()
    readBuilds()
    return state.verified ~= nil and state.running ~= nil and state.verified ~= state.running
end

function Status.lines()
    local loaded, problems = 0, 0
    for _, record in ipairs(Loader.list()) do
        if record.status == "loaded" then loaded = loaded + 1 end
        if record.status == "error" or (record.problem and record.status ~= "external") then problems = problems + 1 end
    end
    local first = string.format("MISERY Mod Hub %s | %s", Loader.hubVersion or "?", T("Mods: %d", loaded))
    local second
    local finding = CrashFind.state()
    if finding and finding.step == "test" then
        second = CrashFind.restarted() and T("Crash finder round %d: answer on Settings, Mods", finding.round)
            or T("Crash finder round %d: restart the game", finding.round)
    elseif finding then
        second = T("Crash finder finished; see Settings, Mods")
    elseif Loader.paused then
        second = T("The game crashed twice while starting, so mods are off until you restart; see Settings, Mods")
    elseif Recovery.crashed and not World.player() then
        second = T("The game crashed last time; if it happens again, see Settings, Mods")
    elseif Loader.hubUpdate then
        second = T("MISERY Mod Hub %s downloaded; restart the game to use it", Loader.hubUpdate)
    elseif Status.installOutdated() then
        second = T("Run Install.cmd again to finish updating the Hub")
    elseif problems > 0 then
        second = T("Mods needing attention: %d; see Settings, Mods", problems)
    elseif Status.gameUpdated() then
        second = T("Game updated since these mods were last checked")
    end
    return first, second
end

local function gameFont(block)
    local font = MiseryUI.structValue(block, "Font", "font")
    local family = font and try(function() return font.FontObject:GetFullName() end) or ""
    return family ~= "" and not family:find("Roboto", 1, true) and not family:find("/Engine/", 1, true)
end

local BUTTONS = { BP_MenuButton_C = true, BP_WidgetToggleButton_C = true }

local function firstText(root)
    local pending, visited, fallback = { root }, 0, nil
    while #pending > 0 and visited < 600 do
        local widget = table.remove(pending, 1)
        visited = visited + 1
        local kind = MiseryUI.className(widget)
        if BUTTONS[kind] then
            local label = try(function() return widget.Text end)
            if valid(label) and gameFont(label) then return label end
        end
        if not fallback and kind == "TextBlock" and gameFont(widget) then fallback = widget end
        local nested = MiseryUI.treeRoot(widget)
        if nested then pending[#pending + 1] = nested end
        for _, child in ipairs(MiseryUI.children(widget)) do pending[#pending + 1] = child end
    end
    return fallback
end

local function firstButton(root)
    local pending, visited = { root }, 0
    while #pending > 0 and visited < 600 do
        local widget = table.remove(pending, 1)
        visited = visited + 1
        if MiseryUI.className(widget) == "BP_MenuButton_C" then return widget end
        for _, child in ipairs(MiseryUI.children(widget)) do pending[#pending + 1] = child end
    end
end

local function pageFlow(menu, place)
    local page = try(function() return menu[place.page] end)
    local root = valid(page) and MiseryUI.treeRoot(page)
    local current = root and firstButton(root)
    local flow, below
    while valid(current) do
        local parent = try(function() return current:GetParent() end)
        if not valid(parent) then break end
        if MiseryUI.className(parent) == "VerticalBox" then flow, below = parent, current end
        current = parent
    end
    return flow, below
end

local function attach(menu, place, block)
    if place.flow then
        local flow, sibling = pageFlow(menu, place)
        local slot = valid(flow) and try(function() return flow:AddChildToVerticalBox(block) end)
        if not valid(slot) then return false end
        MiseryUI.copySlot(slot, sibling)
        pcall(function() slot:SetSize({ SizeRule = 0, Value = 1.0 }) end)
        pcall(function() slot:SetHorizontalAlignment(0) end)
        return true
    end
    local root = MiseryUI.treeRoot(menu)
    local slot = MiseryUI.className(root) == "CanvasPanel" and try(function() return root:AddChildToCanvas(block) end)
    if not valid(slot) then return false end
    pcall(function() slot:SetAnchors(place.anchors) end)
    pcall(function() slot:SetOffsets(place.offsets) end)
    pcall(function() slot:SetAlignment(place.alignment) end)
    pcall(function() slot:SetAutoSize(true) end)
    pcall(function() slot:SetZOrder(100) end)
    return true
end

local function build(menu, place)
    local root = MiseryUI.treeRoot(menu)
    if not root then return nil end
    local block = MiseryUI.make(menu, "TextBlock")
    if not valid(block) then return nil end
    local source = firstText(root)
    local font = valid(source) and MiseryUI.structValue(source, "Font", "font")
    if font then
        pcall(function() block:SetFont(font) end)
        local own = MiseryUI.structValue(block, "Font", "font")
        if own then
            pcall(function() own.Size = math.min(MAX_SIZE, math.max(MIN_SIZE, math.floor(own.Size * TEXT_SCALE))) end)
            pcall(function() own.LetterSpacing = 0 end)
            pcall(function() own.FontMaterial = nil end)
            pcall(function() block:SetFont(own) end)
        end
    end
    pcall(function() block:SetShadowOffset(SHADOW_OFFSET) end)
    pcall(function() block:SetShadowColorAndOpacity(SHADOW) end)
    pcall(function() block:SetJustification(place.justify) end)
    pcall(function() block:SetAutoWrapText(place.wrap == nil) end)
    if place.wrap then pcall(function() block.WrapTextAt = place.wrap end) end
    if not attach(menu, place, block) then return nil end
    pcall(function() block:SetVisibility(3) end)
    return { block = block, menu = menu, place = place, text = nil }
end

local function refresh(entry)
    local first, second = Status.lines()
    local text = second and (first .. "\n" .. second) or first
    if entry.text == text then return end
    entry.text = text
    MiseryUI.setText(entry.block, text)
    pcall(function() entry.block:SetColorAndOpacity(second and WARN or QUIET) end)
end

local function visibleMenu(class)
    for _, menu in ipairs(FindAllOf(class) or {}) do
        local live = valid(menu) and not (try(function() return menu:GetFullName() end) or "Default__"):find("Default__", 1, true)
        if live and try(function() return menu:IsInViewport() end) == true then return menu end
    end
end

local function showOnPage(entry)
    local page = entry.place.page and try(function() return entry.menu[entry.place.page] end)
    local shown = not entry.place.page or (valid(page) and try(function() return page:IsVisible() end) == true)
    if entry.shown ~= shown then
        entry.shown = shown
        pcall(function() entry.block:SetVisibility(shown and 3 or 1) end)
    end
end

function Status.poll(urgent)
    for _, entry in pairs(state.shown) do
        if valid(entry.menu) and valid(entry.block) then showOnPage(entry) end
    end
    for key, entry in pairs(state.shown) do
        if not valid(entry.menu) or not valid(entry.block) then state.shown[key] = nil end
    end
    local now = os.clock()
    local playing = World.player() ~= nil
    if not urgent and now - (state.searchedAt or -100) < (playing and POLL_SECONDS or SEARCH_SECONDS) then return end
    state.searchedAt = now
    local place = playing and PLACES.pause or PLACES.main
    local menu = visibleMenu(place.class)
    if not menu then return end
    local key = menu:GetAddress()
    local entry = state.shown[key]
    if not entry then
        entry = build(menu, place)
        if not entry then return end
        state.shown[key] = entry
    end
    if entry.text and os.clock() - state.polledAt < POLL_SECONDS then return end
    state.polledAt = os.clock()
    refresh(entry)
    showOnPage(entry)
end

function Status.start(context)
    state.context = context
    LoopInGameThreadWithDelay(100, function() pcall(Status.poll) end)
    Layout.onScreen(function(screen) if screen.paused then pcall(Status.poll, true) end end)
end

return Status

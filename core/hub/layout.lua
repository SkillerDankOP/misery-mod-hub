local MiseryUI = require("MiseryUI")
local World = require("world")

local Layout = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local COLLAPSED, PASS_THROUGH = 1, 3
local SCREEN_SECONDS, CONTAINER_SECONDS = 0.15, 0.4
local MARGIN_SHARE, GAP_SHARE = 0.015, 0.008
local EDGES = {
    right = { anchor = { X = 1, Y = 0 }, align = { X = 1, Y = 0 }, sign = 1, top = true },
    left = { anchor = { X = 0, Y = 0 }, align = { X = 0, Y = 0 }, sign = 1, top = true },
    bottomleft = { anchor = { X = 0, Y = 1 }, align = { X = 0, Y = 1 }, sign = -1, top = false },
    bottomright = { anchor = { X = 1, Y = 1 }, align = { X = 1, Y = 1 }, sign = -1, top = false },
}
local NOTE = { message = "Message_2_7839810D4B82BA098B267494175BD032", color = "TextColor_6_3EB6E95D4D2888E776728988C692E288" }
local NOTE_COLOR = { R = 0.9, G = 0.88, B = 0.75, A = 1 }
local PLAYER_OWNERS = { BP_SGKController_C = true, BP_GlobalInventoryManager_C = true }

local SHOWN, SCAN_SECONDS = { [0] = true, [3] = true, [4] = true }, 2

local panels, reserves, claims = {}, {}, {}
local cache = { screenAt = -100, containerAt = -100 }
local corners = { at = -100, hud = nil, list = {}, extents = {} }

local player = World.player

local function viewport(pawn)
    local layout = StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    local size = valid(layout) and try(function() return layout:GetViewportSize(pawn) end)
    local scale = valid(layout) and try(function() return layout:GetViewportScale(pawn) end)
    if not size or type(size.X) ~= "number" or size.X <= 0 or type(scale) ~= "number" or scale <= 0 then return nil end
    return { width = size.X / scale, height = size.Y / scale }
end

local STATION_OPEN = "/Game/SurvivalGameKitV2/Components/BP_PlayerInventory.BP_PlayerInventory_C:ClientOpenExtInv"
local STATION_PANELS, HOOK_RETRY_SECONDS = { "BP_ExtCraftingMenu_C", "BP_ExtCookingMenu_C" }, 2
local station = { hooked = false, triedAt = -100, opened = false }

local function hookStation(now)
    if station.hooked or now - station.triedAt < HOOK_RETRY_SECONDS then return end
    station.triedAt = now
    station.hooked = pcall(RegisterHook, STATION_OPEN, function(_, inventoryParam)
        local inventory = try(function() return inventoryParam:get() end)
        local owner = valid(inventory) and try(function() return inventory:GetOwner() end)
        if valid(owner) and not PLAYER_OWNERS[MiseryUI.className(owner)] then station.opened = true end
    end)
end

local function containerOpen()
    if station.opened then return true end
    for _, class in ipairs(STATION_PANELS) do
        for _, widget in ipairs(FindAllOf(class) or {}) do
            local name = valid(widget) and (try(function() return widget:GetFullName() end) or "") or ""
            if not name:find("Default__", 1, true) and try(function() return widget:IsVisible() end) == true then return true end
        end
    end
    for _, class in ipairs({ "BP_ContainerWindow_C", "BP_InventoryPanel_C" }) do
        for _, widget in ipairs(FindAllOf(class) or {}) do
            local name = valid(widget) and (try(function() return widget:GetFullName() end) or "") or ""
            if not name:find("Default__", 1, true) and try(function() return widget:IsVisible() end) == true then
                if class == "BP_ContainerWindow_C" then return true end
                local inventory = try(function() return widget.InventoryComponent end)
                local owner = valid(inventory) and try(function() return inventory:GetOwner() end)
                if valid(owner) and not PLAYER_OWNERS[MiseryUI.className(owner)] then return true end
            end
        end
    end
    return false
end

function Layout.screen()
    local now = os.clock()
    if cache.screen and now - cache.screenAt < SCREEN_SECONDS then return cache.screen end
    cache.screenAt = now
    local inventory = player()
    local pawn = inventory and try(function() return inventory.SGKCharacter end)
    local hud = inventory and try(function() return inventory.PlayerHUD end)
    local screen = { ready = valid(pawn) and valid(hud), hud = hud, pawn = pawn }
    if screen.ready then
        local gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        screen.paused = valid(gameplay) and try(function() return gameplay:IsGamePaused(pawn) end) == true
        screen.inventory = try(function() return inventory.InventoryOpen end) == true
        hookStation(now)
        if screen.inventory then
            if now - cache.containerAt >= CONTAINER_SECONDS then
                cache.containerAt, cache.container = now, containerOpen()
            end
            screen.container = cache.container == true
        else
            cache.container, station.opened = false, false
            screen.container = false
        end
        screen.fullscreen = next(claims) ~= nil
        screen.view = viewport(pawn)
    end
    cache.screen = screen
    return screen
end

function Layout.claim(id) claims[id] = true; cache.screen = nil end
function Layout.release(id) claims[id] = nil; cache.screen = nil end

function Layout.reserve(id, edge, share)
    if not EDGES[edge] or type(share) ~= "number" then return false end
    local current = reserves[id]
    if not current or current.edge ~= edge or math.abs(current.share - share) > 0.0005 then reserves[id] = { edge = edge, share = share } end
    return true
end

function Layout.unreserve(id) reserves[id] = nil end

function Layout.notify(text, color)
    local inventory = player()
    if not inventory or type(text) ~= "string" then return false end
    return pcall(function() inventory:ClientCreateNotification({ [NOTE.message] = FText(text), [NOTE.color] = color or NOTE_COLOR }) end)
end

local function allowed(entry, screen)
    if not screen.ready or screen.paused or screen.fullscreen then return false end
    local mode = entry.override or (entry.settings and entry.modeKey and entry.settings[entry.modeKey]) or "always"
    if mode == "off" then return false end
    if mode == "hud" then return not screen.inventory end
    if mode == "inventory" then return screen.inventory and not (entry.avoidContainers and screen.container) end
    return not (screen.inventory and entry.avoidContainers and screen.container)
end

local function setShown(entry, visible)
    if entry.shown == visible then return end
    entry.shown = visible
    pcall(function() entry.widget:SetVisibility(visible and PASS_THROUGH or COLLAPSED) end)
end

local function measure(entry)
    local height = try(function() return entry.widget:GetDesiredSize().Y end)
    if type(height) == "number" and height > 0 then entry.height = height end
    return entry.height or 0
end

local function cornerOf(slot)
    local anchors = slot:GetAnchors()
    local low, high = anchors.Minimum, anchors.Maximum
    if low.X ~= high.X or low.Y ~= high.Y then return nil end
    for edge, spec in pairs(EDGES) do
        if spec.anchor.X == low.X and spec.anchor.Y == low.Y then return edge end
    end
end

local function scanCorners(hud, now)
    local address = hud:GetAddress()
    if corners.hud == address and now - corners.at < SCAN_SECONDS then return end
    corners.hud, corners.at, corners.list = address, now, {}
    local own = {}
    for _, entry in pairs(panels) do
        if entry.widget and valid(entry.widget) then own[entry.widget:GetAddress()] = true end
    end
    local canvas = MiseryUI.treeRoot(hud)
    for _, child in ipairs(valid(canvas) and MiseryUI.children(canvas) or {}) do
        local slot = not own[child:GetAddress()] and try(function() return child.Slot end)
        local edge = valid(slot) and try(function() return cornerOf(slot) end)
        if edge then corners.list[#corners.list + 1] = { widget = child, slot = slot, edge = edge } end
    end
end

local HOLDERS = {
    NamedSlot = true, CanvasPanel = true, Overlay = true, VerticalBox = true, HorizontalBox = true, SizeBox = true, ScaleBox = true,
    WidgetSwitcher = true, UniformGridPanel = true, GridPanel = true, WrapBox = true, ScrollBox = true, InvalidationBox = true, SafeZone = true,
}
local DRAWN_DEPTH = 8

-- WHY: the game keeps an empty CheatMenuSlot over most of the left edge; counting holders that draw nothing
-- pushed every top left panel off the bottom of the screen.
local function drawn(widget, depth)
    if not valid(widget) or not SHOWN[widget:GetVisibility()] or widget:GetRenderOpacity() <= 0 then return false end
    if depth == 0 then return true end
    local nested = MiseryUI.treeRoot(widget)
    if nested then return drawn(nested, depth - 1) end
    if not HOLDERS[MiseryUI.className(widget)] then return true end
    for _, child in ipairs(MiseryUI.children(widget)) do
        if drawn(child, depth - 1) then return true end
    end
    return false
end

local function extent(occupant)
    local widget, slot = occupant.widget, occupant.slot
    if not SHOWN[widget:GetVisibility()] or not valid(widget:GetParent()) then return 0 end
    local offsets, alignment = slot:GetOffsets(), slot:GetAlignment()
    local height = slot:GetAutoSize() and widget:GetDesiredSize().Y or offsets.Bottom
    if EDGES[occupant.edge].top then return offsets.Top + (1 - alignment.Y) * height end
    return alignment.Y * height - offsets.Top
end

local function measureCorners(hud, used)
    scanCorners(hud, os.clock())
    local extents = {}
    for _, occupant in ipairs(corners.list) do
        local reach = used[occupant.edge] and valid(occupant.widget) and valid(occupant.slot) and try(extent, occupant)
        if type(reach) == "number" and reach > (extents[occupant.edge] or 0) and try(drawn, occupant.widget, DRAWN_DEPTH) then
            extents[occupant.edge] = reach
        end
    end
    corners.extents = extents
    return extents
end

function Layout.refresh()
    local screen = Layout.screen()
    local view = screen.view
    local stacks = {}
    for key, entry in pairs(panels) do
        if entry.widget and not valid(entry.widget) then entry.widget, entry.slot, entry.hud = nil, nil, nil end
        if entry.widget then
            local visible = entry.content and allowed(entry, screen)
            entry.visibleNow = visible
            setShown(entry, visible)
            if visible then
                stacks[entry.edge] = stacks[entry.edge] or {}
                table.insert(stacks[entry.edge], entry)
            end
        else
            entry.visibleNow = false
        end
        entry.key = entry.key or key
    end
    if not view or next(stacks) == nil then return end
    local margin, gap = view.height * MARGIN_SHARE, view.height * GAP_SHARE
    local occupied = valid(screen.hud) and measureCorners(screen.hud, stacks) or {}
    for edge, list in pairs(stacks) do
        table.sort(list, function(a, b)
            if a.order ~= b.order then return a.order < b.order end
            return a.key < b.key
        end)
        local spec = EDGES[edge]
        local offset = occupied[edge] and math.max(margin, occupied[edge] + gap) or margin
        for _, reserve in pairs(reserves) do
            if reserve.edge == edge then offset = math.max(offset, reserve.share * view.height + gap) end
        end
        for _, entry in ipairs(list) do
            local x = (spec.anchor.X == 1 and -1 or 1) * view.width * MARGIN_SHARE
            local y = spec.sign * offset
            if entry.x ~= x or entry.y ~= y then
                entry.x, entry.y = x, y
                pcall(function() entry.slot:SetPosition({ X = x, Y = y }) end)
            end
            offset = offset + measure(entry) + gap
        end
    end
end

local CONTAINER_CHECKS = { [1] = true, [3] = true, [8] = true }
local pulse = { open = nil, paused = nil, frames = 0, gameplay = nil, listeners = {} }

local function readOpen(inventory) return inventory.InventoryOpen end
local function readPaused(gameplay, inventory) return gameplay:IsGamePaused(inventory) end

function Layout.onScreen(run)
    local entry = { run = run }
    pulse.listeners[#pulse.listeners + 1] = entry
    return { remove = function()
        for index = #pulse.listeners, 1, -1 do
            if pulse.listeners[index] == entry then table.remove(pulse.listeners, index) end
        end
    end }
end

function Layout.tick()
    local inventory = player()
    local open, paused = false, false
    if inventory then
        if not valid(pulse.gameplay) then pulse.gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics") end
        open = try(readOpen, inventory) == true
        paused = valid(pulse.gameplay) and try(readPaused, pulse.gameplay, inventory) == true
    end
    local changed = open ~= pulse.open or paused ~= pulse.paused
    pulse.frames = changed and 0 or pulse.frames + 1
    if not changed and not (open and CONTAINER_CHECKS[pulse.frames]) then return end
    local before = cache.screen and cache.screen.container
    pulse.open, pulse.paused = open, paused
    cache.screenAt, cache.containerAt = -100, -100
    Layout.refresh()
    if not changed and cache.screen.container == before then return end
    for _, entry in ipairs({ table.unpack(pulse.listeners) }) do entry.run(Layout.screen()) end
end

local function attach(entry, hud, widget)
    local canvas = MiseryUI.treeRoot(hud)
    if not valid(canvas) or not valid(widget) then return false end
    if entry.widget and entry.widget ~= widget and valid(entry.widget) then pcall(function() entry.widget:RemoveFromParent() end) end
    local slot = try(function() return canvas:AddChildToCanvas(widget) end)
    if not valid(slot) then return false end
    local spec = EDGES[entry.edge]
    pcall(function()
        slot:SetAnchors({ Minimum = spec.anchor, Maximum = spec.anchor })
        slot:SetAlignment(spec.align)
        slot:SetAutoSize(true)
    end)
    entry.widget, entry.slot, entry.hud, entry.shown, entry.x, entry.y = widget, slot, hud:GetAddress(), nil, nil, nil
    corners.at = -100
    return true
end

function Layout.panel(spec)
    assert(type(spec) == "table" and type(spec.id) == "string", "Hub.layout.panel needs an id")
    local entry = {
        key = spec.id, edge = EDGES[spec.edge] and spec.edge or "right", order = tonumber(spec.order) or 50,
        settings = spec.settings, modeKey = spec.modeKey, avoidContainers = spec.avoidContainers == true, content = false,
    }
    panels[spec.id] = entry
    local handle = {}
    function handle.attach(hud, widget)
        if entry.widget and valid(entry.widget) and entry.widget == widget and entry.hud == hud:GetAddress() then return true end
        return attach(entry, hud, widget)
    end
    function handle.attached(hud)
        return entry.widget ~= nil and valid(entry.widget) and entry.hud == hud:GetAddress()
    end
    function handle.show(hasContent)
        local wanted = hasContent == true
        if entry.content ~= wanted then
            entry.content = wanted
            Layout.refresh()
        end
        return entry.visibleNow == true
    end
    function handle.visible() return entry.visibleNow == true end
    function handle.allowed() return allowed(entry, Layout.screen()) end
    function handle.detach()
        if entry.widget and valid(entry.widget) then pcall(function() entry.widget:RemoveFromParent() end) end
        entry.widget, entry.slot, entry.hud = nil, nil, nil
    end
    function handle.remove()
        handle.detach()
        panels[spec.id] = nil
    end
    function handle.cycle()
        local values = spec.cycle or {}
        if #values == 0 or not entry.settings or not entry.modeKey then return nil end
        local current = entry.override or entry.settings[entry.modeKey]
        local index = 0
        for position, value in ipairs(values) do if value == current then index = position end end
        local nextValue = values[index % #values + 1]
        entry.override = nextValue
        entry.settings.set(entry.modeKey, nextValue)
        local label = spec.labels and spec.labels[nextValue] or nextValue
        Layout.notify((spec.title or spec.id) .. ": " .. label)
        Layout.refresh()
        return nextValue
    end
    if entry.settings and spec.toggleKey then entry.settings.onPress(spec.toggleKey, function() handle.cycle() end) end
    if entry.settings and entry.settings.onChange then
        entry.settings.onChange(function(changed)
            for _, key in ipairs(changed) do if key == entry.modeKey then entry.override = nil end end
        end)
    end
    return handle
end

function Layout.debug()
    local list = {}
    for key, entry in pairs(panels) do
        list[#list + 1] = { id = key, edge = entry.edge, content = entry.content, visible = entry.visibleNow == true, y = entry.y }
    end
    local screen = cache.screen or {}
    return {
        panels = list, claims = claims, reserves = reserves, corners = corners.extents, screen = { inventory = screen.inventory, container = screen.container, paused = screen.paused, fullscreen = screen.fullscreen },
    }
end

return Layout

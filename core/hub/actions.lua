local MiseryUI = require("MiseryUI")

local Actions = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local POPULATE = "/Game/SurvivalGameKitV2/Blueprints/Widgets/BP_ItemOptionsMenu.BP_ItemOptionsMenu_C:PopulateMenu"
local HOOK_RETRY_SECONDS, VISIBLE = 2, 0
local KEY = {
    occupied = "Occupied_7_0F396F8C4E8A3B8E24C3BF9D4E366AAC",
    root = "RootIndex_4_31C49987405FF01267287D9E3381FC5E",
    item = "Item_10_95D912F14C7740665FD844AF7EA87327",
    id = "ID_2_84C2CB8945979246059C568DCD463423",
    inventory = "Inventory_13_75D853E34C33E03489A41A94465989CA",
}

local entries = {}
local state = { hooked = false, triedAt = -100, menu = nil, box = nil, selection = nil, added = {}, edges = {} }

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

local function selectionOf(menu)
    local slot = try(function() return menu.SelectedItemSlot end)
    if not slot or try(function() return slot[KEY.occupied] end) ~= true then return nil end
    local inventory = try(function() return slot[KEY.inventory] end)
    local root = try(function() return slot[KEY.root] end)
    local id = try(function() return slot[KEY.item][KEY.id]:ToString() end)
    if not valid(inventory) or type(root) ~= "number" or not id or id == "None" or id == "" then return nil end
    return { id = id, inventory = inventory, root = root }
end

local function forget()
    state.menu, state.box, state.selection, state.added, state.edges = nil, nil, nil, {}, {}
end

local function removeAdded(filter)
    local kept = {}
    for _, added in ipairs(state.added) do
        if filter == nil or filter(added) then
            if valid(added.widget) then pcall(function() added.widget:RemoveFromParent() end) end
        else
            kept[#kept + 1] = added
        end
    end
    state.added = kept
end

local function attached(box)
    if #state.added == 0 then return false end
    for _, added in ipairs(state.added) do
        local parent = valid(added.widget) and try(function() return added.widget:GetParent() end)
        if not valid(parent) or parent:GetAddress() ~= box:GetAddress() then return false end
    end
    return true
end

local function slotTemplate(menu, box)
    local last
    for _, child in ipairs(MiseryUI.children(box)) do
        if MiseryUI.className(child) == "BP_ItemMenuButton_C" then last = child end
    end
    if last then return last end
    local split = try(function() return menu.SplitButton end)
    if valid(split) then return split end
end

local function decorate(menu)
    if #entries == 0 or not valid(menu) then return end
    local box = try(function() return menu.ActionsVerticalBox end)
    local template = try(function() return menu.DropButton end)
    if not valid(box) or not valid(template) then return end
    if valid(state.menu) and state.menu:GetAddress() == menu:GetAddress() and attached(box) then return end
    removeAdded()
    forget()
    local selection = selectionOf(menu)
    if not selection then return end
    state.menu, state.box, state.selection = menu, box, selection
    local spacing = slotTemplate(menu, box)
    for _, entry in ipairs(entries) do
        local ok, shown = pcall(entry.when, selection.id, selection.inventory, selection.root)
        if not ok then log("action " .. entry.key .. " check failed: " .. tostring(shown)) end
        if ok and shown == true then
            local widget, map = MiseryUI.clone(template, menu)
            if valid(widget) then
                MiseryUI.setText(map.TextBlock, entry.label)
                pcall(function() widget:SetVisibility(VISIBLE) end)
                local slot = try(function() return box:AddChildToVerticalBox(widget) end)
                if spacing then MiseryUI.copySlot(slot, spacing) end
                state.added[#state.added + 1] = { entry = entry, widget = widget }
            end
        end
    end
end

local function menuOpen()
    if not valid(state.menu) then return false end
    local anchor = try(function() return state.menu.MenuSlot.ItemMenuAnchor end)
    return valid(anchor) and try(function() return anchor:IsOpen() end) == true
end

local function close(menu)
    local slot = try(function() return menu.MenuSlot end)
    local selected = try(function() return menu.SelectedItemSlot end)
    if valid(slot) and selected then pcall(function() slot:ToggleOptionsMenu(false, selected) end) end
end

local function fire(added)
    local selection, menu = state.selection, state.menu
    removeAdded()
    forget()
    close(menu)
    local ok, problem = pcall(added.entry.run, selection.id, selection.inventory, selection.root)
    if not ok then log("action " .. added.entry.key .. " failed: " .. tostring(problem)) end
end

local function hook()
    if state.hooked or #entries == 0 then return end
    local now = os.clock()
    if now - state.triedAt < HOOK_RETRY_SECONDS then return end
    state.triedAt = now
    state.hooked = pcall(function()
        RegisterHook(POPULATE, function(context)
            local menu = context:get()
            local ok, problem = pcall(decorate, menu)
            if not ok then log("item menu entries failed: " .. tostring(problem)) end
        end)
    end)
end

function Actions.poll()
    hook()
    if not state.menu then return end
    if not menuOpen() then
        forget()
        return
    end
    for _, added in ipairs(state.added) do
        local down = valid(added.widget) and try(function() return added.widget:IsPressed() end) == true
        local edge = down and not state.edges[added.entry.key]
        state.edges[added.entry.key] = down
        if edge then
            fire(added)
            return
        end
    end
end

function Actions.item(owner, spec)
    assert(type(spec) == "table" and type(spec.id) == "string", "Hub.actions.item needs an id")
    assert(type(spec.label) == "string" and type(spec.run) == "function", "Hub.actions.item needs a label and run")
    local entry = {
        key = owner .. ":" .. spec.id, label = spec.label, run = spec.run,
        when = type(spec.when) == "function" and spec.when or function() return true end,
    }
    Actions.remove(entry.key)
    entries[#entries + 1] = entry
    hook()
    local handle = {}
    function handle.remove() Actions.remove(entry.key) end
    function handle.press()
        if not menuOpen() then return false end
        for _, added in ipairs(state.added) do
            if added.entry.key == entry.key then
                fire(added)
                return true
            end
        end
        return false
    end
    return handle
end

function Actions.remove(key)
    for index = #entries, 1, -1 do
        if entries[index].key == key then table.remove(entries, index) end
    end
    removeAdded(function(added) return added.entry.key == key end)
end

function Actions.debug()
    local list, shown = {}, {}
    for _, entry in ipairs(entries) do list[#list + 1] = entry.key end
    for _, added in ipairs(state.added) do shown[#shown + 1] = added.entry.key end
    return { actions = list, hooked = state.hooked, open = menuOpen(), shown = shown, item = state.selection and state.selection.id }
end

LoopInGameThreadAfterFrames(1, function() pcall(Actions.poll) end)

return Actions

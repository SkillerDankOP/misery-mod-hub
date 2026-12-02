local MiseryUI = require("MiseryUI")

local World = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local SLOT_NAME, MISS_SECONDS = 24, 1
local cache = {}

local function isInstance(object)
    return valid(object) and not (try(function() return object:GetFullName() end) or "Default__"):find("Default__", 1, true)
end

local function static(name, path)
    if not valid(cache[name]) then cache[name] = StaticFindObject(path) end
    return valid(cache[name]) and cache[name] or nil
end

function World.player()
    if valid(cache.player) then return cache.player end
    if os.clock() - (cache.missedAt or -100) < MISS_SECONDS then return nil end
    cache.missedAt = os.clock()
    for _, inventory in ipairs(FindAllOf("BP_PlayerInventory_C") or {}) do
        local owner = isInstance(inventory) and try(function() return inventory:GetOwner() end)
        if valid(owner) and try(function() return owner:IsLocalController() end) == true then
            cache.player = inventory
            return inventory
        end
    end
end

function World.client(context)
    local system = static("kismet", "/Script/Engine.Default__KismetSystemLibrary")
    return system ~= nil and try(function() return system:IsServer(context) end) == false
end

local function hash(text)
    local value = 5381
    for index = 1, #text do value = (value * 33 + text:byte(index)) & 0xffffffff end
    return string.format("%08x", value)
end

function World.coopSlot(context)
    local gameplay = static("gameplay", "/Script/Engine.Default__GameplayStatics")
    local state = gameplay and try(function() return gameplay:GetGameState(context) end)
    if not valid(state) then return nil end
    local players = try(function() return state.PlayerArray end)
    local host, lowest
    for index = 1, (players and #players or 0) do
        local player = try(function() return players[index] end)
        local id = valid(player) and try(function() return player.PlayerId end)
        if type(id) == "number" and (not lowest or id < lowest) then host, lowest = player, id end
    end
    local name = host and try(function() return host:GetPlayerName():ToString() end)
    if not name or name == "" then return nil end
    local clean = name:gsub("[^%w_%-]", ""):sub(1, SLOT_NAME)
    return "coop_" .. (clean ~= "" and clean .. "_" or "") .. hash(name)
end

return World

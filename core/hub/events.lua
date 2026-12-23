local Logbook = require("logbook")
local MiseryUI = require("MiseryUI")
local World = require("world")

local Events = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local POLL_MS, SETTLE_SECONDS, HOOK_RETRY_SECONDS, DAY_JUMP_LIMIT = 1000, 10, 2, 30
local DAYS_PER_MONTH, YEAR = 30, 360
local INVENTORY = "/Game/SurvivalGameKitV2/Components/BP_PlayerInventory.BP_PlayerInventory_C"
local HOOK_PATHS = {
    death = "/Game/SurvivalGameKitV2/Blueprints/Characters/BP_SGKMasterCharacter.BP_SGKMasterCharacter_C:OnDied",
    save = "/Game/SurvivalGameKitV2/Blueprints/Saving/BP_SaveSystem.BP_SaveSystem_C:SaveGame",
    stat = INVENTORY .. ":AddStat",
}
local NAMES = { "load", "respawn", "death", "save", "day", "emission", "stat", "zone", "emissionNear" }
local NEAR_SECONDS = 120

local handlers, hooks = {}, {}
for _, name in ipairs(NAMES) do handlers[name] = {} end
local world = { key = nil, slot = nil, serial = 0, loads = 0, load = nil, loadedAt = -100, lastDay = nil, lastEmissions = nil }
local rawPrint = rawget(_G, "MiseryHubPrint") or print

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local instance = World.instance

local function call(entry, payload)
    if not entry.live then return end
    local ok, problem = pcall(entry.run, copy(payload))
    if not ok and not entry.reported then
        entry.reported = true
        rawPrint("[" .. entry.owner .. "] " .. entry.name .. " event handler failed: " .. tostring(problem) .. "\n")
    end
end

local function emit(name, payload)
    local list = handlers[name]
    if #list == 0 then return end
    for _, entry in ipairs({ table.unpack(list) }) do call(entry, payload) end
end

local function settling(now) return now - world.loadedAt < SETTLE_SECONDS end

local function playerPawn()
    local player = World.player()
    return player, player and try(function() return player.SGKCharacter end)
end

local function onDeath(context)
    local character = try(function() return context:get() end)
    local _, pawn = playerPawn()
    if not valid(character) or not valid(pawn) or character:GetAddress() ~= pawn:GetAddress() then return end
    world.died = true
    local here = try(function() return character:K2_GetActorLocation() end)
    emit("death", { slot = world.slot, location = here and { X = here.X, Y = here.Y, Z = here.Z } or nil })
end

local function onSave(_, slotParam)
    local slot = try(function() return slotParam:get():ToString() end)
    if not slot or slot == "" then return end
    emit("save", { slot = slot })
end

local function onStat(context, nameParam, amountParam)
    local self = try(function() return context:get() end)
    local player = World.player()
    if not valid(self) or not player or self:GetAddress() ~= player:GetAddress() then return end
    local name = try(function() return nameParam:get():ToString() end)
    if not name then return end
    emit("stat", { slot = world.slot, name = name, amount = tonumber(try(function() return amountParam:get() end)) or 1 })
end

local HOOK_HANDLERS = { death = onDeath, save = onSave, stat = onStat }

local function attach(name, now)
    local hook = hooks[name]
    if not hook then
        hook = { done = false, triedAt = -100 }
        hooks[name] = hook
    end
    if hook.done or now - hook.triedAt < HOOK_RETRY_SECONDS then return end
    hook.triedAt = now
    local ok, problem = pcall(RegisterHook, HOOK_PATHS[name], function(...)
        if not world.key then return end
        local done, failure = pcall(HOOK_HANDLERS[name], ...)
        if not done and not hook.failed then
            hook.failed = true
            log("events: " .. name .. " hook failed: " .. tostring(failure))
        end
    end)
    hook.done = ok
    if ok then
        log("events: hooked " .. name)
    elseif not hook.reported then
        hook.reported = true
        log("events: " .. name .. " hook unavailable, retrying: " .. tostring(problem))
    end
end

local function readWorld()
    local player, pawn = playerPawn()
    local hud = player and try(function() return player.PlayerHUD end)
    if not valid(pawn) or not valid(hud) then return nil end
    local client, slot = World.client(pawn), nil
    local level = try(function() return pawn:GetWorld():GetAddress() end) or 0
    if client then
        slot = World.coopSlot(pawn)
        if not slot then return nil end
    else
        local system = instance("BP_SaveSystem_C")
        if not system then return nil end
        if try(function() return system.FirstLoadDone end) ~= true then
            -- WHY: FirstLoadDone stays false in a new game until its save is loaded, and its first save turns
            -- LoadSaveGame on; the same pawn, or the next one after a death, still belongs to that game.
            local game = instance("BP_SGKGameInstance_C")
            local fresh = game and try(function() return game.LoadSaveGame end) == false
            local known = world.level == level and (world.died == true or world.pawn == pawn:GetAddress())
            if not (fresh or known) or try(function() return system.Loading end) ~= false then return nil end
        end
        slot = try(function() return system.SlotName:ToString() end)
        slot = (slot and slot ~= "") and slot or "default"
    end
    return pawn:GetAddress() .. ":" .. slot, slot, level, client, pawn:GetAddress()
end

local function deliverLoads()
    for _, entry in ipairs({ table.unpack(handlers.load) }) do
        if entry.seen ~= world.serial then
            entry.seen = world.serial
            call(entry, world.load)
        end
    end
end

local function calendarDay()
    local weather = instance("BP_MultiplayerDynamicWeatherManager_C")
    if not weather then return nil end
    local day = try(function() return weather["Current Day"] end)
    local month = try(function() return weather["Current Month"] end)
    if type(day) ~= "number" or type(month) ~= "number" then return nil end
    return (month - 1) * DAYS_PER_MONTH + day
end

local function stepDay(now)
    if #handlers.day == 0 then
        world.lastDay = nil
        return
    end
    local day = calendarDay()
    if not day then return end
    local last = world.lastDay
    world.lastDay = day
    if not last or settling(now) then return end
    local passed = day - last
    if passed < 0 then passed = passed + YEAR end
    if passed <= 0 or passed > DAY_JUMP_LIMIT then return end
    emit("day", { slot = world.slot, day = day, passed = passed })
end

local function stepEmission(now)
    if #handlers.emission == 0 then
        world.lastEmissions = nil
        return
    end
    local manager = instance("BP_GlobalManager_C")
    local count = manager and try(function() return manager.EmissionsCount end)
    if type(count) ~= "number" then return end
    local last = world.lastEmissions
    world.lastEmissions = count
    if last and count == last + 1 and not settling(now) then emit("emission", { slot = world.slot, count = count }) end
end

local function stepZone()
    if #handlers.zone == 0 then
        world.lastZone = nil
        return
    end
    local zone = World.zone()
    if not zone then return end
    local last = world.lastZone
    world.lastZone = zone
    if last and (last.kind ~= zone.kind or last.level ~= zone.level) then
        emit("zone", { slot = world.slot, zone = zone, from = last })
    end
end

local function stepNear()
    if #handlers.emissionNear == 0 then
        world.lastLeft = nil
        return
    end
    local state = World.state()
    local left, last = state and state.emission, world.lastLeft
    world.lastLeft = left
    if left and last and last > NEAR_SECONDS and left <= NEAR_SECONDS then emit("emissionNear", { slot = world.slot, left = left }) end
end

function Events.poll()
    local now = os.clock()
    local key, slot, level, client, pawn = readWorld()
    if not key then
        if world.key then
            world.key = nil
            World.forget()
        end
        return
    end
    local respawned = false
    if world.key ~= key then
        -- WHY: reloading the same save in game also swaps the pawn in the same world; only a death before the
        -- swap makes it a respawn, so the death hook stays attached even when no mod listens for deaths.
        respawned = world.died == true and world.slot == slot and world.level == level
        world.died = false
        world.key, world.slot, world.level, world.pawn, world.loadedAt = key, slot, level, pawn, now
        if not respawned then
            world.loads = world.loads + 1
            world.serial = world.serial + 1
            world.load = { slot = slot, first = world.loads == 1, client = client }
            world.lastDay, world.lastEmissions, world.lastZone, world.lastLeft = nil, nil, nil, nil
        end
    end
    for name in pairs(HOOK_PATHS) do
        if name == "death" or #handlers[name] > 0 then attach(name, now) end
    end
    deliverLoads()
    if respawned then emit("respawn", { slot = slot }) end
    stepDay(now)
    stepEmission(now)
    stepZone()
    stepNear()
end

function Events.on(owner, name, fn)
    assert(handlers[name], "Hub.events.on: unknown event " .. tostring(name))
    assert(type(fn) == "function", "Hub.events.on needs a function")
    local list = handlers[name]
    local entry = { owner = owner, name = name, run = Logbook.guard(owner, fn), live = true }
    list[#list + 1] = entry
    local handle = {}
    function handle.off()
        if not entry.live then return end
        entry.live = false
        for index = #list, 1, -1 do
            if list[index] == entry then table.remove(list, index) end
        end
    end
    return handle
end

function Events.slot() return world.key and world.slot or nil end

function Events.debug()
    local counts, hooked = {}, {}
    for _, name in ipairs(NAMES) do counts[name] = #handlers[name] end
    for name, hook in pairs(hooks) do hooked[name] = hook.done end
    return {
        loaded = world.key ~= nil, slot = world.slot, loads = world.loads, settling = world.key ~= nil and settling(os.clock()),
        handlers = counts, hooks = hooked, day = world.lastDay, emissions = world.lastEmissions,
    }
end

LoopInGameThreadWithDelay(POLL_MS, function()
    local ok, problem = pcall(Events.poll)
    if not ok and not world.reported then
        world.reported = true
        log("events poll failed: " .. tostring(problem))
    end
end)

return Events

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

local actors = {}

function World.instance(name)
    if valid(actors[name]) then return actors[name] end
    for _, candidate in ipairs(FindAllOf(name) or {}) do
        if isInstance(candidate) then
            actors[name] = candidate
            return candidate
        end
    end
end

function World.forget() actors = {} end

local WEATHER = { [0] = "sunny", [1] = "cloudy", [2] = "rainy", [3] = "thunder" }
local SUNRISE, SUNSET, MONTH_DAYS, STATE_SECONDS = 600, 1800, 30, 0.5
local sampled = { at = -100, state = nil }

local function readState()
    local weather = World.instance("BP_MultiplayerDynamicWeatherManager_C")
    local time = weather and try(function() return weather["Current Time"] end)
    if type(time) ~= "number" then return nil end
    time = time % 2400
    local minutes = math.floor(time * 0.6)
    local state = { time = time, clock = string.format("%02d:%02d", minutes // 60, minutes % 60), night = time < SUNRISE or time >= SUNSET }
    local day, month = try(function() return weather["Current Day"] end), try(function() return weather["Current Month"] end)
    if type(day) == "number" and type(month) == "number" then state.day = (month - 1) * MONTH_DAYS + day end
    state.weather = WEATHER[try(function() return weather["Actual Weather"] end)]
    state.rain = tonumber(try(function() return weather["Rain phase"] end)) or 0
    local manager = World.instance("BP_GlobalManager_C")
    if manager and try(function() return manager["FreezeTimer?"] end) ~= true then
        local left = try(function() return manager.TimeUntilEmmision end)
        if type(left) == "number" and left > 0 then state.emission = left end
    end
    return state
end

function World.state()
    if not World.player() then return nil end
    local now = os.clock()
    if now - sampled.at >= STATE_SECONDS then sampled.at, sampled.state = now, readState() end
    if not sampled.state then return nil end
    local result = {}
    for key, value in pairs(sampled.state) do result[key] = value end
    return result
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

local ZONE_TRACE_DEPTH, ZONE_BOX_SECONDS, FALLBACK_HALF = 600, 5, 90
local GENERATED, HUB_LEVEL, TERRAIN = "/WorldGeneration/", "L_SafeHub", "L_MainTerrain"
local NO_COLOR = { R = 0, G = 0, B = 0, A = 0 }
local zoneCache = { boxes = nil, boxesAt = -100 }

local function levelUnder(pawn, here)
    local kismet = static("kismet", "/Script/Engine.Default__KismetSystemLibrary")
    if not kismet then return nil, nil end
    local hit = {}
    local ok = pcall(function()
        kismet:LineTraceSingle(pawn, here, { X = here.X, Y = here.Y, Z = here.Z - ZONE_TRACE_DEPTH }, 0, false, { pawn }, 0, hit, true, NO_COLOR, NO_COLOR, 0)
    end)
    if not ok or not hit.bBlockingHit then return nil, nil end
    local component = try(function() return hit.Component:get() end)
    local owner = valid(component) and try(function() return component:GetOwner() end)
    local name = valid(owner) and try(function() return owner:GetFullName() end) or nil
    if not name then return nil, nil end
    return name:match("%.(L_[%w_]+):"), name
end

local function buildZones(now)
    if zoneCache.boxes and now - zoneCache.boxesAt < ZONE_BOX_SECONDS then return zoneCache.boxes end
    local list = {}
    for _, actor in ipairs(FindAllOf("BP_BuildZone_C") or {}) do
        local box = isInstance(actor) and try(function() return actor.BuildZone end)
        local extent = valid(box) and try(function() return box:GetScaledBoxExtent() end)
        local spot = valid(actor) and try(function() return actor:K2_GetActorLocation() end)
        if type(spot) == "table" and type(extent) == "table" and type(extent.X) == "number" and type(spot.X) == "number" then
            list[#list + 1] = { X = spot.X, Y = spot.Y, Z = spot.Z, EX = extent.X, EY = extent.Y, EZ = extent.Z }
        end
    end
    zoneCache.boxes, zoneCache.boxesAt = list, now
    return list
end

-- WHY: the game marks the safe hub by its streamed level L_SafeHub and the base by its BP_BuildZone_C boxes;
-- reading those beats any radius around a door, which went stale as soon as a base grew past it.
local function readZone(pawn, here)
    local level, name = levelUnder(pawn, here)
    local zone = { kind = "wild", hub = false, trader = false, base = false, safe = false, level = level }
    if level == HUB_LEVEL then
        zone.kind, zone.hub, zone.trader, zone.safe = "hub", true, true, true
        return zone
    end
    local capsule = try(function() return pawn.CapsuleComponent end)
    local half = valid(capsule) and tonumber(try(function() return capsule:GetScaledCapsuleHalfHeight() end)) or FALLBACK_HALF
    local feet = here.Z - (half or FALLBACK_HALF)
    for _, box in ipairs(buildZones(os.clock())) do
        if math.abs(here.X - box.X) <= box.EX and math.abs(here.Y - box.Y) <= box.EY and feet >= box.Z - box.EZ and feet <= box.Z + box.EZ then
            zone.kind, zone.base, zone.safe = "base", true, true
            return zone
        end
    end
    if level and level ~= TERRAIN and name and name:find(GENERATED, 1, true) then zone.kind = "zone" end
    return zone
end

local ZONE_SECONDS, ZONE_HOLD_SECONDS, ZONE_GAP_SECONDS, ZONE_JUMP = 0.5, 1, 3, 3000
local steady = { zone = nil, at = -100, pawn = nil, here = nil, pending = nil, pendingAt = 0 }

local function sameZone(a, b) return a.kind == b.kind and a.level == b.level end

local function snapshot(zone)
    local result = {}
    for key, value in pairs(zone) do result[key] = value end
    return result
end

local function settle(zone, now, moved)
    local continuous = steady.zone and not moved and now - steady.at <= ZONE_GAP_SECONDS
    if not continuous or sameZone(zone, steady.zone) then
        steady.zone, steady.pending = zone, nil
    elseif not steady.pending or not sameZone(zone, steady.pending) then
        steady.pending, steady.pendingAt = zone, now
    elseif now - steady.pendingAt >= ZONE_HOLD_SECONDS then
        steady.zone, steady.pending = zone, nil
    end
end

function World.zone()
    local player = World.player()
    local pawn = player and try(function() return player.SGKCharacter end)
    if not valid(pawn) then
        steady.zone = nil
        return nil
    end
    local now, address = os.clock(), pawn:GetAddress()
    if steady.zone and steady.pawn == address and now - steady.at < ZONE_SECONDS then return snapshot(steady.zone) end
    local here = try(function() return pawn:K2_GetActorLocation() end)
    if type(here) ~= "table" or type(here.X) ~= "number" then return nil end
    local last = steady.here
    local moved = steady.pawn ~= address or not last or (here.X - last.X) ^ 2 + (here.Y - last.Y) ^ 2 + (here.Z - last.Z) ^ 2 > ZONE_JUMP ^ 2
    settle(readZone(pawn, here), now, moved)
    steady.at, steady.pawn, steady.here = now, address, { X = here.X, Y = here.Y, Z = here.Z }
    return snapshot(steady.zone)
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

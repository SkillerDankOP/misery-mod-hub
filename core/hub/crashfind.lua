local Settings = require("settings")
local Loader = require("loader")

local CrashFind = {}

local FILE = "hub.crashfind.txt"
local SESSION = tostring(os.time())
local LISTS = { "original", "suspects", "innocent", "testing", "crashes" }

local state, reports = nil, nil

local function split(text, pattern)
    local list = {}
    for item in (text or ""):gmatch(pattern) do list[#list + 1] = item end
    return list
end

local function read()
    local text = Settings.readStored(Settings.dataPath(FILE))
    if not text then return nil end
    local loaded = { round = 0 }
    for key, value in text:gmatch("([%w_]+)=([^\r\n]*)") do loaded[key] = value end
    local untested = not loaded.phase and loaded.step ~= "test"
    if not loaded.step or untested then return nil end
    for _, key in ipairs(LISTS) do loaded[key] = split(loaded[key], key == "crashes" and "[^|]+" or "[^,]+") end
    loaded.round = tonumber(loaded.round) or 0
    loaded.confirmed = loaded.confirmed == "1"
    return loaded
end

local function write()
    local lines = {}
    for _, key in ipairs({ "step", "phase", "round", "session", "result" }) do
        if state[key] ~= nil then lines[#lines + 1] = key .. "=" .. tostring(state[key]) end
    end
    lines[#lines + 1] = "confirmed=" .. (state.confirmed and "1" or "0")
    for _, key in ipairs(LISTS) do
        lines[#lines + 1] = key .. "=" .. table.concat(state[key] or {}, key == "crashes" and "|" or ",")
    end
    return Settings.writeFile(Settings.dataPath(FILE), table.concat(lines, "\n") .. "\n")
end

local function current()
    if state == nil then state = read() or false end
    return state or nil
end

local function crashFolder()
    return Settings.store:match("^(.*\\)[^\\]*$") .. "Crashes"
end

function CrashFind.crashReports()
    if reports == nil then reports = Loader.subfolders(crashFolder()) end
    return reports
end

local function restore()
    for _, entry in ipairs(state.original) do
        local id, on = entry:match("^([%w_]+):([01])$")
        if id then Loader.setEnabled(id, on == "1") end
    end
end

local function dependenciesFirst(ids, only)
    local seen, list = {}, {}
    local function visit(id)
        if seen[id] or id == Loader.hubId or (only and not only[id]) then return end
        seen[id] = true
        local record = Loader.get(id)
        for _, needed in ipairs(record and record.manifest and record.manifest.requires or {}) do visit(needed) end
        list[#list + 1] = id
    end
    for _, id in ipairs(ids) do visit(id) end
    return list
end

local function apply()
    local on = {}
    for _, id in ipairs(state.phase == "alone" and {} or state.innocent) do on[id] = true end
    for _, id in ipairs(state.testing) do on[id] = true end
    for _, entry in ipairs(state.original) do
        local id, was = entry:match("^([%w_]+):([01])$")
        if id and was == "1" then Loader.setEnabled(id, on[id] == true) end
    end
end

local function finish(step, result)
    state.step, state.result, state.testing = step, result, {}
    restore()
    return write()
end

local function test(phase, testing)
    state.step, state.phase, state.testing = "test", phase, testing
    state.round, state.session = state.round + 1, SESSION
    state.crashes = CrashFind.crashReports()
    apply()
    return write()
end

-- WHY: halving alone names a mod for any crash, even one no mod causes, so a round with every mod off comes first
-- and a round with only the suspect on comes last. Dependencies come first in suspects, so a half never lacks one.
local function advance()
    local suspects = state.suspects
    if #suspects == 0 then return finish("clean") end
    if #suspects == 1 then return test("alone", dependenciesFirst(suspects)) end
    local testing = {}
    for index = 1, math.ceil(#suspects / 2) do testing[index] = suspects[index] end
    return test("half", testing)
end

function CrashFind.controllable()
    local list = {}
    for _, record in ipairs(Loader.list()) do
        if record.status ~= "external" and Loader.isEnabled(record.id) then list[#list + 1] = record.id end
    end
    return list
end

function CrashFind.state()
    return current()
end

function CrashFind.active()
    local found = current()
    return found ~= nil and found.step == "test"
end

function CrashFind.restarted()
    local found = current()
    return found ~= nil and found.step == "test" and found.session ~= SESSION
end

function CrashFind.start()
    if CrashFind.active() then return false, "already running" end
    local ids = CrashFind.controllable()
    if #ids == 0 then return false, "no mods are on" end
    local original = {}
    for _, record in ipairs(Loader.list()) do
        if record.status ~= "external" then original[#original + 1] = record.id .. ":" .. (Loader.isEnabled(record.id) and "1" or "0") end
    end
    local on = {}
    for _, id in ipairs(ids) do on[id] = true end
    state = { round = 0, original = original, suspects = dependenciesFirst(ids, on), innocent = {}, testing = {}, crashes = {}, confirmed = false }
    return test("none", {})
end

function CrashFind.answer(crashed)
    if not CrashFind.restarted() then return false, "restart the game first" end
    if not state.phase then
        local ids, on = {}, {}
        for _, entry in ipairs(state.original) do
            local id = entry:match("^([%w_]+):1$")
            if id then ids[#ids + 1], on[id] = id, true end
        end
        state.suspects, state.innocent, state.confirmed = dependenciesFirst(ids, on), {}, false
        return test("none", {})
    end
    if state.phase == "none" then
        if crashed then return finish("outside") end
        return advance()
    end
    if state.phase == "alone" then
        if crashed then return finish("found", state.suspects[1]) end
        if state.confirmed then return finish("unclear", state.suspects[1]) end
        return finish("clean")
    end
    if crashed then
        state.suspects, state.confirmed = state.testing, true
    else
        local tested = {}
        for _, id in ipairs(state.testing) do
            tested[id] = true
            state.innocent[#state.innocent + 1] = id
        end
        local rest = {}
        for _, id in ipairs(state.suspects) do
            if not tested[id] then rest[#rest + 1] = id end
        end
        state.suspects = rest
    end
    return advance()
end

function CrashFind.cancel()
    local found = current()
    if not found then return false end
    if found.step == "test" then restore() end
    state = false
    os.remove(Settings.dataPath(FILE))
    return true
end

function CrashFind.newReports()
    local found = current()
    if not found or found.step ~= "test" then return 0 end
    local known = {}
    for _, name in ipairs(found.crashes) do known[name] = true end
    local count = 0
    for _, name in ipairs(CrashFind.crashReports()) do
        if not known[name] then count = count + 1 end
    end
    return count
end

return CrashFind

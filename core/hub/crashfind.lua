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
    if not loaded.step then return nil end
    for _, key in ipairs(LISTS) do loaded[key] = split(loaded[key], key == "crashes" and "[^|]+" or "[^,]+") end
    loaded.round = tonumber(loaded.round) or 0
    loaded.confirmed = loaded.confirmed == "1"
    return loaded
end

local function write()
    local lines = {}
    for _, key in ipairs({ "step", "round", "session", "result" }) do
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

local function apply()
    local on = {}
    for _, id in ipairs(state.innocent) do on[id] = true end
    for _, id in ipairs(state.testing) do on[id] = true end
    for _, entry in ipairs(state.original) do
        local id, was = entry:match("^([%w_]+):([01])$")
        if id and was == "1" then Loader.setEnabled(id, on[id] == true) end
    end
end

local function advance()
    local suspects = state.suspects
    if #suspects == 0 then
        state.step, state.testing = "clean", {}
        restore()
        return write()
    end
    if #suspects == 1 and state.confirmed then
        state.step, state.result, state.testing = "found", suspects[1], {}
        restore()
        return write()
    end
    local half = math.ceil(#suspects / 2)
    state.testing = {}
    for index = 1, half do state.testing[index] = suspects[index] end
    state.step, state.round, state.session = "test", state.round + 1, SESSION
    state.crashes = CrashFind.crashReports()
    apply()
    return write()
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
    state = { round = 0, original = original, suspects = ids, innocent = {}, testing = {}, crashes = {}, confirmed = false }
    return advance()
end

function CrashFind.answer(crashed)
    if not CrashFind.restarted() then return false, "restart the game first" end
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
        state.suspects, state.confirmed = rest, false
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

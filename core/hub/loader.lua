local Settings = require("settings")
local Logbook = require("logbook")
local T = require("lang").hub

local Loader = { libraries = {}, manifest = "misery-mod.lua", hubId = "MiseryModHub", updates = {} }

local records, byId, disabled = {}, {}, nil
local DISABLED_FILE = "hub.disabled.txt"
local LOADING_FILE, STRIKES_FILE, STRIKE_LIMIT = "hub.loading.txt", "hub.crashes.txt", 2
local SAFE_MODE_TEXT = "switched off after crashing the game while loading twice in a row; turn it on to try again"

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

local strikes, safeOff = {}, {}

local function saveStrikes()
    local lines = {}
    for id, count in pairs(strikes) do lines[#lines + 1] = id .. "=" .. count end
    table.sort(lines)
    Settings.writeFile(Settings.dataPath(STRIKES_FILE), table.concat(lines, "\n") .. "\n")
end

function Loader.checkCrash()
    for line in (Settings.readFile(Settings.dataPath(STRIKES_FILE)) or ""):gmatch("[^\r\n]+") do
        local id, count = line:match("^([%w_]+)=(%d+)$")
        if id then strikes[id] = tonumber(count) end
        if id and strikes[id] >= STRIKE_LIMIT then safeOff[id] = true end
    end
    local crashed = (Settings.readFile(Settings.dataPath(LOADING_FILE)) or ""):match("^([%w_]+)")
    if not crashed then return end
    os.remove(Settings.dataPath(LOADING_FILE))
    strikes[crashed] = (strikes[crashed] or 0) + 1
    log(string.format("the last session ended while loading %s (%d of %d)", crashed, strikes[crashed], STRIKE_LIMIT))
    if strikes[crashed] >= STRIKE_LIMIT then
        safeOff[crashed] = true
        Loader.setEnabled(crashed, false)
        log(crashed .. " " .. SAFE_MODE_TEXT)
    end
    saveStrikes()
end

local function settleStrike(id)
    if strikes[id] then
        strikes[id] = nil
        saveStrikes()
    end
end

function Loader.readManifest(folder)
    local path = folder .. "\\" .. Loader.manifest
    local text = Settings.readFile(path)
    if not text then return nil end
    local chunk, why = load(text, "@" .. path, "t", {})
    if not chunk then return nil, why end
    local ok, manifest = pcall(chunk)
    if not ok then return nil, tostring(manifest) end
    if type(manifest) ~= "table" then return nil, "manifest must return a table" end
    if type(manifest.id) ~= "string" or not manifest.id:match("^[%w_]+$") then return nil, "manifest id must be alphanumeric" end
    manifest.name = tostring(manifest.name or manifest.id)
    manifest.version = tostring(manifest.version or "0")
    manifest.entry = tostring(manifest.entry or "main.lua")
    manifest.requires = type(manifest.requires) == "table" and manifest.requires or {}
    manifest.workshop = type(manifest.workshop) == "table" and manifest.workshop or {}
    if manifest.hub ~= nil then manifest.hub = tostring(manifest.hub) end
    return manifest
end

local function versionParts(text)
    local parts = {}
    for number in tostring(text):gmatch("%d+") do parts[#parts + 1] = tonumber(number) end
    return parts
end

function Loader.older(version, minimum)
    local have, need = versionParts(version), versionParts(minimum)
    for index = 1, math.max(#have, #need) do
        local a, b = have[index] or 0, need[index] or 0
        if a ~= b then return a < b end
    end
    return false
end

local function dependencyHint(record, dependency)
    local id = record.manifest.workshop[dependency]
    if id then return T("needs %s, Workshop item %s", dependency, tostring(id)) end
    return T("needs %s", dependency)
end

local function loadDisabled()
    if disabled then return disabled end
    disabled = {}
    for line in (Settings.readFile(Settings.dataPath(DISABLED_FILE)) or ""):gmatch("[^\r\n]+") do
        if line:match("^[%w_]+$") then disabled[line] = true end
    end
    return disabled
end

function Loader.isEnabled(id)
    return not loadDisabled()[id]
end

function Loader.setEnabled(id, enabled)
    if enabled then
        safeOff[id] = nil
        settleStrike(id)
    end
    loadDisabled()[id] = (not enabled) or nil
    local lines = {}
    for name in pairs(disabled) do lines[#lines + 1] = name end
    table.sort(lines)
    Settings.writeFile(Settings.dataPath(DISABLED_FILE), table.concat(lines, "\n") .. "\n")
end

local function homeDirectory(name)
    local ok, directories = pcall(IterateGameDirectories)
    local folder = ok and directories and directories.Game
    for _, step in ipairs({ "Binaries", "Win64", "ue4ss", "Mods", "MiseryModHub", name }) do
        folder = type(folder) == "table" and folder[step] or nil
    end
    return type(folder) == "table" and folder or nil
end

function Loader.homeFiles(home, name, extensions)
    local wanted = {}
    for _, extension in ipairs(extensions or {}) do wanted[extension:lower()] = true end
    local found = {}
    local folder = homeDirectory(name)
    local ok, files = pcall(function() return folder and folder.__files end)
    for _, file in ipairs(ok and type(files) == "table" and files or {}) do
        local fileName = tostring(file.__name or "")
        local extension = (fileName:match("%.([^.]+)$") or ""):lower()
        if fileName ~= "" and (next(wanted) == nil or wanted[extension]) then
            found[#found + 1] = { name = fileName, path = home .. "\\" .. name .. "\\" .. fileName }
        end
    end
    table.sort(found, function(a, b) return a.name:lower() < b.name:lower() end)
    return found
end

function Loader.localFolders(home)
    local folders = {}
    local mods = homeDirectory("mods")
    if not mods then return folders end
    for name, entry in pairs(mods) do
        if type(entry) == "table" and type(name) == "string" and name:sub(1, 2) ~= "__" then
            folders[#folders + 1] = home .. "\\mods\\" .. name
        end
    end
    table.sort(folders)
    return folders
end

function Loader.add(folder, source)
    local manifest, problem = Loader.readManifest(folder)
    if not manifest then
        if problem then log("skipped " .. folder .. ": " .. problem) end
        return nil
    end
    if manifest.id == Loader.hubId then return nil end
    local existing = byId[manifest.id]
    if existing then
        if existing.source == "local" or existing.status == "loaded" then return existing end
    end
    local record = {
        id = manifest.id, name = manifest.name, version = manifest.version, folder = folder, source = source,
        manifest = manifest, status = "pending", problem = nil,
    }
    if not existing then records[#records + 1] = record else
        for index, item in ipairs(records) do if item == existing then records[index] = record end end
    end
    byId[manifest.id] = record
    return record
end

local TRACKED = {
    "RegisterHook", "LoopInGameThreadWithDelay", "LoopInGameThreadAfterFrames", "ExecuteInGameThreadWithDelay",
    "ExecuteInGameThreadAfterFrames", "ExecuteWithDelay", "ExecuteInGameThread", "RegisterKeyBind", "NotifyOnNewObject",
    "RegisterBeginPlayPostHook", "RegisterLoadMapPostHook", "RegisterInitGameStatePostHook", "RegisterConsoleCommandHandler",
    "RegisterConsoleCommandGlobalHandler", "RegisterProcessConsoleExecPostHook", "RegisterCustomEvent",
}

local function track(record, env)
    local life = { alive = true, hooks = {}, actions = {}, cleanups = {} }
    record.life = life
    for _, name in ipairs(TRACKED) do
        local original = _G[name]
        if type(original) == "function" then
            env[name] = function(...)
                local arguments = table.pack(...)
                for index = 1, arguments.n do
                    local callback = arguments[index]
                    if type(callback) == "function" then
                        local guarded = Logbook.guard(record.id, callback)
                        arguments[index] = function(...)
                            if not life.alive then return true end
                            return guarded(...)
                        end
                    end
                end
                local results = table.pack(original(table.unpack(arguments, 1, arguments.n)))
                if name == "RegisterHook" then
                    life.hooks[#life.hooks + 1] = { arguments[1], results[1], results[2] }
                elseif results[1] ~= nil and (name:find("Delay") or name:find("Frames")) then
                    life.actions[#life.actions + 1] = results[1]
                end
                return table.unpack(results, 1, results.n)
            end
        end
    end
    return life
end

function Loader.unload(record)
    local life = record.life
    if not life then return end
    life.alive = false
    for _, cleanup in ipairs(life.cleanups) do
        local ok, problem = pcall(cleanup)
        if not ok then log(record.id .. " cleanup failed: " .. tostring(problem)) end
    end
    local unhooked, cancelled = 0, 0
    for _, hook in ipairs(life.hooks) do
        if hook[2] and hook[3] and pcall(UnregisterHook, hook[1], hook[2], hook[3]) then unhooked = unhooked + 1 end
    end
    for _, action in ipairs(life.actions) do
        if type(action) == "number" and pcall(CancelDelayedAction, action) then cancelled = cancelled + 1 end
    end
    log(string.format("unloaded %s: %d cleanups, %d of %d hooks, %d of %d loops", record.id, #life.cleanups, unhooked, #life.hooks, cancelled, #life.actions))
    record.life = nil
end

local function environment(record, api)
    local entry = record.folder .. "\\" .. record.manifest.entry:gsub("/", "\\")
    local base = entry:match("^(.*)\\[^\\]+$") or record.folder
    local env = setmetatable({}, { __index = _G })
    env._G = env
    env.Hub = api
    local life = track(record, env)
    function api.onUnload(fn) life.cleanups[#life.cleanups + 1] = fn end
    local cache = {}
    env.require = function(name)
        local library = Loader.libraries[name]
        if library ~= nil then return library end
        if cache[name] ~= nil then return cache[name] end
        local path = base .. "\\" .. tostring(name):gsub("%.", "\\") .. ".lua"
        local text = Settings.readFile(path)
        if not text then return require(name) end
        local chunk, why = load(text, "@" .. path, "t", env)
        if not chunk then error(why, 2) end
        local value = chunk(name)
        if value == nil then value = true end
        cache[name] = value
        return value
    end
    return env, entry
end

local function run(record, makeApi)
    local env, entry = environment(record, makeApi(record))
    local text = Settings.readFile(entry)
    if not text then error("entry not found: " .. entry) end
    local chunk, why = load(text, "@" .. entry, "t", env)
    if not chunk then error(why) end
    chunk()
end

local function satisfied(record)
    for _, dependency in ipairs(record.manifest.requires) do
        if dependency ~= Loader.hubId then
            local other = byId[dependency]
            if not other or other.status ~= "loaded" then return false, dependencyHint(record, dependency) end
        end
    end
    return true
end

function Loader.loadPending(makeApi)
    local progress = true
    while progress do
        progress = false
        for _, record in ipairs(records) do
            if record.status == "pending" then
                if not Loader.isEnabled(record.id) then
                    record.status = "disabled"
                    record.problem = safeOff[record.id] and T(SAFE_MODE_TEXT) or nil
                elseif record.manifest.hub and Loader.older(Loader.hubVersion or "0", record.manifest.hub) then
                    record.status = "outdated"
                    record.problem = T("needs MISERY Mod Hub %s or newer", record.manifest.hub)
                    log("skipped " .. record.id .. ": " .. record.problem)
                else
                    local ready = satisfied(record)
                    if ready then
                        Settings.writeFile(Settings.dataPath(LOADING_FILE), record.id .. "\n")
                        local ok, problem = pcall(run, record, makeApi)
                        os.remove(Settings.dataPath(LOADING_FILE))
                        if ok then settleStrike(record.id) end
                        record.status = ok and "loaded" or "error"
                        record.problem = not ok and tostring(problem) or nil
                        log((ok and "loaded " or "failed ") .. record.id .. " " .. record.version .. " (" .. record.source .. ")" .. (ok and "" or (": " .. record.problem)))
                        progress = true
                    end
                end
            end
        end
    end
    for _, record in ipairs(records) do
        if record.status == "pending" then
            local _, why = satisfied(record)
            record.problem = why
        end
    end
end

function Loader.reload(home, makeApi)
    for index = #records, 1, -1 do
        local record = records[index]
        if record.source == "local" and record.status ~= "disabled" then
            Loader.unload(record)
            Settings.unregister(record.id)
            local manifest, problem = Loader.readManifest(record.folder)
            if manifest then
                record.manifest, record.name, record.version = manifest, manifest.name, manifest.version
                record.status, record.problem = "pending", nil
            elseif problem then
                record.status, record.problem = "error", problem
            else
                table.remove(records, index)
                byId[record.id] = nil
            end
        end
    end
    for _, folder in ipairs(Loader.localFolders(home)) do Loader.add(folder, "local") end
    Loader.loadPending(makeApi)
    local loaded, total = 0, 0
    for _, record in ipairs(records) do
        if record.source == "local" then
            total = total + 1
            if record.status == "loaded" then loaded = loaded + 1 end
        end
    end
    return loaded, total
end

function Loader.checkUpdates(core, hubVersion)
    local found = {}
    local hub = Loader.readManifest(core)
    if hub and hub.version ~= hubVersion then
        if not Loader.hubUpdate then log("MISERY Mod Hub " .. hub.version .. " downloaded; restart to use it") end
        Loader.hubUpdate = hub.version
        found[#found + 1] = { id = Loader.hubId, version = hub.version }
    end
    for _, record in ipairs(records) do
        if record.source == "workshop" and record.status == "loaded" then
            local manifest = Loader.readManifest(record.folder)
            if manifest and manifest.version ~= record.version then
                if record.update ~= manifest.version then log(record.id .. " " .. manifest.version .. " downloaded; restart to use it") end
                record.update = manifest.version
                found[#found + 1] = { id = record.id, version = manifest.version }
            end
        end
    end
    Loader.updates = found
    return found
end

function Loader.list()
    local copy = {}
    for _, record in ipairs(records) do
        copy[#copy + 1] = {
            id = record.id, name = record.name, version = record.version, source = record.source,
            status = record.status, problem = record.problem, enabled = Loader.isEnabled(record.id), update = record.update,
        }
    end
    return copy
end

function Loader.get(id)
    return byId[id]
end

return Loader

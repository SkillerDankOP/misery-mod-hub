local Settings = require("settings")
local Logbook = require("logbook")
local T = require("lang").hub

local Loader = { libraries = {}, manifest = "misery-mod.lua", hubId = "MiseryModHub", updates = {} }

local records, byId, disabled = {}, {}, nil
local DISABLED_FILE = "hub.disabled.txt"
local LOADING_FILE, STRIKES_FILE, STRIKE_LIMIT = "hub.loading.txt", "hub.crashes.txt", 2
local SAFE_MODE_TEXT = "switched off because the game closed while loading this mod twice in a row; turn it on to try again"
local PAUSED_TEXT = "off for this session only, because the game crashed twice in a row while starting; restart the game to load it again"
local STOPPED_TEXT, FAILURE_LIMIT = "part of this mod stopped after repeated errors; restart the game to try again, and see the mod log", 20

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

-- WHY: one collector serves every mod; generational minor steps took 9 ms, and per-frame manual steps
-- still paid a 5 to 13 ms atomic step per cycle, so a 300% pause keeps cycles (and their atomic steps) rare.
collectgarbage("incremental", 300)
local GC_MODES = { incremental = "incremental", generational = "incremental", stop = 0, restart = 0, setpause = 300, setstepmul = 100 }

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
    return safeOff[crashed] == true
end

local function settleStrike(id)
    if strikes[id] then
        strikes[id] = nil
        saveStrikes()
    end
end

local BRIDGE_FILE, BRIDGE_FORMAT, FRAMEWORK = "misery-ue4ss-bridge.txt", "1", "Mods Framework"

local function spaced(name)
    return (name:gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("[_%-]+", " "))
end

local function bridgeManifest(folder)
    local text = Settings.readFile(folder .. "\\" .. BRIDGE_FILE)
    if not text then return nil end
    local fields = {}
    for key, value in text:gmatch("([%w_]+)%s*=%s*([^\r\n]*)") do fields[key] = value:match("^(.-)%s*$") end
    if fields.format ~= BRIDGE_FORMAT then return nil, FRAMEWORK .. " format " .. tostring(fields.format) .. " is not supported" end
    local entry = fields.entry or ""
    if entry == "" or entry:find("..", 1, true) or entry:find(":", 1, true) or entry:find("^[/\\]") then
        return nil, FRAMEWORK .. " entry is not a path inside the item"
    end
    local name = entry:match("^Mods[/\\]([^/\\]+)[/\\]") or folder:match("([^\\/]+)$")
    return {
        id = "MF_" .. name:gsub("[^%w_]", "_"), name = spaced(name), version = "MF", entry = entry,
        requires = {}, workshop = {}, legacy = FRAMEWORK,
    }
end

local UE4SS = "UE4SS"
local PLAIN_CACHE, UNSAFE_PATH = "hub.ue4ss-items.txt", "[\"%%!&|<>^]"
local GENERIC_FOLDERS = { content = true, mod = true, mods = true, src = true, files = true }
local plainNames = nil

local function loadPlainNames()
    if plainNames then return plainNames end
    plainNames = {}
    for line in (Settings.readFile(Settings.dataPath(PLAIN_CACHE)) or ""):gmatch("[^\r\n]+") do
        local folder, name = line:match("^(.-)|(.*)$")
        if folder then plainNames[folder] = name end
    end
    return plainNames
end

local function savePlainNames()
    local lines = {}
    for folder, name in pairs(plainNames) do lines[#lines + 1] = folder .. "|" .. name end
    table.sort(lines)
    Settings.writeFile(Settings.dataPath(PLAIN_CACHE), table.concat(lines, "\n") .. "\n")
end

local function subfolders(folder)
    if folder:find(UNSAFE_PATH) then return {} end
    local ok, pipe = pcall(io.popen, 'dir /b /ad "' .. folder .. '" 2>nul', "r")
    if not ok or not pipe then return {} end
    local names = {}
    for line in pipe:lines() do
        if line ~= "" then names[#names + 1] = line end
    end
    pipe:close()
    return names
end
Loader.subfolders = subfolders

local function plainEntry(folder, name)
    return name ~= "" and Settings.readFile(folder .. "\\" .. name .. "\\Scripts\\main.lua") ~= nil
end

local function plainManifest(folder)
    local names = loadPlainNames()
    local name = names[folder]
    if name == nil or (name ~= "" and not plainEntry(folder, name)) then
        name = ""
        for _, candidate in ipairs(subfolders(folder)) do
            if plainEntry(folder, candidate) then
                name = candidate
                break
            end
        end
        names[folder] = name
        savePlainNames()
    end
    if name == "" then return nil end
    local label = name
    if GENERIC_FOLDERS[name:lower()] then
        local source = (Settings.readFile(folder .. "\\workshop.vdf") or ""):match('"contentfolder"%s*"([^"]+)"')
        label = source and source:match("([^\\/]+)[\\/]*$") or folder:match("([^\\/]+)$") or name
    end
    return {
        id = "UE4SS_" .. label:gsub("[^%w_]", "_"), name = spaced(label), version = UE4SS, entry = name .. "/Scripts/main.lua",
        requires = {}, workshop = {}, legacy = UE4SS, folderName = name,
    }
end

local KIT, KIT_CACHE, KIT_MODS = "MiseryKit", "hub.kit-items.txt", "\\MISERY\\Binaries\\Win64\\ue4ss\\Mods"
local KIT_SKIP = { shared = true, miserymenu = true }
local kitNames = nil

local function usesKit(folder)
    local text = Settings.readFile(folder .. "\\Scripts\\main.lua")
    return text ~= nil and text:find("require%s*%(?%s*[\"']MiseryKit[\"']") ~= nil, text
end

local function loadKitNames()
    if kitNames then return kitNames end
    kitNames = {}
    for line in (Settings.readFile(Settings.dataPath(KIT_CACHE)) or ""):gmatch("[^\r\n]+") do
        local folder, names = line:match("^(.-)|(.*)$")
        if folder then kitNames[folder] = names end
    end
    return kitNames
end

local function saveKitNames()
    local lines = {}
    for folder, names in pairs(kitNames) do lines[#lines + 1] = folder .. "|" .. names end
    table.sort(lines)
    Settings.writeFile(Settings.dataPath(KIT_CACHE), table.concat(lines, "\n") .. "\n")
end

function Loader.kitFolders(folder)
    local names = loadKitNames()
    local cached = names[folder]
    local list = {}
    if cached ~= nil then
        for name in cached:gmatch("[^,]+") do
            if not usesKit(folder .. KIT_MODS .. "\\" .. name) then cached = nil; break end
            list[#list + 1] = folder .. KIT_MODS .. "\\" .. name
        end
    end
    if cached == nil then
        list = {}
        local found = {}
        for _, name in ipairs(subfolders(folder .. KIT_MODS)) do
            if not KIT_SKIP[name:lower()] and usesKit(folder .. KIT_MODS .. "\\" .. name) then
                found[#found + 1] = name
                list[#list + 1] = folder .. KIT_MODS .. "\\" .. name
            end
        end
        names[folder] = table.concat(found, ",")
        saveKitNames()
    end
    return list
end

local function kitManifest(folder)
    local name = folder:match("\\[Uu][Ee]4[Ss][Ss]\\[Mm]ods\\([^\\]+)$")
    if not name or KIT_SKIP[name:lower()] then return nil end
    local kit, text = usesKit(folder)
    if not kit then return nil end
    return {
        id = "MK_" .. name:gsub("[^%w_]", "_"), name = spaced(name), version = text:match("version%s*=%s*\"([^\"]+)\"") or "MK",
        entry = "Scripts/main.lua", requires = {}, workshop = {}, legacy = KIT, folderName = name,
    }
end

local function gameFiles(steps)
    local ok, directories = pcall(IterateGameDirectories)
    local folder = ok and directories and directories.Game
    for _, step in ipairs(steps) do folder = type(folder) == "table" and folder[step] or nil end
    local files = type(folder) == "table" and folder.__files or nil
    local found = {}
    for _, file in ipairs(type(files) == "table" and files or {}) do found[tostring(file.__name or ""):lower()] = true end
    return found, type(folder) == "table" and folder or nil
end

local externalFound = nil

function Loader.externalUe4ss()
    if externalFound == nil then externalFound = gameFiles({ "Binaries", "Win64" })["override.txt"] == true end
    return externalFound
end

function Loader.installedInUe4ss(name)
    local files = gameFiles({ "Binaries", "Win64", "ue4ss", "Mods", name })
    return files["enabled.txt"] == true
end

function Loader.kitInUe4ss(name)
    local _, folder = gameFiles({ "Binaries", "Win64", "ue4ss", "Mods", name })
    if folder == nil then return false end
    local _, shared = gameFiles({ "Binaries", "Win64", "ue4ss", "Mods", "shared", KIT })
    local _, menu = gameFiles({ "Binaries", "Win64", "ue4ss", "Mods", "MiseryMenu" })
    return shared ~= nil or menu ~= nil
end

local frameworkFound = nil

function Loader.frameworkActive()
    if frameworkFound == nil then frameworkFound = Loader.findFramework() end
    return frameworkFound
end

function Loader.findFramework()
    return Loader.installedInUe4ss("MiseryWorkshopBridge")
end

function Loader.readManifest(folder)
    local path = folder .. "\\" .. Loader.manifest
    local text = Settings.readFile(path)
    if not text then
        local manifest, problem = bridgeManifest(folder)
        if manifest or problem then return manifest, problem end
        manifest = kitManifest(folder)
        if manifest then return manifest end
        if Loader.externalUe4ss() then return nil end
        return plainManifest(folder)
    end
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
    for line in (Settings.readStored(Settings.dataPath(DISABLED_FILE)) or ""):gmatch("[^\r\n]+") do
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

function Loader.normalize(path)
    local parts = {}
    for part in tostring(path):gsub("/", "\\"):gmatch("[^\\]+") do
        if part == ".." then
            if #parts > 1 then table.remove(parts) end
        elseif part ~= "." then
            parts[#parts + 1] = part
        end
    end
    return table.concat(parts, "\\")
end

function Loader.gameFolder(path)
    local ok, directories = pcall(IterateGameDirectories)
    local game = ok and directories and directories.Game
    if type(game) ~= "table" then return nil end
    local root = Loader.normalize(game.__absolute_path or "")
    local target = Loader.normalize(path)
    if root == "" or target:lower():sub(1, #root + 1) ~= root:lower() .. "\\" then return nil end
    local folder = game
    for step in target:sub(#root + 2):gmatch("[^\\]+") do
        folder = type(folder) == "table" and folder[step] or nil
    end
    return type(folder) == "table" and folder or nil
end

local function homeDirectory(home, name)
    return Loader.gameFolder(home .. "\\" .. name)
end

function Loader.homeFiles(home, name, extensions)
    local wanted = {}
    for _, extension in ipairs(extensions or {}) do wanted[extension:lower()] = true end
    local found = {}
    local folder = homeDirectory(home, name)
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
    local mods = homeDirectory(home, "mods")
    if not mods then return folders end
    for name, entry in pairs(mods) do
        if type(entry) == "table" and type(name) == "string" and name:sub(1, 2) ~= "__" then
            folders[#folders + 1] = home .. "\\mods\\" .. name
        end
    end
    table.sort(folders)
    return folders
end

local function addOne(folder, source)
    local manifest, problem = Loader.readManifest(folder)
    if not manifest then
        if problem then log("skipped " .. folder .. ": " .. problem) end
        return nil
    end
    if manifest.id == Loader.hubId then return nil end
    local existing = byId[manifest.id]
    if existing then
        if existing.status == "loaded" then return existing end
        if existing.source == "local" and (Loader.devCopy or not Loader.older(existing.version or "0", manifest.version or "0")) then return existing end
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

function Loader.add(folder, source)
    if source ~= "workshop" or Settings.readFile(folder .. "\\" .. Loader.manifest) or Settings.readFile(folder .. "\\" .. BRIDGE_FILE) then
        return addOne(folder, source)
    end
    local kits = Loader.kitFolders(folder)
    if #kits == 0 then return addOne(folder, source) end
    local last
    for _, kitFolder in ipairs(kits) do last = addOne(kitFolder, source) or last end
    return last
end

local TRACKED = {
    "RegisterHook", "LoopInGameThreadWithDelay", "LoopInGameThreadAfterFrames", "ExecuteInGameThreadWithDelay",
    "ExecuteInGameThreadAfterFrames", "ExecuteWithDelay", "ExecuteInGameThread", "RegisterKeyBind", "NotifyOnNewObject",
    "RegisterBeginPlayPostHook", "RegisterLoadMapPostHook", "RegisterInitGameStatePostHook", "RegisterConsoleCommandHandler",
    "RegisterConsoleCommandGlobalHandler", "RegisterProcessConsoleExecPostHook", "RegisterCustomEvent",
}

-- WHY: UE4SS writes any value a hook returns over the game function's own result, so a stopped callback returns
-- nothing; only these registrations want an answer (true drops the listener, false leaves the command to others).
local STOPPED_ANSWER = { NotifyOnNewObject = true, RegisterConsoleCommandHandler = false, RegisterConsoleCommandGlobalHandler = false }

local function breaker(record, life, name, guarded, kept)
    local failures, stopped = 0, false
    local slot = { run = guarded }
    if kept then life.slots[#life.slots + 1] = slot end
    return function(...)
        if not life.alive or stopped or not slot.run then return STOPPED_ANSWER[name] end
        local results = table.pack(pcall(slot.run, ...))
        if results[1] then
            failures = 0
            return table.unpack(results, 2, results.n)
        end
        failures = failures + 1
        if failures >= FAILURE_LIMIT then
            stopped = true
            record.problem = T(STOPPED_TEXT)
            log(string.format("%s: stopped a %s callback after %d errors in a row", record.id, name, failures))
        end
        error(results[2], 0)
    end
end

local function track(record, env)
    local life = { alive = true, hooks = {}, actions = {}, cleanups = {}, slots = {} }
    record.life = life
    for _, name in ipairs(TRACKED) do
        local original = _G[name]
        if type(original) == "function" then
            local oneShot = name:find("^Execute") ~= nil
            env[name] = function(...)
                local arguments = table.pack(...)
                local handle, ran = nil, false
                for index = 1, arguments.n do
                    local callback = arguments[index]
                    if type(callback) == "function" then
                        local run = breaker(record, life, name, Logbook.guard(record.id, callback), not oneShot)
                        arguments[index] = not oneShot and run or function(...)
                            ran = true
                            if handle ~= nil then life.actions[handle] = nil end
                            return run(...)
                        end
                    end
                end
                local results = table.pack(original(table.unpack(arguments, 1, arguments.n)))
                if name == "RegisterHook" then
                    life.hooks[#life.hooks + 1] = { arguments[1], results[1], results[2] }
                elseif results[1] ~= nil and not ran and (name:find("Delay") or name:find("Frames")) then
                    handle = results[1]
                    life.actions[handle] = true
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
    local unhooked, cancelled, actions = 0, 0, 0
    for _, hook in ipairs(life.hooks) do
        if hook[2] and hook[3] and pcall(UnregisterHook, hook[1], hook[2], hook[3]) then unhooked = unhooked + 1 end
    end
    for action in pairs(life.actions) do
        actions = actions + 1
        if type(action) == "number" and pcall(CancelDelayedAction, action) then cancelled = cancelled + 1 end
    end
    log(string.format("unloaded %s: %d cleanups, %d of %d hooks, %d of %d loops", record.id, #life.cleanups, unhooked, #life.hooks, cancelled, actions))
    -- WHY: UE4SS keeps callbacks it cannot unregister (NotifyOnNewObject, key binds), and each one held
    -- the old mod instance through its closure; dropping the slots and lists lets the instance be collected.
    for _, slot in ipairs(life.slots) do slot.run = nil end
    life.slots, life.hooks, life.actions, life.cleanups = {}, {}, {}, {}
    record.life = nil
end

local function environment(record, api)
    local entry = record.folder .. "\\" .. record.manifest.entry:gsub("/", "\\")
    local base = entry:match("^(.*)\\[^\\]+$") or record.folder
    local env = setmetatable({}, { __index = _G })
    env._G = env
    env.Hub = api
    local warned = false
    env.collectgarbage = function(option, ...)
        local kept = GC_MODES[option]
        if kept == nil then return collectgarbage(option, ...) end
        if not warned then log(record.id .. ": kept the shared garbage collector settings over collectgarbage(\"" .. option .. "\")") end
        warned = true
        return kept
    end
    local life = track(record, env)
    function api.onUnload(fn) life.cleanups[#life.cleanups + 1] = fn end
    if record.manifest.legacy then
        env.LoopAsync = function(delay, callback)
            local handle
            handle = env.LoopInGameThreadWithDelay(delay, function()
                if callback() == true and handle then
                    pcall(CancelDelayedAction, handle)
                    life.actions[handle] = nil
                end
            end)
            return handle
        end
        env.ExecuteAsync = function(callback) return env.ExecuteInGameThread(callback) end
    end
    local cache, sources = {}, {}
    local function pathOf(name) return base .. "\\" .. tostring(name):gsub("%.", "\\") .. ".lua" end
    -- WHY: Steam can replace a Workshop folder during play, and a module required after that came from the new
    -- version; every module named in the mod's own code is read before it runs, so one session is one version.
    local function preload(text)
        for name in text:gmatch("require%s*%(?%s*[\"']([%w_%.%-/]+)[\"']") do
            local path = pathOf(name)
            if sources[path] == nil and Loader.libraries[name] == nil then
                sources[path] = Settings.readFile(path) or false
                if sources[path] then preload(sources[path]) end
            end
        end
    end
    env.require = function(name)
        if name == "MiseryModal" and api.modal ~= nil then return api.modal end
        local library = Loader.libraries[name]
        if library ~= nil then return library end
        if cache[name] ~= nil then return cache[name] end
        local path = pathOf(name)
        local text = sources[path] or Settings.readFile(path)
        if not text then return require(name) end
        local chunk, why = load(text, "@" .. path, "t", env)
        if not chunk then error(why, 2) end
        local value = chunk(name)
        if value == nil then value = true end
        cache[name], sources[path] = value, nil
        return value
    end
    if record.manifest.legacy == KIT then require("kitshim").install(env, record, api) end
    return env, entry, preload
end

local function run(record, makeApi)
    local env, entry, preload = environment(record, makeApi(record))
    local text = Settings.readFile(entry)
    if not text then error("entry not found: " .. entry) end
    preload(text)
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

local OVERLAPS = {
    { reason = "both sort inventories", ids = { "MiseryStorage", "MF_AutoSortInventory", "UE4SS_AutoSortInventory" } },
    { reason = "both draw survival stats on the HUD", ids = { "MF_StatusBars", "UE4SS_HUD_Stats_Scanner", "UE4SS_ClassicTrailerHUD" } },
    { reason = "both change how fast hunger and thirst drain", ids = { "MiseryTuning", "MF_SlowerNeeds25", "MF_SlowerNeeds50", "MF_SlowerNeeds75" } },
    { reason = "both change item stack sizes", ids = { "MiseryTuning", "MF_StackTweaks" } },
    { reason = "both change weapon sway", ids = { "MiseryTuning", "MF_NoSway" } },
}

function Loader.findOverlaps()
    for _, record in ipairs(records) do record.overlap = nil end
    for _, group in ipairs(OVERLAPS) do
        local active = {}
        for _, id in ipairs(group.ids) do
            local record = byId[id]
            if record and record.status == "loaded" then active[#active + 1] = record end
        end
        if #active > 1 then
            for _, record in ipairs(active) do
                local others = {}
                for _, other in ipairs(active) do
                    if other ~= record then others[#others + 1] = other.name end
                end
                record.overlap = T("overlaps with %s: %s", table.concat(others, ", "), T(group.reason))
            end
        end
    end
end

function Loader.sharedHooks()
    local byPath = {}
    for _, record in ipairs(records) do
        for _, hook in ipairs(record.life and record.life.hooks or {}) do
            local path = tostring(hook[1])
            byPath[path] = byPath[path] or {}
            table.insert(byPath[path], record.id)
        end
    end
    local shared = {}
    for path, ids in pairs(byPath) do
        if #ids > 1 then shared[#shared + 1] = path .. ": " .. table.concat(ids, ", ") end
    end
    table.sort(shared)
    return shared
end

function Loader.loadPending(makeApi)
    local progress = true
    while progress do
        progress = false
        for _, record in ipairs(records) do
            if record.status == "pending" then
                if record.manifest.legacy == FRAMEWORK and Loader.frameworkActive() then
                    record.status = "external"
                    record.problem = T("Mods Framework is installed and runs this mod; uninstall it to run it here")
                elseif record.manifest.legacy == UE4SS and Loader.installedInUe4ss(record.manifest.folderName) then
                    record.status = "external"
                    record.problem = T("a copy in ue4ss\\Mods runs this mod; delete that copy to run it here")
                elseif record.manifest.legacy == KIT and Loader.kitInUe4ss(record.manifest.folderName) then
                    record.status = "external"
                    record.problem = T("MiseryKit in ue4ss\\Mods runs this mod; remove its copy there to run it here")
                elseif not Loader.isEnabled(record.id) then
                    record.status = "disabled"
                    record.problem = safeOff[record.id] and T(SAFE_MODE_TEXT) or nil
                elseif Loader.paused then
                    record.status = "disabled"
                    record.problem = T(PAUSED_TEXT)
                elseif record.manifest.hub and Loader.older(Loader.hubVersion or "0", record.manifest.hub) then
                    record.status = "outdated"
                    record.problem = T("needs MISERY Mod Hub %s or newer", record.manifest.hub)
                    log("skipped " .. record.id .. ": " .. record.problem)
                else
                    local ready = satisfied(record)
                    if ready then
                        Settings.writeFile(Settings.dataPath(LOADING_FILE), record.id .. "\n")
                        local ok, problem = pcall(run, record, makeApi)
                        if not os.remove(Settings.dataPath(LOADING_FILE)) then
                            local marker = io.open(Settings.dataPath(LOADING_FILE), "w")
                            if marker then marker:close() end
                        end
                        if ok then
                            settleStrike(record.id)
                        else
                            Loader.unload(record)
                            Settings.unregister(record.id)
                        end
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
    Loader.findOverlaps()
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
    collectgarbage("collect")
    collectgarbage("collect")
    log(string.format("reload done, Lua heap %.0f KB after a full collection", collectgarbage("count")))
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
        local manifest = record.manifest or {}
        copy[#copy + 1] = {
            id = record.id, name = record.name, version = record.version, source = record.source, folder = record.folder,
            status = record.status, problem = record.problem, enabled = Loader.isEnabled(record.id), update = record.update,
            overlap = record.overlap,
            description = type(manifest.description) == "string" and manifest.description ~= "" and manifest.description or nil,
            author = type(manifest.author) == "string" and manifest.author ~= "" and manifest.author or nil,
        }
    end
    return copy
end

function Loader.get(id)
    return byId[id]
end

return Loader

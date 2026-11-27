local Settings = require("settings")

local Loader = { libraries = {}, manifest = "misery-mod.lua", hubId = "MiseryModHub" }

local records, byId, disabled = {}, {}, nil
local DISABLED_FILE = "hub.disabled.txt"

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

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
    if id then return "needs " .. dependency .. ", Workshop item " .. tostring(id) end
    return "needs " .. dependency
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
    loadDisabled()[id] = (not enabled) or nil
    local lines = {}
    for name in pairs(disabled) do lines[#lines + 1] = name end
    table.sort(lines)
    Settings.writeFile(Settings.dataPath(DISABLED_FILE), table.concat(lines, "\n") .. "\n")
end

function Loader.localFolders(home)
    local folders = {}
    local ok, directories = pcall(IterateGameDirectories)
    local mods = ok and directories and directories.Game
    for _, step in ipairs({ "Binaries", "Win64", "ue4ss", "Mods", "MiseryModHub", "mods" }) do
        mods = type(mods) == "table" and mods[step] or nil
    end
    if type(mods) ~= "table" then return folders end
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

local function environment(record, api)
    local entry = record.folder .. "\\" .. record.manifest.entry:gsub("/", "\\")
    local base = entry:match("^(.*)\\[^\\]+$") or record.folder
    local env = setmetatable({}, { __index = _G })
    env._G = env
    env.Hub = api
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
                elseif record.manifest.hub and Loader.older(Loader.hubVersion or "0", record.manifest.hub) then
                    record.status = "outdated"
                    record.problem = "needs MISERY Mod Hub " .. record.manifest.hub .. " or newer"
                    log("skipped " .. record.id .. ": " .. record.problem)
                else
                    local ready = satisfied(record)
                    if ready then
                        local ok, problem = pcall(run, record, makeApi)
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

function Loader.list()
    local copy = {}
    for _, record in ipairs(records) do
        copy[#copy + 1] = {
            id = record.id, name = record.name, version = record.version, source = record.source,
            status = record.status, problem = record.problem, enabled = Loader.isEnabled(record.id),
        }
    end
    return copy
end

function Loader.get(id)
    return byId[id]
end

return Loader

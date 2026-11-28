local context = ...

local HUB_API = 1
local RESCAN_SECONDS, RESCAN_LIMIT = 15, 8

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

local loaded = {}
local coreEnv = setmetatable({}, { __index = _G })
local function coreRequire(name)
    if loaded[name] ~= nil then return loaded[name] end
    local path = context.core .. "\\hub\\" .. name .. ".lua"
    local file = io.open(path, "r")
    if not file then return require(name) end
    local text = file:read("a")
    file:close()
    local chunk = assert(load(text, "@" .. path, "t", coreEnv))
    local value = chunk(name)
    if value == nil then value = true end
    loaded[name] = value
    return value
end
coreEnv.require = coreRequire

local Settings = coreRequire("settings")
local MiseryUI = coreRequire("MiseryUI")
local MiseryModal = coreRequire("MiseryModal")
local Loader = coreRequire("loader")
local HUB_VERSION = assert(Loader.readManifest(context.core), "hub manifest unreadable").version
Loader.hubVersion = HUB_VERSION
Loader.libraries.MiseryUI = MiseryUI
Loader.libraries.MiseryModal = MiseryModal

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function makeApi(record)
    local api = {
        version = HUB_VERSION, api = HUB_API, mod = copy(record.manifest), ui = MiseryUI, modal = MiseryModal,
    }
    function api.log(message) print("[" .. record.id .. "] " .. tostring(message) .. "\n") end
    function api.dataPath(name) return Settings.dataPath(record.id .. "." .. name) end
    function api.settings(schema) return Settings.register(record.id, record.name, schema) end
    function api.mods() return Loader.list() end
    function api.isLoaded(id)
        local other = Loader.get(id)
        return other ~= nil and other.status == "loaded"
    end
    return api
end

local function addWorkshop(folders)
    for _, folder in ipairs(folders or {}) do Loader.add(folder, "workshop") end
end

for _, folder in ipairs(Loader.localFolders(context.home)) do Loader.add(folder, "local") end
addWorkshop(context.workshop)
Loader.loadPending(makeApi)

coreEnv.Hub = { version = HUB_VERSION, settings = Settings, loader = Loader, ui = MiseryUI }
coreRequire("menu")

local rescans = 0
LoopInGameThreadWithDelay(RESCAN_SECONDS * 1000, function()
    if rescans >= RESCAN_LIMIT or not context.query then return end
    rescans = rescans + 1
    local folders = context.query()
    if not folders then return end
    addWorkshop(folders)
    Loader.loadPending(makeApi)
end)
LoopInGameThreadWithDelay(1000, function() pcall(Settings.poll) end)
LoopInGameThreadAfterFrames(1, function()
    if MiseryModal.isOpen() then pcall(MiseryModal.poll) end
end)

local counts = {}
for _, record in ipairs(Loader.list()) do counts[record.status] = (counts[record.status] or 0) + 1 end
local summary = {}
for status, count in pairs(counts) do summary[#summary + 1] = status .. "=" .. count end
table.sort(summary)
log(string.format("START %s core=%s mods: %s", HUB_VERSION, context.core, #summary > 0 and table.concat(summary, " ") or "none"))

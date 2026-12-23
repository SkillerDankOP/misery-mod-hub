local context = ...

pcall(os.setlocale, ".UTF8", "ctype")

local HUB_API = 12
local RESCAN_SECONDS, RESCAN_LIMIT, UPDATE_CHECK_SECONDS, SCREEN_TICK_SECONDS = 15, 8, 120, 1 / 60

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

local Logbook = coreRequire("logbook")
local Settings = coreRequire("settings")
local MiseryUI = coreRequire("MiseryUI")
local MiseryModal = coreRequire("MiseryModal")
local Loader = coreRequire("loader")
local Keys = coreRequire("keys")
local Lang = coreRequire("lang")
local Layout = coreRequire("layout")
local View = coreRequire("view")
local Actions = coreRequire("actions")
local Events = coreRequire("events")
local World = coreRequire("world")
local T = Lang.hub
Lang.resolve(Loader.hubId)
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

local devTools = {}
function devTools.log(limit)
    local list = {}
    for _, entry in ipairs(Logbook.recent(limit or 40)) do
        list[#list + 1] = { time = entry.time, source = entry.source, text = entry.text, severity = entry.severity }
    end
    return list
end

local function guarded(id, name, fn)
    local run, reported = Logbook.guard(id, fn), false
    return function(...)
        local ok, problem = pcall(run, ...)
        if ok or reported then return end
        reported = true
        print("[" .. id .. "] " .. name .. " failed: " .. tostring(problem) .. "\n")
    end
end

local function makeApi(record)
    local api = {
        version = HUB_VERSION, api = HUB_API, mod = copy(record.manifest), ui = MiseryUI, modal = MiseryModal.forOwner(record.id), dev = devTools,
    }
    function api.log(message) print("[" .. record.id .. "] " .. tostring(message) .. "\n") end
    function api.dataPath(name) return Settings.dataPath(record.id .. "." .. name) end
    function api.readData(name) return Settings.readStored(api.dataPath(name)) end
    function api.writeData(name, text) return Settings.writeFile(api.dataPath(name), text) end
    function api.userFiles(folder, extensions) return Loader.homeFiles(context.home, folder, extensions) end
    api.language = Lang.code
    api.translate = Lang.translate
    function api.settings(schema) return Settings.register(record.id, record.name, schema) end
    function api.mods() return Loader.list() end
    function api.isLoaded(id)
        local other = Loader.get(id)
        return other ~= nil and other.status == "loaded"
    end
    local owned = { claims = {}, reserves = {}, panels = {}, actions = {}, events = {}, cleanup = false }
    local function track(kind, value)
        owned[kind][#owned[kind] + 1] = value
        if owned.cleanup or not api.onUnload then return end
        owned.cleanup = true
        api.onUnload(function()
            for _, id in ipairs(owned.claims) do Layout.release(id) end
            for _, id in ipairs(owned.reserves) do Layout.unreserve(id) end
            for _, handle in ipairs(owned.panels) do handle.remove() end
            for _, handle in ipairs(owned.actions) do handle.remove() end
            for _, handle in ipairs(owned.events) do handle.off() end
        end)
    end
    api.layout = {
        screen = Layout.screen, refresh = Layout.refresh, debug = Layout.debug,
        claim = function(id) id = record.id .. ":" .. tostring(id); track("claims", id); Layout.claim(id) end,
        release = function(id) Layout.release(record.id .. ":" .. tostring(id)) end,
        reserve = function(id, edge, share) id = record.id .. ":" .. tostring(id); track("reserves", id); return Layout.reserve(id, edge, share) end,
        unreserve = function(id) Layout.unreserve(record.id .. ":" .. tostring(id)) end,
        onScreen = function(fn)
            assert(type(fn) == "function", "Hub.layout.onScreen needs a function")
            local handle = Layout.onScreen(guarded(record.id, "onScreen", fn))
            track("panels", handle)
            return handle
        end,
        panel = function(spec)
            local copy = {}
            for key, value in pairs(spec) do copy[key] = value end
            copy.id = record.id .. ":" .. tostring(spec.id)
            copy.title = spec.title or record.name
            local handle = Layout.panel(copy)
            track("panels", handle)
            return handle
        end,
    }
    api.view = {
        color = View.color, tones = View.tones,
        panel = function(spec)
            local handle = View.panel(api.layout.panel(spec), spec)
            track("panels", handle)
            return handle
        end,
    }
    api.actions = {
        debug = Actions.debug,
        item = function(spec)
            local handle = Actions.item(record.id, spec)
            track("actions", handle)
            return handle
        end,
    }
    api.events = {
        debug = Events.debug,
        on = function(name, fn)
            local handle = Events.on(record.id, name, fn)
            track("events", handle)
            return handle
        end,
    }
    api.player = World.player
    api.slot = Events.slot
    api.zone = World.zone
    api.world = World.state
    function api.notify(text, color) return Layout.notify(text, color) end
    function api.share(value) record.shared = value end
    function api.shared(id)
        local other = Loader.get(id)
        if other ~= nil and other.status == "loaded" then return other.shared end
    end
    return api
end

local function addWorkshop(folders)
    for _, folder in ipairs(folders or {}) do Loader.add(folder, "workshop") end
end

local function devWorkshopFolders()
    local folders = {}
    for line in (Settings.readFile(context.core .. "\\dev.txt") or ""):gmatch("[^\r\n]+") do
        local folder = line:match("^workshop=(.+)$")
        if folder then folders[#folders + 1] = folder end
    end
    return folders
end

local localFolders = Loader.localFolders(context.home)
Loader.devCopy = Settings.readFile(context.core .. "\\dev.txt") ~= nil
local languages = {}
for _, choice in ipairs(Lang.choices) do languages[#languages + 1] = { value = choice.value, label = choice.label } end
local hubSchema = {
    title = "MISERY Mod Hub",
    translate = T,
    { key = "language", label = "Language", type = "choice", default = "auto", choices = languages, restart = true },
    { key = "textSize", label = "Mod text size", type = "number", min = 0.8, max = 1.6, step = 0.05, default = 1, display = "percent" },
    { key = "strongText", label = "High contrast mod text", type = "toggle", default = false },
    { key = "openLog", label = "UE4SS log", type = "button", text = "Open" },
    { key = "diagnostics", label = "Report for bug reports", type = "button", text = "Save" },
}
if Loader.devCopy and #localFolders > 0 then
    table.insert(hubSchema, { key = "reloadKey", label = "Reload local mods", type = "keybind", default = "" })
    table.insert(hubSchema, { key = "reloadNow", label = "Reload local mods now", type = "button", text = "Reload" })
end
local hubSettings = Settings.register(Loader.hubId, "MISERY Mod Hub", hubSchema)
local function configureView() View.configure(hubSettings.textSize, hubSettings.strongText == true) end
hubSettings.onChange(configureView)
configureView()
local function ue4ssFolder()
    local win64 = context.home:match("^(.*)\\UE4SSMods\\[^\\]+$")
    local target = win64 and (Settings.readFile(win64 .. "\\override.txt") or ""):match("^%s*(.-)%s*$")
    if target and target ~= "" then
        if not target:match("^%a:") then target = win64 .. "\\" .. target end
        return Loader.normalize(target)
    end
    return context.home:match("^(.*)\\Mods\\[^\\]+$")
end

function devTools.openLog()
    local root = ue4ssFolder()
    if root then os.execute('start "" "' .. root .. '\\UE4SS.log"') end
    return root ~= nil
end
function devTools.reload()
    local loaded, total = Loader.reload(context.home, makeApi)
    log(string.format("reloaded local mods: %d of %d loaded", loaded, total))
    return loaded, total
end
hubSettings.onPress("openLog", devTools.openLog)

local Report = coreRequire("report")
Report.setup({
    settings = Settings, loader = Loader, logbook = Logbook, context = context, version = HUB_VERSION,
    api = HUB_API, language = Lang.code, ue4ssFolder = ue4ssFolder,
})
hubSettings.onPress("diagnostics", function()
    local text, problem = Report.build()
    local path = text and Report.save(text)
    if path then
        log("diagnostics saved to " .. path)
        Report.open(path)
    else
        log("diagnostics failed: " .. tostring(problem))
    end
end)
if Loader.devCopy and #localFolders > 0 then
    hubSettings.onPress("reloadKey", devTools.reload)
    hubSettings.onPress("reloadNow", devTools.reload)
end
coreRequire("recovery").begin(Loader.checkCrash())
for _, folder in ipairs(localFolders) do Loader.add(folder, "local") end
addWorkshop(context.workshop)
addWorkshop(devWorkshopFolders())
Loader.loadPending(makeApi)

coreEnv.Hub = { version = HUB_VERSION, settings = Settings, loader = Loader, ui = MiseryUI, report = Report }
coreRequire("menu")
coreRequire("status").start(context)
Keys.start(Settings.dispatchKey)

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
LoopInGameThreadWithDelay(200, function() pcall(Layout.refresh) end)
local function json(value, depth)
    local kind = type(value)
    if kind == "number" then return value ~= value and "null" or string.format("%.6g", value) end
    if kind == "boolean" then return tostring(value) end
    if kind == "string" then return '"' .. value:gsub('[%c"\\]', function(char) return string.format("\\u%04x", char:byte()) end) .. '"' end
    if kind ~= "table" or depth > 6 then return "null" end
    if #value > 0 or next(value) == nil then
        local parts = {}
        for _, item in ipairs(value) do parts[#parts + 1] = json(item, depth + 1) end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = tostring(key) end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do
        local item = value[key]
        if item == nil then item = value[tonumber(key)] end
        parts[#parts + 1] = json(key, depth + 1) .. ":" .. json(item, depth + 1)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function dump(id)
    local record = Loader.get(id)
    local shared = record and record.status == "loaded" and record.shared
    local debug = type(shared) == "table" and shared.debug
    if type(debug) ~= "function" then return "no debug state" end
    local ok, result = pcall(debug)
    if not ok then return "debug failed: " .. tostring(result) end
    local file = io.open(Settings.dataPath("hub.dump-" .. id .. ".json"), "w")
    if not file then return "cannot write" end
    file:write(json(result, 0))
    file:close()
    return "written"
end

if Settings.readFile(context.core .. "\\dev.txt") then
    local commandPath = Settings.dataPath("hub.command.txt")
    LoopInGameThreadWithDelay(500, function()
        local command = Settings.readFile(commandPath)
        if not command then return end
        os.remove(commandPath)
        local result = "unknown"
        local id, key = command:match("^%s*press%s+([%w_]+)%s+([%w_]+)")
        if id then result = tostring(Settings.pressById(id, key)) end
        local target = command:match("^%s*dump%s+([%w_]+)")
        if target then result = dump(target) end
        log(string.format("dev command %q: %s", command:gsub("%s+$", ""), result))
    end)
end
LoopInGameThreadWithDelay(UPDATE_CHECK_SECONDS * 1000, function() pcall(Loader.checkUpdates, context.core, HUB_VERSION) end)
local screenTick = guarded(Loader.hubId, "screen check", Layout.tick)
local screenAt = -100
LoopInGameThreadAfterFrames(1, function()
    local now = os.clock()
    if now - screenAt >= SCREEN_TICK_SECONDS then
        screenAt = now
        screenTick()
    end
    if MiseryModal.isOpen() then pcall(MiseryModal.poll) end
end)

local counts = {}
for _, record in ipairs(Loader.list()) do counts[record.status] = (counts[record.status] or 0) + 1 end
local summary = {}
for status, count in pairs(counts) do summary[#summary + 1] = status .. "=" .. count end
table.sort(summary)
log(string.format("START %s core=%s mods: %s", HUB_VERSION, context.core, #summary > 0 and table.concat(summary, " ") or "none"))
if Settings.readFile(context.core .. "\\dev.txt") then
    local ids = {}
    for _, record in ipairs(Loader.list()) do ids[#ids + 1] = record.id end
    Settings.writeFile(Settings.dataPath("hub.mods.txt"), table.concat(ids, "\n") .. "\n")
end

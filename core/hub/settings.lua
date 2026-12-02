local Keys = require("keys")

local Settings = {}

local function savedFolder()
    local env = os.getenv("LOCALAPPDATA")
    if env and env ~= "" and not env:find("[%?\128-\255]") then return env .. "\\MISERY\\Saved\\" end
    local ok, folder = pcall(function()
        local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        local paths = StaticFindObject("/Script/Engine.Default__BlueprintPathsLibrary")
        local saved = kismet:GetProjectSavedDirectory():ToString()
        return paths:ConvertRelativePathToFull(saved, ""):ToString()
    end)
    if ok and type(folder) == "string" and folder ~= "" then
        folder = folder:gsub("/", "\\")
        return folder:sub(-1) == "\\" and folder or folder .. "\\"
    end
    return (env or ".") .. "\\MISERY\\Saved\\"
end

local STORE = savedFolder() .. "MiseryMods."
Settings.store = STORE
Settings.settingsPath = STORE .. "settings.txt"

function Settings.dataPath(name)
    return STORE .. name
end

function Settings.readFile(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return text
end

function Settings.readStored(path)
    return Settings.readFile(path) or Settings.readFile(path .. ".tmp")
end

function Settings.writeFile(path, text)
    local temporary = path .. ".tmp"
    local file = io.open(temporary, "w")
    if not file then return false end
    local written = file:write(text)
    local closed = file:close()
    if not written or not closed then
        os.remove(temporary)
        return false
    end
    os.remove(path)
    return os.rename(temporary, path) ~= nil
end

local function encode(value)
    if type(value) == "string" then return string.format("%q", value) end
    if type(value) == "number" then return string.format("%.6g", value) end
    return tostring(value)
end

local function decode(text)
    if text == "true" then return true end
    if text == "false" then return false end
    local number = tonumber(text)
    if number then return number end
    if text:match('^".*"$') then
        local chunk = load("return " .. text, "value", "t", {})
        if chunk then
            local ok, value = pcall(chunk)
            if ok and type(value) == "string" then return value end
        end
    end
    return nil
end

function Settings.parse(text)
    local values = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local mod, key, raw = line:match("^%s*([%w_]+)%.([%w_]+)%s*=%s*(.-)%s*$")
        if mod then
            local value = decode(raw)
            if value ~= nil then
                values[mod] = values[mod] or {}
                values[mod][key] = value
            end
        end
    end
    return values
end

function Settings.serialize(values)
    local mods, lines = {}, { "# Written by MISERY Mod Hub. Format: Mod.key = value" }
    for mod in pairs(values) do mods[#mods + 1] = mod end
    table.sort(mods)
    for _, mod in ipairs(mods) do
        local keys = {}
        for key in pairs(values[mod]) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do lines[#lines + 1] = mod .. "." .. key .. " = " .. encode(values[mod][key]) end
    end
    return table.concat(lines, "\n") .. "\n"
end

function Settings.readAll()
    return Settings.parse(Settings.readStored(Settings.settingsPath))
end

function Settings.writeAll(values)
    return Settings.writeFile(Settings.settingsPath, Settings.serialize(values))
end

function Settings.clamp(entry, value)
    if entry.type == "number" then
        if type(value) ~= "number" then return entry.default end
        if entry.min then value = math.max(entry.min, value) end
        if entry.max then value = math.min(entry.max, value) end
        return value
    elseif entry.type == "toggle" then
        if type(value) ~= "boolean" then return entry.default end
        return value
    elseif entry.type == "choice" then
        for _, choice in ipairs(entry.choices or {}) do
            if choice.value == value then return value end
        end
        return entry.default
    elseif entry.type == "keybind" then
        if type(value) ~= "string" or not Keys.isValid(value) then return entry.default end
        return value
    elseif entry.type == "button" then
        return nil
    end
    return value == nil and entry.default or value
end

local KINDS = { toggle = true, choice = true, number = true, keybind = true, button = true }

local function validate(id, schema)
    assert(type(schema) == "table", id .. ": settings schema must be a table")
    for index, entry in ipairs(schema) do
        assert(type(entry.key) == "string" and entry.key:match("^[%w_]+$"), id .. ": entry " .. index .. " needs an alphanumeric key")
        local name = id .. "." .. entry.key
        assert(KINDS[entry.type], name .. ": type must be toggle, choice, number, keybind or button")
        if entry.type ~= "button" then assert(entry.default ~= nil, name .. ": default is required") end
        if entry.type == "choice" then assert(type(entry.choices) == "table" and #entry.choices > 0, name .. ": choices required") end
        if entry.type == "keybind" then assert(type(entry.default) == "string" and Keys.isValid(entry.default), name .. ": default must be a key such as \"F5\", \"Ctrl+K\" or \"\"") end
        for _, field in ipairs({ "group", "description" }) do
            assert(entry[field] == nil or type(entry[field]) == "string", name .. ": " .. field .. " must be a string")
        end
    end
    assert(schema.description == nil or type(schema.description) == "string", id .. ": description must be a string")
end

local registry, order, lastText = {}, {}, nil

local function englishWords(schema)
    local english = {}
    for index, entry in ipairs(schema) do
        local words = {}
        if entry.label ~= nil then words[#words + 1] = tostring(entry.label) end
        if entry.group then words[#words + 1] = entry.group end
        for _, choice in ipairs(entry.choices or {}) do
            if choice.label ~= nil then words[#words + 1] = tostring(choice.label) end
        end
        english[index] = words
    end
    return english
end

local function translateSchema(schema)
    local T = schema.translate
    if type(T) ~= "function" then return end
    if schema.title then schema.title = T(schema.title) end
    if schema.description then schema.description = T(schema.description) end
    for _, entry in ipairs(schema) do
        if entry.label then entry.label = T(entry.label) end
        if entry.text then entry.text = T(entry.text) end
        if entry.group then entry.group = T(entry.group) end
        if entry.description then entry.description = T(entry.description) end
        for _, choice in ipairs(entry.choices or {}) do
            if choice.label then choice.label = T(choice.label) end
        end
    end
end

function Settings.register(id, title, schema)
    validate(id, schema)
    local english = englishWords(schema)
    translateSchema(schema)
    local entries, current, listeners, pressers = {}, {}, {}, {}
    for _, entry in ipairs(schema) do entries[entry.key] = entry end
    local record = { id = id, title = schema.title or title, schema = schema, english = english, current = current, listeners = listeners, entries = entries, pressers = pressers }

    function record.refresh(all)
        local stored = all[id] or {}
        local changed = {}
        for key, entry in pairs(entries) do
            local value = Settings.clamp(entry, stored[key])
            if current[key] ~= value then
                current[key] = value
                changed[#changed + 1] = key
            end
        end
        return changed
    end

    record.refresh(Settings.readAll())
    record.startup = {}
    for key, value in pairs(current) do record.startup[key] = value end
    local handle = setmetatable({}, { __index = function(_, key) return current[key] end })
    function handle.onChange(fn) listeners[#listeners + 1] = fn end
    function handle.onPress(key, fn)
        local entry = entries[key]
        assert(entry and (entry.type == "keybind" or entry.type == "button"), id .. "." .. tostring(key) .. ": onPress needs a keybind or button entry")
        pressers[key] = pressers[key] or {}
        table.insert(pressers[key], fn)
    end
    function handle.set(key, value)
        local entry = entries[key]
        if not entry then return false end
        local all = Settings.readAll()
        all[id] = all[id] or {}
        all[id][key] = Settings.clamp(entry, value)
        return Settings.writeAll(all)
    end
    function handle.values()
        local copy = {}
        for key, value in pairs(current) do copy[key] = value end
        return copy
    end
    record.handle = handle
    if not registry[id] then order[#order + 1] = id end
    registry[id] = record
    return handle
end

function Settings.press(record, key)
    for _, fn in ipairs(record.pressers[key] or {}) do
        local ok, problem = pcall(fn, record.handle)
        if not ok then print("[MiseryModHub] " .. record.id .. "." .. key .. " failed: " .. tostring(problem) .. "\n") end
    end
end

function Settings.pressById(id, key)
    local record = registry[id]
    if not record or not record.pressers[key] then return false end
    Settings.press(record, key)
    return true
end

function Settings.dispatchKey(combo)
    if Keys.muted() then return end
    for _, id in ipairs(order) do
        local record = registry[id]
        for _, entry in ipairs(record.schema) do
            if entry.type == "keybind" and record.current[entry.key] == combo then Settings.press(record, entry.key) end
        end
    end
end

function Settings.unregister(id)
    if not registry[id] then return end
    registry[id] = nil
    for index, name in ipairs(order) do
        if name == id then table.remove(order, index); break end
    end
end

function Settings.reset(id)
    local all = Settings.readAll()
    all[id] = nil
    return Settings.writeAll(all)
end

function Settings.registered()
    local list = {}
    for _, id in ipairs(order) do list[#list + 1] = registry[id] end
    return list
end

function Settings.poll()
    local text = Settings.readStored(Settings.settingsPath)
    if text == lastText then return end
    lastText = text
    local all = Settings.parse(text)
    for _, id in ipairs(order) do
        local record = registry[id]
        local changed = record.refresh(all)
        if #changed > 0 then
            for _, fn in ipairs(record.listeners) do
                local ok, problem = pcall(fn, changed, record.handle)
                if not ok then print("[MiseryModHub] " .. id .. " settings listener failed: " .. tostring(problem) .. "\n") end
            end
        end
    end
end

return Settings

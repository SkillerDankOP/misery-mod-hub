local Settings = {}

local STORE = (os.getenv("LOCALAPPDATA") or ".") .. "\\MISERY\\Saved\\MiseryMods."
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

function Settings.writeFile(path, text)
    local temporary = path .. ".tmp"
    local file = io.open(temporary, "w")
    if not file then return false end
    file:write(text)
    file:close()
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
    return Settings.parse(Settings.readFile(Settings.settingsPath))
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
    end
    return value == nil and entry.default or value
end

local KINDS = { toggle = true, choice = true, number = true }

local function validate(id, schema)
    assert(type(schema) == "table", id .. ": settings schema must be a table")
    for index, entry in ipairs(schema) do
        assert(type(entry.key) == "string" and entry.key:match("^[%w_]+$"), id .. ": entry " .. index .. " needs an alphanumeric key")
        assert(KINDS[entry.type], id .. "." .. entry.key .. ": type must be toggle, choice or number")
        assert(entry.default ~= nil, id .. "." .. entry.key .. ": default is required")
        if entry.type == "choice" then assert(type(entry.choices) == "table" and #entry.choices > 0, id .. "." .. entry.key .. ": choices required") end
    end
end

local registry, order, lastText = {}, {}, nil

function Settings.register(id, title, schema)
    validate(id, schema)
    local entries, current, listeners = {}, {}, {}
    for _, entry in ipairs(schema) do entries[entry.key] = entry end
    local record = { id = id, title = schema.title or title, schema = schema, current = current, listeners = listeners, entries = entries }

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
    local handle = setmetatable({}, { __index = function(_, key) return current[key] end })
    function handle.onChange(fn) listeners[#listeners + 1] = fn end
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

function Settings.registered()
    local list = {}
    for _, id in ipairs(order) do list[#list + 1] = registry[id] end
    return list
end

function Settings.poll()
    local text = Settings.readFile(Settings.settingsPath)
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

local Settings = require("settings")

local Changelog = {}

local SEEN_FILE = "hub.seen.txt"
local cache, seen = {}, nil

local function parts(version)
    local list = {}
    for number in tostring(version or ""):gmatch("%d+") do list[#list + 1] = tonumber(number) end
    return list
end

function Changelog.newer(a, b)
    local left, right = parts(a), parts(b)
    for index = 1, math.max(#left, #right) do
        local x, y = left[index] or 0, right[index] or 0
        if x ~= y then return x > y end
    end
    return false
end

function Changelog.read(folder)
    if not folder then return {} end
    local entries = cache[folder]
    if entries then return entries end
    entries = {}
    local file = io.open(folder .. "\\CHANGES.txt", "r")
    if file then
        local current
        for line in file:lines() do
            line = line:gsub("\r$", "")
            if line:match("^%d+[%d.]*$") then
                current = { version = line, notes = {} }
                entries[#entries + 1] = current
            elseif current and line ~= "" then
                current.notes[#current.notes + 1] = line
            end
        end
        file:close()
    end
    cache[folder] = entries
    return entries
end

local function loadSeen()
    if seen then return seen end
    seen = {}
    local file = io.open(Settings.dataPath(SEEN_FILE), "r")
    if file then
        for line in file:lines() do
            local id, version = line:match("^([%w_]+)=([%d.]+)")
            if id then seen[id] = version end
        end
        file:close()
    end
    return seen
end

local function saveSeen()
    local lines = {}
    for id, version in pairs(seen) do lines[#lines + 1] = id .. "=" .. version end
    table.sort(lines)
    Settings.writeFile(Settings.dataPath(SEEN_FILE), table.concat(lines, "\n") .. "\n")
end

function Changelog.unseen(id, version, folder)
    local known = loadSeen()[id]
    if not known then
        seen[id] = version
        saveSeen()
        return {}
    end
    local list = {}
    if not Changelog.newer(version, known) then return list end
    for _, entry in ipairs(Changelog.read(folder)) do
        if Changelog.newer(entry.version, known) and not Changelog.newer(entry.version, version) then list[#list + 1] = entry end
    end
    if #list == 0 then list[1] = { version = version, notes = {} } end
    return list
end

function Changelog.markSeen(id, version)
    loadSeen()
    if seen[id] == version then return end
    seen[id] = version
    saveSeen()
end

return Changelog

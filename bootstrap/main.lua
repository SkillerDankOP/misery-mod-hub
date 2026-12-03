local function log(message) print("[MiseryModHub] " .. message .. "\n") end

-- WHY: the Hub's status line asks players to rerun Install.cmd only when this number grows; raise it when installed copies must be replaced.
local STARTER = 1

if type(LoopInGameThreadWithDelay) ~= "function" then
    log("ERROR this UE4SS is older than 4.0.0, which MISERY Mod Hub needs; run Install.cmd again to upgrade it (starter " .. STARTER .. ")")
    return
end

pcall(os.setlocale, ".UTF8", "ctype")

local source = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("/", "\\")
local home = source:match("^(.*)\\[Ss][Cc][Rr][Ii][Pp][Tt][Ss]\\[^\\]+$")
if not home then
    log("ERROR unexpected install path " .. source)
    return
end

local HUB_ID = "MiseryModHub"
local STEAM_WAIT_ATTEMPTS = 8

local function readFile(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return text
end

local function manifestId(folder)
    local text = readFile(folder .. "\\misery-mod.lua")
    local chunk = text and load(text, "manifest", "t", {})
    local ok, manifest = false, nil
    if chunk then ok, manifest = pcall(chunk) end
    return ok and type(manifest) == "table" and manifest.id or nil
end

local function workshopFolders()
    local ugc = StaticFindObject("/Script/SteamCorePro.Default__SteamProUGC")
    if not ugc or not ugc:IsValid() then return nil end
    local ids = {}
    local ok, count = pcall(function() return ugc:GetSubscribedItems(ids, 1024, false) end)
    if not ok or type(count) ~= "number" then return nil end
    local folders = {}
    for index = 1, count do
        local found, path = pcall(function()
            local size, folder, stamp = {}, {}, {}
            if not ugc:GetItemInstallInfo(ids[index]:get(), size, folder, stamp) then return nil end
            return (folder.Folder or folder[1]):ToString()
        end)
        if found and type(path) == "string" and path ~= "" then folders[#folders + 1] = path end
    end
    return folders, count
end

local started = false

local function start(folders)
    started = true
    local core
    if readFile(home .. "\\core\\dev.txt") then core = home .. "\\core" end
    if not core then
        for _, folder in ipairs(folders) do
            if manifestId(folder) == HUB_ID then core = folder end
        end
    end
    if not core and manifestId(home .. "\\core") == HUB_ID then core = home .. "\\core" end
    if not core then
        log("ERROR hub core not found: subscribe to MISERY Mod Hub on the Workshop")
        return
    end
    local entry = core .. "\\hub\\main.lua"
    local text = readFile(entry)
    local chunk, why = text and load(text, "@" .. entry, "t", _ENV)
    if not chunk then
        log("ERROR cannot load " .. entry .. ": " .. tostring(why))
        return
    end
    local ok, problem = pcall(chunk, { home = home, core = core, workshop = folders, query = workshopFolders })
    if not ok then log("ERROR hub core failed: " .. tostring(problem)) end
end

local attempts = 0
LoopInGameThreadWithDelay(1000, function()
    if started then return end
    attempts = attempts + 1
    local folders, count = workshopFolders()
    if (folders and count > 0) or attempts >= STEAM_WAIT_ATTEMPTS then start(folders or {}) end
end)
log("bootstrap " .. home)

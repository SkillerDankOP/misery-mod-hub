local Settings = require("settings")
local Loader = require("loader")
local CrashFind = require("crashfind")

local Recovery = { crashed = false }

local FILE, EARLY_LIMIT, SETTLED_MS = "hub.session.txt", 2, 60000

local function save(stage, early)
    local lines = { "stage=" .. stage, "early=" .. early }
    for _, name in ipairs(CrashFind.crashReports()) do lines[#lines + 1] = "report=" .. name end
    Settings.writeFile(Settings.dataPath(FILE), table.concat(lines, "\n") .. "\n")
end

-- WHY: only a new crash report counts; a player who closes the game while it starts leaves the same marker
-- behind, and switching all mods off for that would be wrong.
function Recovery.begin(blamed)
    local text = Settings.readStored(Settings.dataPath(FILE))
    local early = 0
    if text then
        local known = {}
        for name in text:gmatch("report=([^\r\n]+)") do known[name] = true end
        for _, name in ipairs(CrashFind.crashReports()) do Recovery.crashed = Recovery.crashed or not known[name] end
        if Recovery.crashed and text:match("stage=(%a+)") == "starting" then early = (tonumber(text:match("early=(%d+)")) or 0) + 1 end
    end
    if blamed then early = 0 end
    if early >= EARLY_LIMIT then
        Loader.paused, early = true, 0
        print("[MiseryModHub] the game crashed twice in a row while starting; mods stay off for this session\n")
    end
    save("starting", early)
    ExecuteInGameThreadWithDelay(SETTLED_MS, function() save("running", 0) end)
end

return Recovery

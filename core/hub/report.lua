local Report = {}

local DIAGNOSTICS_FILE, RESULT_FILE, CLIPBOARD_FILE = "hub.diagnostics.txt", "hub.upload-result.txt", "hub.clipboard.txt"
local LOG_LINES, MOD_LINES, POLL_MS, UPLOAD_SECONDS = 80, 40, 500, 90
local SHARED_USERS = { public = true, default = true, ["default user"] = true, ["all users"] = true }

local deps = {}
local pending = nil
local scriptFound = nil

local function log(message) print("[MiseryModHub] " .. message .. "\n") end

local function literal(text)
    return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

local function anyCase(text)
    return (literal(text):gsub("%a", function(letter) return "[" .. letter:lower() .. letter:upper() .. "]" end))
end

local function plainEnv(name)
    local value = os.getenv(name)
    if type(value) == "string" and value ~= "" and not value:find("[%?\128-\255]") then return value end
end

local function redact(text)
    local profile = plainEnv("USERPROFILE")
    if profile then
        text = text:gsub(anyCase(profile), "%%USERPROFILE%%")
        text = text:gsub(anyCase((profile:gsub("\\", "/"))), "%%USERPROFILE%%")
    end
    text = text:gsub("(%a:[\\/][Uu][Ss][Ee][Rr][Ss][\\/])([^\\/\r\n\"]+)", function(prefix, name)
        if not SHARED_USERS[name:lower()] then return prefix .. "<user>" end
    end)
    local user = plainEnv("USERNAME")
    if user and #user >= 3 then
        local pattern = anyCase(user)
        if user:sub(1, 1):match("%w") then pattern = "%f[%w]" .. pattern end
        if user:sub(-1):match("%w") then pattern = pattern .. "%f[%W]" end
        text = text:gsub(pattern, "<user>")
    end
    return text
end

local function ue4ssFolder()
    local value = deps.ue4ssFolder
    if type(value) == "function" then
        local ok, folder = pcall(value)
        return ok and folder or nil
    end
    return value
end

local function scriptPath()
    if scriptFound ~= nil then return scriptFound or nil end
    local core = deps.context and deps.context.core
    local path = type(core) == "string" and core .. "\\install\\report.ps1" or nil
    local file = path and io.open(path, "r")
    if file then file:close() end
    scriptFound = file and path or false
    return scriptFound or nil
end

local function launch(arguments)
    local script = scriptPath()
    if not script then return false, "report.ps1 not found in the Hub folder" end
    local command = 'start "" /b powershell -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' .. script .. '" ' .. arguments
    local ok, started = pcall(os.execute, command)
    if not ok then return false, tostring(started) end
    if not started then return false, "could not start PowerShell" end
    return true
end

local function modLine(record)
    return string.format("  %s | %s | %s | %s | %s | %s | %s", tostring(record.name), tostring(record.id), tostring(record.version), tostring(record.source),
        tostring(record.status), record.enabled and "on" or "off", tostring(record.problem or record.overlap or ""))
end

local function logLine(entry)
    return string.format("  %s %s [%s] %s", entry.time, entry.severity, entry.source, entry.text)
end

local function addNote(lines, note)
    lines[#lines + 1] = "Player note:"
    note = tostring(note or ""):gsub("\r", "")
    if not note:find("%S") then
        lines[#lines + 1] = "  (none)"
        return
    end
    for line in (note .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = "  " .. line end
end

local function addSelected(lines, mods, modId)
    if not modId then return end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Selected mod (name | id | version | source | status | enabled | problem):"
    local found = false
    for _, record in ipairs(mods) do
        if record.id == modId then
            lines[#lines + 1] = modLine(record)
            found = true
        end
    end
    if not found then lines[#lines + 1] = "  " .. tostring(modId) .. " (not loaded by the Hub)" end
    lines[#lines + 1] = "Its log, newest first:"
    local entries = deps.logbook.select(function(entry) return entry.source == modId end, 0, MOD_LINES)
    if #entries == 0 then lines[#lines + 1] = "  (no lines)" end
    for _, entry in ipairs(entries) do lines[#lines + 1] = logLine(entry) end
end

local function build(note, modId)
    local loader, context = deps.loader, deps.context or {}
    local mods = loader.list()
    local version = "Hub " .. tostring(deps.version)
    if deps.api then version = version .. ", API " .. tostring(deps.api) end
    if deps.language then version = version .. ", language " .. tostring(deps.language) end
    local lines = { "MISERY Mod Hub diagnostics, " .. os.date("%Y-%m-%d %H:%M"), "" }
    addNote(lines, note)
    addSelected(lines, mods, modId)
    lines[#lines + 1] = ""
    lines[#lines + 1] = version
    lines[#lines + 1] = "Hub install: " .. tostring(context.home)
    lines[#lines + 1] = "Hub core: " .. tostring(context.core)
    lines[#lines + 1] = "UE4SS: " .. tostring(ue4ssFolder()) .. (loader.externalUe4ss() and " (override.txt, e.g. MISERY UE4SS)" or "")
    lines[#lines + 1] = "Mods Framework installed: " .. (loader.frameworkActive() and "yes" or "no")
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Mods (name | id | version | source | status | enabled | problem):"
    for _, record in ipairs(mods) do lines[#lines + 1] = modLine(record) end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Game functions hooked by more than one mod:"
    for _, line in ipairs(loader.sharedHooks()) do lines[#lines + 1] = "  " .. line end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Mod log, newest first:"
    for _, entry in ipairs(deps.logbook.recent(LOG_LINES)) do lines[#lines + 1] = logLine(entry) end
    return redact(table.concat(lines, "\n") .. "\n")
end

function Report.setup(options)
    deps = options or {}
    scriptFound = nil
end

function Report.build(note, modId)
    local ok, text = pcall(build, note, modId)
    if ok then return text end
    log("report failed: " .. tostring(text))
    return nil, tostring(text)
end

function Report.save(text)
    local ok, path, problem = pcall(function()
        local path = deps.settings.dataPath(DIAGNOSTICS_FILE)
        if deps.settings.writeFile(path, tostring(text)) then return path end
        return nil, "cannot write " .. path
    end)
    if not ok then return nil, tostring(path) end
    if path then log("diagnostics saved to " .. path) end
    return path, problem
end

function Report.open(path)
    if type(path) ~= "string" or path == "" then return false end
    local ok, started = pcall(os.execute, 'start "" notepad "' .. path .. '"')
    return ok and started and true or false
end

function Report.copy(text)
    local ok, started, problem = pcall(function()
        local path = deps.settings.dataPath(CLIPBOARD_FILE)
        if not deps.settings.writeFile(path, tostring(text)) then return false, "cannot write " .. path end
        return launch('-Copy "' .. path .. '"')
    end)
    if not ok then return false, tostring(started) end
    return started, problem
end

local function settle(state, url, problem)
    if pending == state then pending = nil end
    if state.handle then pcall(CancelDelayedAction, state.handle) end
    pcall(os.remove, state.result)
    if type(state.done) ~= "function" then return end
    local ok, why = pcall(state.done, url, problem)
    if not ok then log("report upload callback failed: " .. tostring(why)) end
end

local function poll(state)
    local text = deps.settings.readFile(state.result)
    if text and text:find("%S") then
        text = text:match("^%s*(.-)%s*$")
        if text:match("^https://%S+$") then return settle(state, text) end
        return settle(state, nil, (text:gsub("^error:%s*", "")))
    end
    if os.time() >= state.deadline then settle(state, nil, "no answer from the upload helper") end
end

local function upload(path, done)
    local state = { done = done, deadline = os.time() + UPLOAD_SECONDS }
    if pending then return settle(state, nil, "an upload is already running") end
    if type(path) ~= "string" or path == "" then return settle(state, nil, "no report file") end
    state.result = deps.settings.dataPath(RESULT_FILE)
    os.remove(state.result)
    local started, problem = launch('-Upload "' .. path .. '" -Result "' .. state.result .. '"')
    if not started then return settle(state, nil, problem) end
    pending = state
    state.handle = LoopInGameThreadWithDelay(POLL_MS, function()
        if pending ~= state then return end
        local ok, why = pcall(poll, state)
        if not ok then settle(state, nil, tostring(why)) end
    end)
    return true
end

function Report.upload(path, done)
    local ok, started = pcall(upload, path, done)
    if ok then return started == true end
    log("report upload failed: " .. tostring(started))
    if pending and pending.done == done then pending = nil end
    pcall(done, nil, tostring(started))
    return false
end

function Report.busy()
    return pending ~= nil
end

return Report

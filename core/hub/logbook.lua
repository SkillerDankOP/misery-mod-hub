local Logbook = { limit = 300, count = 0, errors = 0, entries = {} }

local TEXT_LIMIT = 400
local ERROR_WORDS = { "error", "failed", "traceback", "exception", "crash" }

local original = rawget(_G, "MiseryHubPrint") or print
rawset(_G, "MiseryHubPrint", original)

local function severityOf(text)
    local lower = text:lower()
    for _, word in ipairs(ERROR_WORDS) do
        if lower:find(word, 1, true) then return "error" end
    end
    if lower:find("warn", 1, true) or lower:find("skipped", 1, true) then return "warning" end
    return "info"
end

function Logbook.add(text, severity, source)
    text = tostring(text or ""):gsub("%s+$", "")
    if text == "" then return end
    local tag, rest = text:match("^%[([^%]]+)%]%s*(.*)$")
    if tag then source, text = source or tag, rest end
    if #text > TEXT_LIMIT then text = text:sub(1, TEXT_LIMIT - 3) .. "..." end
    severity = severity or severityOf(text)
    Logbook.count = Logbook.count + 1
    Logbook.entries[(Logbook.count - 1) % Logbook.limit + 1] = {
        time = os.date("%H:%M:%S"), source = source or "Lua", text = text, severity = severity,
    }
    if severity == "error" then Logbook.errors = Logbook.errors + 1 end
end

function Logbook.recent(limit)
    local list = {}
    local stored = math.min(Logbook.count, Logbook.limit)
    for offset = 0, math.min(stored, limit or stored) - 1 do
        list[#list + 1] = Logbook.entries[(Logbook.count - 1 - offset) % Logbook.limit + 1]
    end
    return list
end

function Logbook.select(match, offset, limit)
    local list, found = {}, 0
    local stored = math.min(Logbook.count, Logbook.limit)
    for index = 0, stored - 1 do
        local entry = Logbook.entries[(Logbook.count - 1 - index) % Logbook.limit + 1]
        if entry and (not match or match(entry)) then
            found = found + 1
            if found > offset and #list < limit then list[#list + 1] = entry end
        end
    end
    return list, found
end

local COST_WINDOW = 5
local costs = {}

local function costOf(source)
    local cost = costs[source]
    if not cost then
        cost = { spent = 0, peak = 0, since = os.clock(), rate = 0, longest = 0, reported = -100 }
        costs[source] = cost
    end
    return cost
end

local function charge(cost, spent)
    cost.spent = cost.spent + spent
    if spent > cost.peak then cost.peak = spent end
    local now = os.clock()
    local window = now - cost.since
    if window >= COST_WINDOW then
        cost.rate, cost.longest, cost.reported = cost.spent / window * 1000, cost.peak * 1000, now
        cost.spent, cost.peak, cost.since = 0, 0, now
    end
end

function Logbook.cost(source)
    local cost = costs[source]
    if not cost then return nil end
    if os.clock() - cost.reported > COST_WINDOW * 2 then return 0, 0 end
    return cost.rate, cost.longest
end

function Logbook.guard(source, callback)
    local cost = costOf(source)
    local function finish(started, ok, ...)
        charge(cost, os.clock() - started)
        if not ok then
            local problem = ...
            pcall(Logbook.add, tostring(problem), "error", source)
            error(problem, 0)
        end
        return ...
    end
    return function(...) return finish(os.clock(), pcall(callback, ...)) end
end

_G.print = function(...)
    original(...)
    local parts = table.pack(...)
    for index = 1, parts.n do parts[index] = tostring(parts[index]) end
    pcall(Logbook.add, table.concat(parts, " ", 1, parts.n))
end

return Logbook

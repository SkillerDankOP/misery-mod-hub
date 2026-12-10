-- License: derived from MiseryKit 2.0.0 (https://github.com/chevhuichik/MiseryKit), MIT License.
-- License: Copyright (c) 2026 chevhuichik
-- License: Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
-- License: associated documentation files (the "Software"), to deal in the Software without restriction, including
-- License: without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- License: copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the
-- License: following conditions: The above copyright notice and this permission notice shall be included in all
-- License: copies or substantial portions of the Software.
-- License: THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
-- License: LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO
-- License: EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN
-- License: AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE
-- License: OR OTHER DEALINGS IN THE SOFTWARE.
local Kit = {
    VERSION = 200,
    VERSION_TEXT = "2.0.0",
    LIMITS = { errors = 10, slowMs = 40, slowRuns = 8, instructions = 5e6, budgetMs = 6, queue = 256 },
}

local function IsKit(src)
    return type(src) == "string" and (src:find("shared[/\\]MiseryKit[/\\%.]") ~= nil or src:find("^@MiseryKit[/\\%.]") ~= nil)
end
Kit.IsKitSource = IsKit

function Kit.V(o) return o ~= nil and type(o) ~= "boolean" and type(o) ~= "number" and o.IsValid ~= nil and o:IsValid() end
local V = Kit.V

local function Shared(key)
    local ok, v = pcall(function() return ModRef:GetSharedVariable(key) end)
    if ok then return v end
end
local function SetShared(key, v) pcall(function() ModRef:SetSharedVariable(key, v) end) end
Kit.Shared, Kit.SetShared = Shared, SetShared

local function Print(s) print(s .. "\n") end
Kit.Print = Print

local Mod = {}
Mod.__index = Mod
Kit.ModClass = Mod

local function Dummy(name)
    local d
    d = setmetatable({ name = name, title = name, Dir = Kit.Hub.folder, Log = function() end, Debug = function() end,
        Get = function(_, _, default) return default end, Keys = function() return {} end },
        { __index = function() return function() return d end end })
    d.Settings = d
    return d
end

local function Here()
    local src = debug.getinfo(3, "S")
    return src and src.source or "?"
end

function Kit.Mod(name, opts)
    opts = opts or {}
    assert(type(name) == "string" and name:match("^[%w_%-]+$"), "Kit.Mod: name must be the mod's folder name")
    local hub = Kit.Hub
    if opts.needs and Kit.VERSION < opts.needs then
        Print(string.format("[%s] needs MiseryKit %d.%d or newer, the Hub provides %s; the mod stays off.",
            hub.id, opts.needs // 100, opts.needs % 100 // 10, Kit.VERSION_TEXT))
        return Dummy(name)
    end
    local self = setmetatable({
        name = name, title = Kit.Text(opts.title) or name, opts = opts, Dir = hub.folder,
        steps = {}, hooks = {}, queue = {}, worldFns = {}, playerFns = {}, settingFns = {},
        depth = 0, first = 1,
    }, Mod)
    self.Log = function(s) Print("[" .. hub.id .. "] " .. tostring(s)) end
    self.Debug = function(s) if self.debug then self.Log(s) end end
    self.debug = opts.debug == true
    hub.describe(opts)

    local key, me = "MiseryKit/mod/" .. name, Here()
    local other = Shared(key)
    if type(other) == "string" and other ~= me then
        self.Log("WARNING: another copy of this mod is running from " .. other .. "; remove one of them")
    end
    SetShared(key, me)

    self.Settings = { Poll = function() end }
    if opts.config then
        local ok, s = pcall(Kit.Config.New, {
            title = opts.title or name, config = opts.config, settings = opts.settings or {},
            description = opts.description, version = opts.version, author = opts.author,
            onChange = function(k, new, old) self:Changed(k, new, old) end,
        })
        if ok and type(s) == "table" then self.Settings = s
        else self.Log("settings off (" .. tostring(s) .. "), defaults used") end
    end

    local f = io.open(hub.stepPath, "w")
    if f then f:setvbuf("no") end
    self.stepFile = f
    hub.onUnload(function() if self.stepFile then pcall(self.stepFile.close, self.stepFile); self.stepFile = nil end end)
    LoopInGameThreadWithDelay(opts.tickMs or 50, function()
        local ok, err = pcall(self.Tick, self)
        if not ok then
            self.tickErrors = (self.tickErrors or 0) + 1
            if self.tickErrors <= 3 then self.Log("tick error: " .. tostring(err)) end
        end
        return false
    end)
    return self
end

function Mod:Mark(s)
    local f = self.stepFile
    if not f then return end
    pcall(function() f:seek("set"); f:write(string.format("%-48s %12.3f\n", s, os.clock())) end)
end

function Mod:Run(label, fn, ...)
    self.depth = self.depth + 1
    local outer = self.label
    self.label = label
    self:Mark(label)
    if self.depth == 1 then
        self.runaway = false
        local limit = Kit.LIMITS.instructions
        local function Stop()
            if IsKit(debug.getinfo(2, "S").source) then return end
            error("runaway: more than " .. math.floor(limit) .. " Lua instructions", 2)
        end
        debug.sethook(function()
            if IsKit(debug.getinfo(2, "S").source) then return end
            if not self.runaway then self.runaway = true; debug.sethook(Stop, "", 1) end
            Stop()
        end, "", limit)
    end
    local t0 = os.clock()
    local ok, err = pcall(fn, ...)
    local ms = (os.clock() - t0) * 1000
    self.depth = self.depth - 1
    self.label = outer
    if self.depth == 0 then debug.sethook(); self:Mark("idle") else self:Mark(outer) end
    return ok, err, ms, self.depth == 0 and self.runaway
end

local function Judge(self, s, ok, err, ms, runaway)
    if runaway then
        s.off = true
        self.Log(s.name .. " switched off: endless loop (" .. tostring(err) .. ")")
    elseif not ok then
        s.errors = s.errors + 1
        if s.errors <= 3 then self.Log(s.name .. " error: " .. tostring(err)) end
        if s.errors >= Kit.LIMITS.errors then
            s.off = true
            self.Log(s.name .. " switched off after " .. s.errors .. " errors; the rest of the mod keeps running")
        end
    elseif ms > Kit.LIMITS.slowMs then
        s.slow = s.slow + 1
        if s.slow >= Kit.LIMITS.slowRuns then
            s.off = true
            self.Log(string.format("%s switched off: %d runs in a row over %d ms (last %.0f ms)", s.name, s.slow, Kit.LIMITS.slowMs, ms))
        end
    else
        s.slow = 0
    end
end
Kit.Judge = Judge

local Step = {}
Step.__index = Step
function Step:Off() self.paused = true end
function Step:On() self.paused = false; self.off = false; self.errors = 0; self.slow = 0 end
function Mod:Every(seconds, name, fn)
    if type(name) == "function" and fn == nil then name, fn = "step " .. (#self.steps + 1), name end
    if type(seconds) ~= "number" or type(fn) ~= "function" then
        error("Every/After(seconds, name, fn): got " .. type(seconds) .. ", " .. type(name) .. ", " .. type(fn), 3)
    end
    name = tostring(name)
    local s = setmetatable({ name = name, every = seconds, fn = fn, at = 0, errors = 0, slow = 0, off = false }, Step)
    self.steps[#self.steps + 1] = s
    return s
end
function Mod:After(seconds, name, fn)
    local s = self:Every(0, name, fn)
    s.at, s.once = os.clock() + seconds, true
    return s
end

function Mod:OnWorld(fn) self.worldFns[#self.worldFns + 1] = fn end
function Mod:OnPlayer(fn) self.playerFns[#self.playerFns + 1] = fn end
function Mod:OnSettings(fn) self.settingFns[#self.settingFns + 1] = fn end
function Mod:Changed(k, new, old)
    for _, fn in ipairs(self.settingFns) do
        local ok, err = self:Run("settings", fn, k, new, old)
        if not ok then self.Log("settings handler error: " .. tostring(err)) end
    end
end

function Mod:Hook(path, fn, opts)
    local h = { path = path, fn = fn, post = opts and opts.post, bound = false, errors = 0 }
    self.hooks[#self.hooks + 1] = h
    self.hookAt = nil
    return h
end
function Mod:OnHook(path, capture, handler)
    local mod = self
    local label = "hook " .. (path:match(":(.+)$") or path)
    return self:Hook(path, function(ctx, ...)
        local args = capture and table.pack(capture(ctx, ...)) or { n = 0 }
        if capture and args[1] == nil and args.n <= 1 then return end
        local q = mod.queue
        if #q >= Kit.LIMITS.queue then table.remove(q, 1) end
        q[#q + 1] = { label = label, fn = handler, args = args }
    end)
end

local function BindHooks(self)
    for _, h in ipairs(self.hooks) do
        if not h.bound then
            local cb = function(ctx, ...)
                if h.errors >= Kit.LIMITS.errors then return end
                local ok, err = self:Run("hook " .. (h.path:match(":(.+)$") or h.path), h.fn, ctx, ...)
                if not ok then
                    h.errors = h.errors + 1
                    if h.errors <= 3 then self.Log("hook error: " .. tostring(err)) end
                    if h.errors == Kit.LIMITS.errors then self.Log("hook " .. h.path .. " ignored from now on") end
                end
            end
            if h.post then
                h.bound = pcall(RegisterHook, h.path, function() end, cb)
            else
                h.bound = pcall(RegisterHook, h.path, cb)
            end
            if h.bound then self.Debug("hooked " .. h.path) end
        end
    end
end

local function Drain(self, t0)
    local q = self.queue
    if #q == 0 then return end
    self.queue = {}
    local budget = Kit.LIMITS.budgetMs / 2000
    for i, c in ipairs(q) do
        if os.clock() - t0 > budget then
            for j = #q, i, -1 do table.insert(self.queue, 1, q[j]) end
            return
        end
        local ok, err = self:Run(c.label, c.fn, table.unpack(c.args, 1, c.args.n))
        if not ok then self.Log(c.label .. " error: " .. tostring(err)) end
    end
end

local function Watch(self)
    local got, wa = pcall(function() local w = Kit.World(); return V(w) and w:GetAddress() or nil end)
    if got and wa ~= self.world then
        self.world, self.pawn = wa, nil
        for _, fn in ipairs(self.worldFns) do
            local ok, err = self:Run("world change", fn)
            if not ok then self.Log("world change error: " .. tostring(err)) end
        end
    end
    if #self.playerFns == 0 then return end
    local pawn = Kit.Pawn()
    local pa = pawn and pawn:GetAddress() or nil
    if pa ~= self.pawn then
        self.pawn = pa
        if pawn then
            for _, fn in ipairs(self.playerFns) do
                local ok, err = self:Run("player", fn, pawn)
                if not ok then self.Log("player handler error: " .. tostring(err)) end
            end
        end
    end
end

function Mod:Tick()
    local t0 = os.clock()
    pcall(function() self.Settings:Poll() end)
    if not self.hookAt or t0 - self.hookAt > 2 then self.hookAt = t0; pcall(BindHooks, self) end
    pcall(Watch, self)
    if self.input then pcall(self.input.Poll, self.input) end
    Drain(self, t0)
    if (self.spent or 0) > 32 then
        local keep = {}
        for _, s in ipairs(self.steps) do if not (s.once and s.at == math.huge) then keep[#keep + 1] = s end end
        self.steps, self.spent, self.first = keep, 0, 1
    end
    local n, budget = #self.steps, Kit.LIMITS.budgetMs / 1000
    if n == 0 then return end
    local start = self.first
    self.first = start % n + 1
    for i = 0, n - 1 do
        if os.clock() - t0 > budget then return end
        local s = self.steps[(start + i - 1) % n + 1]
        local now = os.clock()
        if not s.off and not s.paused and now >= s.at + s.every then
            s.at = s.once and math.huge or now
            if s.once then self.spent = (self.spent or 0) + 1 end
            Judge(self, s, self:Run(s.name, s.fn, now))
        end
    end
end

return Kit

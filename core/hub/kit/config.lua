-- SPDX-License-Identifier: MIT (derived from MiseryKit 2.0.0, Copyright (c) 2026 chevhuichik; notice in core.lua)
return function(Kit)
    local C = {}
    Kit.Config = C
    C.POLL_SECONDS = 2

    local function Plain(v)
        if type(v) ~= "table" then return v end
        if v.ru ~= nil then return v.ru end
        if v.en ~= nil then return v.en end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        return v[keys[1]]
    end
    C.Plain = Plain

    local function Trim(s) return (s:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")) end
    local function Lines(text)
        local out = {}
        for line in ((text or ""):gsub("\r", "") .. "\n"):gmatch("(.-)\n") do out[#out + 1] = line end
        if out[#out] == "" then out[#out] = nil end
        return out
    end
    local function OneLine(s) return (tostring(s):gsub("[\r\n]+", " "):gsub("[ \t\r\n]+", " ")) end

    function C.Format(v)
        if type(v) == "boolean" then return v and "true" or "false" end
        if type(v) == "number" then
            if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
            return (string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
        end
        return tostring(v)
    end

    function C.Convert(kind, raw, fallback)
        if raw == nil then return fallback end
        if kind == "bool" then
            local l = raw:lower()
            if l == "true" or l == "1" or l == "on" or l == "yes" then return true end
            if l == "false" or l == "0" or l == "off" or l == "no" then return false end
            return fallback
        elseif kind == "number" then
            local n = tonumber(raw)
            if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback end
            return n
        end
        return raw
    end

    local function Raw(path)
        local f = io.open(path, "r")
        if not f then return nil end
        local t = f:read("a")
        f:close()
        return t
    end
    local function ReadText(path) return Raw(path) or Raw(path .. ".bak") end
    C.ReadText = ReadText

    function C.WriteText(path, text)
        local tmp = path .. ".tmp"
        local f = io.open(tmp, "wb")
        if not f then return false end
        f:write(text)
        f:close()
        if Raw(path) == nil then
            if not os.rename(tmp, path) then return false end
            os.remove(path .. ".bak")
            return true
        end
        local bak = path .. ".bak"
        os.remove(bak)
        if not os.rename(path, bak) then os.remove(tmp); return false end
        if not os.rename(tmp, path) then os.rename(bak, path); return false end
        os.remove(bak)
        return true
    end

    function C.ReadValues(path)
        local text = ReadText(path)
        if not text then return nil end
        local values, order = {}, {}
        for _, line in ipairs(Lines(text)) do
            local k, v = line:match("^[ \t\r\n]*([%w_]+)[ \t\r\n]*=[ \t\r\n]*(.-)[ \t\r\n]*$")
            if k then
                v = Trim((v:gsub("[ \t\r\n];.*$", "")))
                if values[k] == nil then order[#order + 1] = k; values[k] = v end
            end
        end
        return values, text, order
    end

    function C.Bump()
        local n = Kit.Shared("MISERY_ConfigWrites")
        Kit.SetShared("MISERY_ConfigWrites", (type(n) == "number" and n or 0) + 1)
    end

    function C.WriteValue(path, key, value)
        local text = ReadText(path)
        if not text then return false end
        local out, done = {}, false
        for _, line in ipairs(Lines(text)) do
            local k = line:match("^[ \t\r\n]*([%w_]+)[ \t\r\n]*=")
            if k == key and not done then
                line = key .. "=" .. C.Format(value) .. (line:match("([ \t\r\n];.*)$") or "")
                done = true
            end
            out[#out + 1] = line
        end
        if not done then out[#out + 1] = key .. "=" .. C.Format(value) end
        if not C.WriteText(path, table.concat(out, "\n") .. "\n") then return false end
        C.Bump()
        return true
    end

    local function Flatten(list)
        local out, order, cur, n = {}, {}, nil, 0
        local function Walk(l)
            for _, s in ipairs(l) do
                if type(s) == "table" and s.key == nil and s.category and #s == 0 then cur = s.category
                elseif type(s) == "table" and s.key == nil then
                    local saved = cur
                    cur = s.category or cur
                    Walk(s)
                    cur = saved
                elseif type(s) == "table" then
                    local c = {}
                    for k, v in pairs(s) do c[k] = v end
                    c.category = s.category or cur
                    if c.category then
                        local plain = Plain(c.category)
                        if not order[plain] then n = n + 1; order[plain] = n end
                        c.categoryOrder = order[plain]
                    end
                    out[#out + 1] = c
                end
            end
        end
        Walk(list)
        return out
    end
    C.Flatten = Flatten

    local Obj = {}
    Obj.__index = Obj

    function C.New(o)
        local config, settings = o.config, Flatten(o.settings or {})
        for index, s in ipairs(settings) do s.index = index end
        table.sort(settings, function(a, b)
            local ca, cb = a.categoryOrder or 0, b.categoryOrder or 0
            if ca ~= cb then return ca < cb end
            return a.index < b.index
        end)
        local schema = { title = OneLine(Kit.Text(o.title)) }
        local shown, defaults = {}, {}
        for _, s in ipairs(settings) do
            local default = config[s.key]
            local kind = s.type or (type(default) == "boolean" and "bool") or type(default)
            local entry
            if kind == "bool" and type(default) == "boolean" then
                entry = { type = "toggle", default = default }
            elseif kind == "number" and type(default) == "number" then
                entry = { type = "number", default = default, min = s.min, max = s.max, step = s.step }
            end
            if entry and type(s.key) == "string" and s.key:match("^[%w_]+$") then
                entry.key = s.key
                entry.label = OneLine(Kit.Text(s.label) or s.key)
                if s.category then entry.group = OneLine(Kit.Text(s.category)) end
                if s.help then entry.description = OneLine(Kit.Text(s.help)) end
                schema[#schema + 1] = entry
                shown[s.key], defaults[s.key] = entry, default
            end
        end
        local handle = #schema > 0 and Kit.Hub.settings(schema) or nil
        local self = setmetatable({ config = config, handle = handle, shown = shown, defaults = defaults }, Obj)
        if handle then
            for key in pairs(shown) do
                local value = handle[key]
                if value ~= nil then config[key] = value end
            end
            handle.onChange(function(changed)
                for _, key in ipairs(changed) do
                    if shown[key] then
                        local old, new = config[key], handle[key]
                        if new ~= old then
                            config[key] = new
                            if o.onChange then pcall(o.onChange, key, new, old) end
                        end
                    end
                end
            end)
        end
        return self
    end

    function Obj:Poll() end
    function Obj:Get(key) return self.config[key] end
    function Obj:Set(key, value)
        if self.handle and self.shown[key] then return self.handle.set(key, value) end
        self.config[key] = value
        return true
    end
    function Obj:Reset(key)
        local count = 0
        for name, default in pairs(self.defaults) do
            if (key == nil or key == name) and self.config[name] ~= default and self:Set(name, default) then count = count + 1 end
        end
        return count
    end
end

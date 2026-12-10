-- SPDX-License-Identifier: MIT (derived from MiseryKit 2.0.0, Copyright (c) 2026 chevhuichik; notice in core.lua)
return function(Kit)
    local V = Kit.V
    local UEHelpers = require("UEHelpers")
    local rawFind = StaticFindObject
    Kit.MISS_HOLD = 10
    local missed, missCount, told = {}, 0, {}

    local function Tell(kind, path)
        if told[path] then return end
        told[path] = true
        Kit.Print("[" .. Kit.Hub.id .. "] " .. kind .. ": " .. path)
    end

    function Kit.Find(path, ...)
        if type(path) ~= "string" or select("#", ...) > 0 then return rawFind(path, ...) end
        local m = missed[path]
        if m and os.clock() - m.t < Kit.MISS_HOLD then return m.o end
        local t0 = os.clock()
        local o = rawFind(path)
        if V(o) then
            missed[path] = nil
            if os.clock() - t0 >= 0.002 then Tell("slow lookup (scan?)", path) end
            return o
        end
        if missCount > 400 then missed, missCount, told = {}, 0, {} end
        if not m then missCount = missCount + 1 end
        missed[path] = { t = os.clock(), o = o }
        Tell("lookup miss (object scan)", path)
        return o
    end
    StaticFindObject = Kit.Find

    local statics = {}
    function Kit.Static(path)
        if not V(statics[path]) then statics[path] = Kit.Find(path) end
        return V(statics[path]) and statics[path] or nil
    end
    function Kit.GS() return Kit.Static("/Script/Engine.Default__GameplayStatics") end
    function Kit.KSL() return Kit.Static("/Script/Engine.Default__KismetSystemLibrary") end
    function Kit.KML() return Kit.Static("/Script/Engine.Default__KismetMathLibrary") end
    function Kit.KMatL() return Kit.Static("/Script/Engine.Default__KismetMaterialLibrary") end
    function Kit.WBL() return Kit.Static("/Script/UMG.Default__WidgetBlueprintLibrary") end
    function Kit.Class(path) return Kit.Static(path) end

    local missAt = {}
    function Kit.Asset(path)
        if missAt[path] and os.clock() - missAt[path] < 10 then return nil end
        local o
        pcall(function()
            local pkg, name = path:match("^(.-)%.([^%.]+)$")
            o = Kit.Static("/Script/AssetRegistry.Default__AssetRegistryHelpers"):GetAsset({
                PackageName = UEHelpers.FindOrAddFName(pkg), AssetName = UEHelpers.FindOrAddFName(name) })
        end)
        if not V(o) then pcall(function() o = LoadAsset(path) end) end
        if not V(o) then o = Kit.Find(path) end
        missAt[path] = not V(o) and os.clock() or nil
        return V(o) and o or nil
    end

    function Kit.PathOf(o)
        local n = o:GetFullName()
        return n:match("^%S+%s+(.+)$") or n
    end
end

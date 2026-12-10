-- SPDX-License-Identifier: MIT (derived from MiseryKit 2.0.0, Copyright (c) 2026 chevhuichik; notice in core.lua)
return function(Kit)
    local V = Kit.V
    local UEHelpers = require("UEHelpers")
    local NO_COLOR = { R = 0, G = 0, B = 0, A = 0 }

    local cached = {}
    local function lookup(key, find)
        local object = cached[key]
        if V(object) then return object end
        local ok, found = pcall(find)
        cached[key] = ok and V(found) and found or nil
        return cached[key]
    end
    function Kit.World() return lookup("world", UEHelpers.GetWorld) end
    function Kit.PC() return lookup("pc", UEHelpers.GetPlayerController) end
    function Kit.Pawn()
        local pc = Kit.PC()
        local p = pc and pc.Pawn
        return V(p) and p or nil
    end
    function Kit.Alive(o) return V(o) end
    function Kit.HUD()
        local pc = Kit.PC()
        local h = pc and pc.PlayerHUD
        return V(h) and h or nil
    end
    function Kit.Inventory()
        local pc = Kit.PC()
        local inv = pc and pc.BP_PlayerInventory
        return V(inv) and inv or nil
    end
    function Kit.InventoryClosed()
        local inv = Kit.Inventory()
        if not inv then return nil end
        local ok, open = pcall(function() return inv.InventoryOpen end)
        if not ok then return nil end
        return open ~= true
    end

    function Kit.Camera(pawn)
        pawn = pawn or Kit.Pawn()
        if not pawn then return nil end
        local ok, c = pcall(function() return pawn.FirstPersonCamera end)
        if ok and V(c) then return c end
        local key, any = pawn:GetAddress(), nil
        for _, cam in ipairs(FindAllOf("CameraComponent") or {}) do
            if V(cam) then
                local owner = cam:GetOwner()
                if V(owner) and owner:GetAddress() == key then
                    if cam:GetFName():ToString():find("FirstPerson", 1, true) then return cam end
                    any = any or cam
                end
            end
        end
        return any
    end

    function Kit.Trace(ctx, a, b, ignore, complex)
        local hit = {}
        local ok, got = pcall(function()
            return Kit.KSL():LineTraceSingle(ctx or Kit.World(), a, b, 0, complex == true, ignore or {}, 0, hit, true, NO_COLOR, NO_COLOR, 0)
        end)
        if ok and got then return hit end
    end

    function Kit.NetMode()
        local w = Kit.World()
        local ok, m = pcall(function() return Kit.KSL():IsServer(w) end)
        if not ok then return "solo" end
        if not m then return "guest" end
        local players = 0
        for _, pc in ipairs(FindAllOf("BP_SGKController_C") or {}) do if V(pc) then players = players + 1 end end
        return players > 1 and "host" or "solo"
    end
    function Kit.IsHost()
        local pc = Kit.PC()
        local ok, h = pcall(function() return pc:HasAuthority() end)
        return pc ~= nil and ok and h == true
    end
    function Kit.IsGuest() return Kit.PC() ~= nil and not Kit.IsHost() end

    function Kit.Lang() return Kit.Hub.language or "en" end
    function Kit.Text(t)
        if type(t) ~= "table" then return t end
        local v = t[Kit.Lang()]
        if v == nil then v = t.en end
        if v == nil then
            local keys = {}
            for k in pairs(t) do keys[#keys + 1] = tostring(k) end
            table.sort(keys)
            v = t[keys[1]]
        end
        return v
    end

    function Kit.Clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
    function Kit.Lerp(a, b, k) return a + (b - a) * Kit.Clamp(k, 0, 1) end
    function Kit.Wrap(deg) return (deg + 180) % 360 - 180 end
    function Kit.Dist(a, b)
        local dx, dy, dz = a.X - b.X, a.Y - b.Y, (a.Z or 0) - (b.Z or 0)
        return math.sqrt(dx * dx + dy * dy + dz * dz)
    end
    function Kit.Approach(cur, target, halfLife, dt)
        if halfLife <= 0 then return target end
        return target + (cur - target) * 0.5 ^ (dt / halfLife)
    end

    Kit.LENS_UI = "/Game/Mods/BetterSnow/M_BodycamFishUI.M_BodycamFishUI"
    function Kit.Lens(hud)
        hud = hud or Kit.HUD()
        local cp = V(hud) and hud.HUDCanvasPanel
        if not V(cp) then return nil end
        for i = 0, cp:GetChildrenCount() - 1 do
            local w = cp:GetChildAt(i)
            if V(w) and w:GetFName():ToString() == "MiseryLens" then
                local inner = w:GetChildAt(0)
                if V(inner) then return w, inner end
            end
        end
        local base = Kit.Asset(Kit.LENS_UI)
        if not base then return nil end
        local rb = StaticConstructObject(Kit.Find("/Script/UMG.RetainerBox"), hud.WidgetTree, FName("MiseryLens"))
        local inner = StaticConstructObject(Kit.Find("/Script/UMG.CanvasPanel"), hud.WidgetTree)
        rb:SetEffectMaterial(base); rb:SetTextureParameter(FName("Texture")); rb:SetRetainRendering(false)
        rb:SetContent(inner)
        rb:SetVisibility(3); inner:SetVisibility(3)
        local slot = cp:AddChildToCanvas(rb)
        slot:SetZOrder(-5)
        slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
        slot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
        return rb, inner
    end
    function Kit.LensCanvas(hud)
        hud = hud or Kit.HUD()
        local ok, _, inner = pcall(Kit.Lens, hud)
        if ok and V(inner) then return inner end
        return V(hud) and hud.HUDCanvasPanel or nil
    end
end

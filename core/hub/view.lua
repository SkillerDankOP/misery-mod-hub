local MiseryUI = require("MiseryUI")
local Layout = require("layout")

local View = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local COLLAPSED, PASS_THROUGH, LEFT = 1, 3, 0
local BASE_SHARE, PAD_FONTS, FALLBACK_SIZE = 0.72, 0.8, 16
local STEPS = { small = 0.8, body = 1, heading = 1.25, large = 2 }
local SHADOW_OFFSET, SHADOW_COLOR = { X = 1, Y = 1 }, { R = 0, G = 0, B = 0, A = 0.85 }

local TONES = {
    text = { R = 1, G = 1, B = 1, A = 0.88 },
    dim = { R = 1, G = 1, B = 1, A = 0.6 },
    heading = { R = 0.85, G = 0.82, B = 0.72, A = 1 },
    warning = { R = 0.95, G = 0.72, B = 0.3, A = 1 },
    danger = { R = 0.95, G = 0.38, B = 0.3, A = 1 },
    good = { R = 0.55, G = 0.82, B = 0.45, A = 1 },
    info = { R = 0.5, G = 0.76, B = 0.95, A = 1 },
}
local STRONG = {
    text = { R = 1, G = 1, B = 1, A = 1 },
    dim = { R = 1, G = 1, B = 1, A = 0.85 },
    heading = { R = 1, G = 0.95, B = 0.78, A = 1 },
    warning = { R = 1, G = 0.82, B = 0.4, A = 1 },
    danger = { R = 1, G = 0.52, B = 0.45, A = 1 },
    good = { R = 0.68, G = 0.95, B = 0.58, A = 1 },
    info = { R = 0.65, G = 0.87, B = 1, A = 1 },
}

local options = { size = 1, strong = false, revision = 0 }
local source = { hud = nil, block = nil }

function View.configure(size, strong)
    if options.size == size and options.strong == strong then return end
    options.size, options.strong, options.revision = size, strong, options.revision + 1
end

function View.color(tone)
    local set = options.strong and STRONG or TONES
    local color = set[tone] or set.text
    return { R = color.R, G = color.G, B = color.B, A = color.A }
end

function View.tones()
    local names = {}
    for name in pairs(TONES) do names[#names + 1] = name end
    table.sort(names)
    return names
end

local function firstText(root)
    local pending, first = { root }, 1
    while pending[first] do
        local widget = pending[first]
        first = first + 1
        if MiseryUI.className(widget) == "TextBlock" then return widget end
        for _, child in ipairs(MiseryUI.children(widget)) do pending[#pending + 1] = child end
    end
end

local function template(hud)
    local address = hud:GetAddress()
    if source.hud == address and valid(source.block) then return source.block end
    local named = try(function() return hud.BP_ItemName end)
    local root = valid(named) and MiseryUI.treeRoot(named)
    local block = root and firstText(root)
    if not valid(block) then return nil end
    source.hud, source.block = address, block
    return block
end

local function fontState(block)
    local font = MiseryUI.structValue(block, "Font", "font")
    local object = font and try(function() return font.FontObject end)
    return valid(object) and object:GetAddress() or 0, font and font.Size or FALLBACK_SIZE
end

local function styleText(block, model, step, plain)
    MiseryUI.copyStyle(block, model)
    MiseryUI.setText(block, "")
    local font = MiseryUI.structValue(block, "Font", "font")
    pcall(function()
        block:SetVisibility(PASS_THROUGH)
        block:SetJustification(LEFT)
        if plain then
            block:SetShadowOffset(SHADOW_OFFSET)
            block:SetShadowColorAndOpacity(SHADOW_COLOR)
        end
        if font then
            font.Size = math.max(1, math.floor(font.Size * BASE_SHARE * options.size * (STEPS[step] or 1) + 0.5))
            block:SetFont(font)
        end
    end)
end

local function build(hud, model, plain)
    local box = MiseryUI.make(hud, "VerticalBox")
    if not valid(box) then return nil end
    pcall(function() box:SetVisibility(PASS_THROUGH) end)
    local object, size = fontState(model)
    local built = { hud = hud, address = hud:GetAddress(), box = box, plate = box, model = model, object = object, size = size, revision = options.revision, plain = plain, rows = {} }
    if not plain then
        local pad = size * BASE_SHARE * options.size * PAD_FONTS
        built.plate = MiseryUI.surface(hud, box, { Left = pad * 1.5, Top = pad, Right = pad * 1.5, Bottom = pad })
        if not valid(built.plate) then return nil end
    end
    return built
end

local function stale(built, hud)
    if built.address ~= hud:GetAddress() or built.revision ~= options.revision or not valid(built.plate) or not valid(built.model) then return true end
    local object, size = fontState(built.model)
    return object ~= built.object or size ~= built.size
end

local function rowAt(built, index, step)
    local entry = built.rows[index]
    if entry and valid(entry.block) then
        if entry.step ~= step then
            entry.step, entry.text, entry.tone = step, nil, nil
            styleText(entry.block, built.model, step, built.plain)
        end
        return entry
    end
    local block = MiseryUI.make(built.hud, "TextBlock")
    if not valid(block) then return nil end
    styleText(block, built.model, step, built.plain)
    local slot = try(function() return built.box:AddChildToVerticalBox(block) end)
    if valid(slot) then pcall(function() slot:SetHorizontalAlignment(LEFT) end) end
    entry = { block = block, step = step, shown = true }
    built.rows[index] = entry
    return entry
end

local function fill(built, rows, usual)
    for index, row in ipairs(rows) do
        local text, tone, step = row, "text", usual
        if type(row) == "table" then text, tone, step = row.text, row.tone or "text", row.step or usual end
        local entry = rowAt(built, index, step)
        if entry then
            text = tostring(text)
            if entry.text ~= text then
                entry.text = text
                MiseryUI.setText(entry.block, text)
            end
            if entry.tone ~= tone then
                entry.tone = tone
                pcall(function() entry.block:SetColorAndOpacity({ SpecifiedColor = View.color(tone), ColorUseRule = 0 }) end)
            end
            if not entry.shown then
                entry.shown = true
                pcall(function() entry.block:SetVisibility(PASS_THROUGH) end)
            end
        end
    end
    for index = #rows + 1, #built.rows do
        local entry = built.rows[index]
        if entry.shown and valid(entry.block) then
            entry.shown = false
            pcall(function() entry.block:SetVisibility(COLLAPSED) end)
        end
    end
end

function View.panel(place, spec)
    local plain = spec.frame == false
    local built
    local handle = { visible = place.visible, allowed = place.allowed, cycle = place.cycle }

    local function drop()
        place.detach()
        if built and valid(built.plate) then pcall(function() built.plate:RemoveFromParent() end) end
        built = nil
    end

    function handle.show(rows)
        assert(type(rows) == "table", "Hub.view panel.show needs a list of rows")
        local hud = Layout.screen().hud
        if not valid(hud) then return false end
        if built and stale(built, hud) then drop() end
        if not built then
            local model = template(hud)
            built = model and build(hud, model, plain)
        end
        if not built or not place.attach(hud, built.plate) then return false end
        fill(built, rows, STEPS[spec.step] and spec.step or "body")
        return place.show(#rows > 0)
    end

    function handle.hide() place.show(false) end

    function handle.remove()
        drop()
        place.remove()
    end

    function handle.debug()
        local texts = {}
        for _, entry in ipairs(built and built.rows or {}) do
            if entry.shown then texts[#texts + 1] = entry.text end
        end
        return { built = built ~= nil, visible = place.visible(), rows = texts }
    end

    return handle
end

return View

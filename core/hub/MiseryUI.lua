local MiseryUI = {}

local function valid(object)
    if object == nil then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end
MiseryUI.valid = valid

local function try(fn)
    local ok, result = pcall(fn)
    if ok then return result end
end
MiseryUI.try = try

local function className(object)
    if not valid(object) then return "" end
    local class = try(function() return object:GetClass() end)
    return valid(class) and (try(function() return class:GetFName():ToString() end) or "") or ""
end
MiseryUI.className = className

local function nameOf(object)
    if not valid(object) then return "" end
    return try(function() return object:GetFName():ToString() end) or ""
end
MiseryUI.nameOf = nameOf

local NATIVE = {
    Border = true, SizeBox = true, ScaleBox = true, TextBlock = true, RichTextBlock = false, Image = true, Button = true,
    Spacer = true, VerticalBox = true, HorizontalBox = true, Overlay = true, ScrollBox = true, CanvasPanel = true,
    WidgetSwitcher = true, UniformGridPanel = true, GridPanel = true, WrapBox = true, NamedSlot = true, InvalidationBox = true,
    RetainerBox = false, SafeZone = true, BackgroundBlur = true, CheckBox = false, ProgressBar = true,
    Slider = true, EditableTextBox = true,
}

function MiseryUI.make(outer, class)
    local object = StaticFindObject("/Script/UMG." .. class)
    if not valid(object) or not valid(outer) then return nil end
    return StaticConstructObject(object, outer, 0, 0, 0, nil, false, false, nil)
end

function MiseryUI.children(widget)
    local list = {}
    if not valid(widget) then return list end
    local count = try(function() return widget:GetChildrenCount() end)
    if type(count) == "number" then
        for index = 0, count - 1 do
            local child = try(function() return widget:GetChildAt(index) end)
            if valid(child) then list[#list + 1] = child end
        end
    end
    return list
end

local function treeRoot(userWidget)
    if not valid(userWidget) then return nil end
    local tree = try(function() return userWidget.WidgetTree end)
    local root = valid(tree) and try(function() return tree.RootWidget end)
    if valid(root) then return root end
end
MiseryUI.treeRoot = treeRoot

function MiseryUI.find(root, name)
    local pending, visited = { root }, 0
    while #pending > 0 and visited < 6000 do
        local widget = table.remove(pending)
        visited = visited + 1
        if valid(widget) then
            if nameOf(widget) == name then return widget end
            local nested = treeRoot(widget)
            if nested then pending[#pending + 1] = nested end
            for _, child in ipairs(MiseryUI.children(widget)) do pending[#pending + 1] = child end
        end
    end
end

local SURFACE_FILL = { R = 0.012, G = 0.011, B = 0.009, A = 0.96 }
local FRAME_NAME, FRAME_DEPTH = "Border_126", 6
local PASS_THROUGH, SELF_ONLY, FILL_ALIGN = 3, 4, 0
local frameCache = {}

local function shallowFind(root, name, depth)
    local level = { root }
    for _ = 1, depth do
        local deeper = {}
        for _, widget in ipairs(level) do
            if nameOf(widget) == name then return widget end
            for _, child in ipairs(MiseryUI.children(widget)) do deeper[#deeper + 1] = child end
        end
        level = deeper
    end
end

local function frameTemplate(hud)
    local key = try(function() return hud:GetAddress() end)
    if not key then return nil end
    local found = frameCache[key]
    if valid(found) then return found end
    local list = try(function() return hud.BP_CharacterInvList end)
    local root = valid(list) and treeRoot(list)
    found = root and shallowFind(root, FRAME_NAME, FRAME_DEPTH)
    if valid(found) then frameCache = { [key] = found } end
    return found
end

local function layer(overlay, widget, padding)
    local slot = try(function() return overlay:AddChildToOverlay(widget) end)
    if not valid(slot) then return nil end
    pcall(function()
        slot:SetHorizontalAlignment(FILL_ALIGN)
        slot:SetVerticalAlignment(FILL_ALIGN)
        if padding then slot:SetPadding(type(padding) == "number" and { Left = padding, Top = padding, Right = padding, Bottom = padding } or padding) end
    end)
    return slot
end

function MiseryUI.surface(hud, content, padding)
    local overlay = MiseryUI.make(hud, "Overlay")
    if not valid(overlay) then return nil end
    pcall(function() overlay:SetVisibility(SELF_ONLY) end)
    local fill = MiseryUI.make(hud, "Image")
    if valid(fill) then
        pcall(function()
            fill:SetVisibility(PASS_THROUGH)
            fill:SetColorAndOpacity(SURFACE_FILL)
        end)
        layer(overlay, fill)
    end
    local template = frameTemplate(hud)
    local frame = valid(template) and MiseryUI.make(hud, "Border")
    if valid(frame) then
        MiseryUI.copyStyle(frame, template)
        pcall(function() frame:SetVisibility(PASS_THROUGH) end)
        layer(overlay, frame)
    end
    if valid(content) then layer(overlay, content, padding) end
    return overlay
end

local CHECKS = {
    margin = function(value) return type(value.Left) == "number" end,
    color = function(value) return type(value.R) == "number" end,
    slateColor = function(value) return type(value.SpecifiedColor.R) == "number" end,
    vector = function(value) return type(value.X) == "number" end,
    brush = function(value) return type(value.ImageSize.X) == "number" end,
    font = function(value) return type(value.Size) == "number" end,
    transform = function(value) return type(value.Angle) == "number" end,
    childSize = function(value) return type(value.SizeRule) == "number" end,
    buttonStyle = function(value) return type(value.Normal.ImageSize.X) == "number" end,
}

local function structValue(object, property, kind)
    local value = try(function() return object[property] end)
    if value == nil then return nil end
    if try(function() return CHECKS[kind](value) end) == true then return value end
end
MiseryUI.structValue = structValue

local function setStruct(target, setter, source, property, kind)
    local value = structValue(source, property, kind)
    if value ~= nil then pcall(function() target[setter](target, value) end) end
end

local function setNumber(target, setter, source, property)
    local value = try(function() return source[property] end)
    if type(value) == "number" or type(value) == "boolean" then pcall(function() target[setter](target, value) end) end
end

local function copyCommon(target, source)
    pcall(function() target:SetVisibility(source:GetVisibility()) end)
    pcall(function() target:SetRenderOpacity(source:GetRenderOpacity()) end)
    setStruct(target, "SetRenderTransform", source, "RenderTransform", "transform")
    setStruct(target, "SetRenderTransformPivot", source, "RenderTransformPivot", "vector")
    setNumber(target, "SetClipping", source, "Clipping")
end

local COPY = {
    Border = function(target, source)
        setStruct(target, "SetBrush", source, "Background", "brush")
        setStruct(target, "SetBrushColor", source, "BrushColor", "color")
        setStruct(target, "SetContentColorAndOpacity", source, "ContentColorAndOpacity", "color")
        setStruct(target, "SetPadding", source, "Padding", "margin")
        setNumber(target, "SetHorizontalAlignment", source, "HorizontalAlignment")
        setNumber(target, "SetVerticalAlignment", source, "VerticalAlignment")
    end,
    SizeBox = function(target, source)
        if try(function() return source.bOverride_WidthOverride end) then pcall(function() target:SetWidthOverride(source.WidthOverride) end) end
        if try(function() return source.bOverride_HeightOverride end) then pcall(function() target:SetHeightOverride(source.HeightOverride) end) end
        if try(function() return source.bOverride_MinDesiredWidth end) then pcall(function() target:SetMinDesiredWidth(source.MinDesiredWidth) end) end
        if try(function() return source.bOverride_MinDesiredHeight end) then pcall(function() target:SetMinDesiredHeight(source.MinDesiredHeight) end) end
        if try(function() return source.bOverride_MaxDesiredWidth end) then pcall(function() target:SetMaxDesiredWidth(source.MaxDesiredWidth) end) end
        if try(function() return source.bOverride_MaxDesiredHeight end) then pcall(function() target:SetMaxDesiredHeight(source.MaxDesiredHeight) end) end
    end,
    ScaleBox = function(target, source)
        setNumber(target, "SetStretch", source, "Stretch")
        setNumber(target, "SetStretchDirection", source, "StretchDirection")
        setNumber(target, "SetUserSpecifiedScale", source, "UserSpecifiedScale")
    end,
    TextBlock = function(target, source)
        setStruct(target, "SetFont", source, "Font", "font")
        setStruct(target, "SetColorAndOpacity", source, "ColorAndOpacity", "slateColor")
        setNumber(target, "SetJustification", source, "Justification")
        setStruct(target, "SetShadowOffset", source, "ShadowOffset", "vector")
        setStruct(target, "SetShadowColorAndOpacity", source, "ShadowColorAndOpacity", "color")
        setNumber(target, "SetAutoWrapText", source, "AutoWrapText")
        local text = try(function() return source:GetText():ToString() end)
        if text then pcall(function() target:SetText(FText(text)) end) end
    end,
    Image = function(target, source)
        setStruct(target, "SetBrush", source, "Brush", "brush")
        setStruct(target, "SetColorAndOpacity", source, "ColorAndOpacity", "color")
    end,
    Button = function(target, source)
        setStruct(target, "SetStyle", source, "WidgetStyle", "buttonStyle")
        setStruct(target, "SetBackgroundColor", source, "BackgroundColor", "color")
        setStruct(target, "SetColorAndOpacity", source, "ColorAndOpacity", "color")
        pcall(function() target.IsFocusable = false end)
    end,
    Spacer = function(target, source)
        setStruct(target, "SetSize", source, "Size", "vector")
    end,
    BackgroundBlur = function(target, source)
        setNumber(target, "SetBlurStrength", source, "BlurStrength")
        setNumber(target, "SetApplyAlphaToBlur", source, "bApplyAlphaToBlur")
    end,
    Slider = function(target, source)
        if try(function() return type(source.WidgetStyle.BarThickness) == "number" end) then
            pcall(function() target.WidgetStyle = source.WidgetStyle end)
        end
        setStruct(target, "SetSliderBarColor", source, "SliderBarColor", "color")
        setStruct(target, "SetSliderHandleColor", source, "SliderHandleColor", "color")
        setNumber(target, "SetIndentHandle", source, "IndentHandle")
        setNumber(target, "SetOrientation", source, "Orientation")
        pcall(function() target.IsFocusable = false end)
    end,
    EditableTextBox = function(target, source)
        if try(function() return type(source.WidgetStyle.Padding.Left) == "number" end) then
            pcall(function() target.WidgetStyle = source.WidgetStyle end)
        end
        setNumber(target, "SetJustification", source, "Justification")
    end,
    ScrollBox = function(target, source)
        setStruct(target, "SetScrollbarThickness", source, "ScrollbarThickness", "vector")
        setStruct(target, "SetScrollbarPadding", source, "ScrollbarPadding", "margin")
        setNumber(target, "SetOrientation", source, "Orientation")
        setNumber(target, "SetScrollBarVisibility", source, "ScrollBarVisibility")
        setNumber(target, "SetAlwaysShowScrollbar", source, "AlwaysShowScrollbar")
        if structValue(source, "WidgetBarStyle", "vector") == nil and try(function() return type(source.WidgetBarStyle.Thickness) == "number" end) then
            pcall(function() target.WidgetBarStyle = source.WidgetBarStyle end)
        end
    end,
}

function MiseryUI.copySlot(slot, source)
    if not valid(slot) or not valid(source) then return end
    local from = try(function() return source.Slot end)
    if not valid(from) then return end
    local kind = className(from)
    if kind == "CanvasPanelSlot" then
        pcall(function() slot:SetAnchors(from:GetAnchors()) end)
        pcall(function() slot:SetOffsets(from:GetOffsets()) end)
        pcall(function() slot:SetAlignment(from:GetAlignment()) end)
        pcall(function() slot:SetAutoSize(from:GetAutoSize()) end)
        pcall(function() slot:SetZOrder(from:GetZOrder()) end)
        return
    end
    if kind == "VerticalBoxSlot" or kind == "HorizontalBoxSlot" then setStruct(slot, "SetSize", from, "Size", "childSize") end
    setStruct(slot, "SetPadding", from, "Padding", "margin")
    setNumber(slot, "SetHorizontalAlignment", from, "HorizontalAlignment")
    setNumber(slot, "SetVerticalAlignment", from, "VerticalAlignment")
end

function MiseryUI.copyStyle(target, source)
    if not valid(target) or not valid(source) then return end
    local copy = COPY[className(source)]
    if copy then copy(target, source) end
    copyCommon(target, source)
end

function MiseryUI.clone(source, outer, options, map)
    options = options or {}
    map = map or {}
    if not valid(source) then return nil, map end
    local kind = className(source)
    local name = nameOf(source)
    if options.skip and options.skip(source, name, kind) then return nil, map end
    if not NATIVE[kind] then
        local nested = treeRoot(source)
        if not nested then return nil, map end
        local flattened = MiseryUI.clone(nested, outer, options, map)
        if valid(flattened) then
            pcall(function() flattened:SetVisibility(source:GetVisibility()) end)
            map[name] = map[name] or flattened
        end
        return flattened, map
    end
    local target = MiseryUI.make(outer, kind)
    if not valid(target) then return nil, map end
    MiseryUI.copyStyle(target, source)
    if options.hide and options.hide(source, name, kind) then pcall(function() target:SetVisibility(2) end) end
    map[name] = target
    if not (options.leaf and options.leaf[name]) then
        for _, child in ipairs(MiseryUI.children(source)) do
            local copy = MiseryUI.clone(child, outer, options, map)
            if valid(copy) then
                local slot = try(function() return target:AddChild(copy) end)
                MiseryUI.copySlot(slot, child)
            end
        end
    end
    if options.wrap and options.wrap[name] then
        local wrapper = options.wrap[name](target)
        if valid(wrapper) then return wrapper, map end
    end
    return target, map
end

function MiseryUI.clear(panel)
    if valid(panel) then pcall(function() panel:ClearChildren() end) end
end

function MiseryUI.setText(block, label)
    if valid(block) then pcall(function() block:SetText(FText(label)) end) end
end

function MiseryUI.fitText(outer, block)
    local box = MiseryUI.make(outer, "ScaleBox")
    if not valid(box) then return block end
    pcall(function() box:SetStretch(2) end)
    pcall(function() box:SetStretchDirection(1) end)
    local slot = box:AddChild(block)
    pcall(function() slot:SetHorizontalAlignment(1) end)
    pcall(function() slot:SetVerticalAlignment(2) end)
    return box
end

return MiseryUI

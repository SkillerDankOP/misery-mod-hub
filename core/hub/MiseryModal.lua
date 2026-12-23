local MiseryUI = require("MiseryUI")
local World = require("world")

local Modal = {}
local valid, try = MiseryUI.valid, MiseryUI.try

local VISIBLE, COLLAPSED, CENTER = 0, 1, 2
local state = { hud = nil, ui = nil, spec = nil, value = nil, edges = {} }

local function field(object, name)
    local value = valid(object) and try(function() return object[name] end)
    if valid(value) then return value end
end

local function templateFor(hud)
    local dialog = field(hud, "BP_AreYouSureMenu")
    if dialog then return dialog end
    local root = MiseryUI.treeRoot(hud)
    dialog = root and MiseryUI.find(root, "BP_AreYouSureMenu")
    if valid(dialog) then return dialog end
end

local function sliderTemplate()
    for _, widget in ipairs(FindAllOf("Slider") or {}) do
        local name = try(function() return widget:GetFullName() end) or ""
        if name:find("MasterSlider", 1, true) then return widget end
    end
end

local function optionTemplate(hud)
    local menu = field(field(hud, "BP_InteractionContextMenu"), "ContextVerticalBox")
    for _, entry in ipairs(menu and MiseryUI.children(menu) or {}) do
        local entryRoot = MiseryUI.treeRoot(entry)
        if entryRoot then return entryRoot end
    end
end

local function overlayButton(outer, content, styleSource)
    local overlay = MiseryUI.make(outer, "Overlay")
    local button = MiseryUI.make(outer, "Button")
    if not valid(overlay) or not valid(button) then return nil end
    if styleSource then MiseryUI.copyStyle(button, styleSource) end
    local style = button.WidgetStyle
    for _, key in ipairs({ "Normal", "Hovered", "Pressed", "Disabled" }) do pcall(function() style[key].DrawAs = 0 end) end
    pcall(function() button:SetStyle(style) end)
    pcall(function() button.IsFocusable = false end)
    local contentSlot = overlay:AddChildToOverlay(content)
    pcall(function() contentSlot:SetHorizontalAlignment(0) end)
    pcall(function() contentSlot:SetVerticalAlignment(0) end)
    local slot = overlay:AddChildToOverlay(button)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    pcall(function() slot:SetVerticalAlignment(0) end)
    return overlay, button
end

local function option(outer, template, fallbackText, label)
    if valid(template) then
        local root, map = MiseryUI.clone(template, outer)
        if valid(root) then
            for _, block in pairs({ map.TextBlock_86, map.TextBlock }) do MiseryUI.setText(block, label) end
            for _, plate in pairs({ map.Unselected, map.Selected }) do pcall(function() plate:SetHorizontalAlignment(2) end) end
            local overlay, button = overlayButton(outer, root)
            return { root = overlay, button = button, selected = map.Selected }
        end
    end
    local text = MiseryUI.make(outer, "TextBlock")
    MiseryUI.copyStyle(text, fallbackText)
    MiseryUI.setText(text, label)
    local overlay, button = overlayButton(outer, text)
    return { root = overlay, button = button, text = text }
end

local function sideMargin(map)
    local first = map.SizeBox_120
    local padding = first and MiseryUI.structValue(try(function() return first.Slot end), "Padding", "margin")
    local side = padding and padding.Left or 0
    return { Left = side, Top = 0, Right = side, Bottom = 0 }
end

local function releaseHeight(box)
    if not valid(box) then return end
    local height = try(function() return box.bOverride_HeightOverride and box.HeightOverride end)
    if type(height) ~= "number" then return end
    pcall(function() box:ClearHeightOverride() end)
    pcall(function() box:SetMinDesiredHeight(height) end)
end

local function addInput(hud, list, margin, ui, textTemplate)
    local box = MiseryUI.make(hud, "EditableTextBox")
    if not valid(box) then return end
    local source = field(field(hud, "BP_CodeLockPanel"), "TextBox")
    if source then MiseryUI.copyStyle(box, source) end
    local font = MiseryUI.structValue(textTemplate, "Font", "font")
    if font then
        pcall(function()
            local style = box.WidgetStyle
            pcall(function() style.TextStyle.Font = font end)
            pcall(function() style.Font = font end)
            box.WidgetStyle = style
        end)
    end
    pcall(function() box:SetJustification(1) end)
    local slot = list:AddChildToVerticalBox(box)
    pcall(function() slot:SetPadding(margin) end)
    pcall(function() box:SetVisibility(COLLAPSED) end)
    ui.input = box
end

local function build(hud)
    local dialog = templateFor(hud)
    local canvas = valid(dialog) and try(function() return dialog:GetParent() end)
    if not valid(canvas) then return nil end
    local column = field(dialog, "VerticalBox_128") or MiseryUI.find(MiseryUI.treeRoot(dialog), "VerticalBox_128")
    if not valid(column) then return nil end
    local root, map = MiseryUI.clone(dialog, hud, { leaf = { VerticalBox_128 = true } })
    local list = map.VerticalBox_128
    if not valid(root) or not valid(list) then return nil end
    local ui = { root = root, map = map, presets = {}, presetRow = nil, sliderRow = nil }
    local optionSource = optionTemplate(hud)
    local margin
    for _, child in ipairs(MiseryUI.children(column)) do
        local copy = MiseryUI.clone(child, hud, {}, map)
        if valid(copy) then
            MiseryUI.copySlot(list:AddChild(copy), child)
            if MiseryUI.nameOf(child) == "WarningSubtitleText" then
                margin = margin or sideMargin(map)
                ui.presetRow = MiseryUI.make(hud, "HorizontalBox")
                local slot = list:AddChildToVerticalBox(ui.presetRow)
                pcall(function() slot:SetPadding(margin) end)
                ui.choiceList = MiseryUI.make(hud, "VerticalBox")
                slot = list:AddChildToVerticalBox(ui.choiceList)
                pcall(function() slot:SetPadding(margin) end)
                local track = MiseryUI.make(hud, "Slider")
                local template = sliderTemplate()
                if template then MiseryUI.copyStyle(track, template) end
                local thumb = try(function() return track.WidgetStyle.NormalThumbImage.ImageSize.Y end)
                ui.sliderRow = MiseryUI.make(hud, "SizeBox")
                if type(thumb) == "number" then pcall(function() ui.sliderRow:SetHeightOverride(thumb) end) end
                ui.sliderRow:SetContent(track)
                slot = list:AddChildToVerticalBox(ui.sliderRow)
                pcall(function() slot:SetPadding(margin) end)
                ui.slider = track
                addInput(hud, list, margin, ui, map.WarningDescriptionText)
            end
        end
    end
    if not ui.presetRow then
        margin = sideMargin(map)
        ui.presetRow = MiseryUI.make(hud, "HorizontalBox")
        list:AddChildToVerticalBox(ui.presetRow)
        ui.choiceList = MiseryUI.make(hud, "VerticalBox")
        local slot = list:AddChildToVerticalBox(ui.choiceList)
        pcall(function() slot:SetPadding(margin) end)
        addInput(hud, list, margin, ui, map.WarningDescriptionText)
    end
    ui.optionSource = optionSource
    releaseHeight(map.SizeBox_118)
    releaseHeight(map.SizeBox_109)
    local slot = canvas:AddChildToCanvas(root)
    MiseryUI.copySlot(slot, dialog)
    local z = try(function() return dialog.Slot:GetZOrder() end) or 0
    pcall(function() slot:SetZOrder(z + 1) end)
    pcall(function() root:SetVisibility(COLLAPSED) end)
    return ui
end

local function clamp(value, spec)
    value = math.floor(value + 0.5)
    return math.max(spec.min, math.min(spec.max, value))
end

local function showValue()
    local ui, spec = state.ui, state.spec
    if not spec.range then return end
    local label = spec.format and spec.format(state.value) or tostring(state.value)
    MiseryUI.setText(ui.map.WarningSubtitleText, label)
    for _, preset in ipairs(ui.presets) do
        local active = preset.value == state.value or (valid(preset.button) and try(function() return preset.button:IsHovered() end) == true)
        if valid(preset.selected) then pcall(function() preset.selected:SetVisibility(active and VISIBLE or COLLAPSED) end) end
        if valid(preset.text) then pcall(function() preset.text:SetRenderOpacity(active and 1.0 or 0.6) end) end
    end
end

local function showChoice()
    local ui, spec = state.ui, state.spec
    if spec.format then MiseryUI.setText(ui.map.WarningSubtitleText, spec.format(state.value)) end
    for _, choice in ipairs(ui.choices) do
        local active = choice.value == state.value or (valid(choice.button) and try(function() return choice.button:IsHovered() end) == true)
        if valid(choice.selected) then pcall(function() choice.selected:SetVisibility(active and VISIBLE or COLLAPSED) end) end
        if valid(choice.text) then pcall(function() choice.text:SetRenderOpacity(active and 1.0 or 0.6) end) end
    end
end

local function setValue(value)
    local range = state.spec.range
    state.value = clamp(value, range)
    if valid(state.ui.slider) then pcall(function() state.ui.slider:SetValue(state.value) end) end
    showValue()
end

local function playerHud()
    local inventory = World.player()
    local hud = inventory and try(function() return inventory.PlayerHUD end)
    return valid(hud) and hud or nil
end

local function cancelFrame(ui)
    local button = ui.map.NoButton
    if not valid(button) then return nil end
    local frame, yes = try(function() return button:GetParent() end), ui.map.YesButton
    local shared = valid(frame) and valid(yes) and try(function() return yes:GetParent():GetAddress() == frame:GetAddress() end)
    local box = (valid(frame) and not shared) and frame or button
    if ui.cancelVisibility == nil then ui.cancelVisibility = try(function() return box:GetVisibility() end) or VISIBLE end
    return box
end

local function centerConfirm(ui, alone)
    local box = ui.map.YesButton
    local row = valid(box) and try(function() return box:GetParent() end)
    while valid(row) and MiseryUI.className(row) ~= "HorizontalBox" do
        box = row
        row = try(function() return box:GetParent() end)
    end
    if not valid(row) then return end
    if not ui.buttonRow then
        ui.buttonRow = { align = try(function() return row.Slot.HorizontalAlignment end) or 0, padding = MiseryUI.structValue(box.Slot, "Padding", "margin"), others = {} }
        for _, child in ipairs(MiseryUI.children(row)) do
            if child:GetAddress() ~= box:GetAddress() then
                ui.buttonRow.others[#ui.buttonRow.others + 1] = { widget = child, visibility = child:GetVisibility() }
            end
        end
    end
    local saved = ui.buttonRow
    for _, other in ipairs(saved.others) do
        if valid(other.widget) then pcall(function() other.widget:SetVisibility(alone and COLLAPSED or other.visibility) end) end
    end
    pcall(function() row.Slot:SetHorizontalAlignment(alone and CENTER or saved.align) end)
    if saved.padding then
        local left = alone and 0 or saved.padding.Left
        pcall(function() box.Slot:SetPadding({ Left = left, Top = saved.padding.Top, Right = saved.padding.Right, Bottom = saved.padding.Bottom }) end)
    end
end

function Modal.open(hud, spec)
    if spec == nil and type(hud) == "table" then hud, spec = nil, hud end
    hud = valid(hud) and hud or playerHud()
    if not valid(hud) then return false end
    if not state.ui or not valid(state.ui.root) or state.hud ~= hud:GetAddress() then
        state.ui = build(hud)
        state.hud = state.ui and hud:GetAddress() or nil
    end
    local ui = state.ui
    if not ui then return false end
    state.spec, state.owner = spec, nil
    -- WHY: a modal opened from onConfirm reuses Yes/No while the mouse is still down; seeding stops that press confirming it too.
    state.edges = {}
    for key, button in pairs({ confirm = ui.map.YesButton, cancel = ui.map.NoButton }) do
        state.edges[key] = valid(button) and try(function() return button:IsPressed() end) == true
    end
    MiseryUI.setText(ui.map.WarningTitleText, spec.title or "")
    MiseryUI.setText(ui.map.WarningDescriptionText, spec.text or "")
    pcall(function() ui.map.WarningDescriptionText:SetAutoWrapText(true) end)
    MiseryUI.setText(ui.map.WarningSubtitleText, spec.subtitle or "")
    MiseryUI.setText(ui.map.TextBlock_260, spec.confirm or "Yes")
    MiseryUI.setText(ui.map.TextBlock_2, spec.cancel or "No")
    local cancelBox = cancelFrame(ui)
    if cancelBox then pcall(function() cancelBox:SetVisibility(spec.cancel == false and COLLAPSED or ui.cancelVisibility) end) end
    centerConfirm(ui, spec.cancel == false)
    if not valid(ui.optionSource) then ui.optionSource = optionTemplate(hud) end
    MiseryUI.clear(ui.presetRow)
    ui.presets = {}
    local range = spec.range
    for index, preset in ipairs(range and spec.presets or {}) do
        local entry = option(hud, ui.optionSource, ui.map.WarningDescriptionText, preset.label)
        if entry then
            entry.value = clamp(preset.value, range)
            local slot = ui.presetRow:AddChildToHorizontalBox(entry.root)
            pcall(function() slot:SetSize({ SizeRule = 1, Value = 1.0 }) end)
            if index > 1 then
                local gap = try(function() return ui.map.WarningDescriptionText.Font.Size end) or 0
                pcall(function() slot:SetPadding({ Left = gap * 0.5, Top = 0, Right = 0, Bottom = 0 }) end)
            end
            ui.presets[#ui.presets + 1] = entry
        end
    end
    pcall(function() ui.presetRow:SetVisibility(#ui.presets > 0 and 4 or COLLAPSED) end)
    MiseryUI.clear(ui.choiceList)
    ui.choices = {}
    local choices = not range and spec.choices or nil
    for index, choice in ipairs(choices or {}) do
        local entry = option(hud, ui.optionSource, ui.map.WarningDescriptionText, choice.label)
        if entry and valid(ui.choiceList) then
            entry.value = choice.value
            local slot = ui.choiceList:AddChildToVerticalBox(entry.root)
            if index > 1 then
                local gap = try(function() return ui.map.WarningDescriptionText.Font.Size end) or 0
                pcall(function() slot:SetPadding({ Left = 0, Top = gap * 0.3, Right = 0, Bottom = 0 }) end)
            end
            ui.choices[#ui.choices + 1] = entry
        end
    end
    pcall(function() ui.choiceList:SetVisibility(#ui.choices > 0 and 4 or COLLAPSED) end)
    if choices then
        state.value = spec.value
        if state.value == nil and choices[1] then state.value = choices[1].value end
        showChoice()
    end
    pcall(function() ui.sliderRow:SetVisibility(range and 4 or COLLAPSED) end)
    if range and valid(ui.slider) then
        pcall(function()
            ui.slider:SetMinValue(range.min)
            ui.slider:SetMaxValue(math.max(range.max, range.min + 1))
            ui.slider:SetStepSize(1)
        end)
        pcall(function() ui.slider:SetLocked(range.max <= range.min) end)
    end
    if range then setValue(range.value or range.max) end
    local input = spec.input
    if valid(ui.input) then
        pcall(function() ui.input:SetVisibility(input and VISIBLE or COLLAPSED) end)
        if input then
            pcall(function() ui.input:SetText(FText(input.value or "")) end)
            pcall(function() ui.input:SetHintText(FText(input.hint or "")) end)
        end
    end
    pcall(function() ui.root:SetVisibility(VISIBLE) end)
    if input and valid(ui.input) then pcall(function() ui.input:SetKeyboardFocus() end) end
    return true
end

function Modal.isOpen()
    return state.spec ~= nil and state.ui ~= nil and valid(state.ui.root)
end

function Modal.close()
    if state.ui and valid(state.ui.root) then pcall(function() state.ui.root:SetVisibility(COLLAPSED) end) end
    state.spec = nil
end

function Modal.choose(value)
    if not Modal.isOpen() then return false end
    if state.spec.range then setValue(tonumber(value) or state.value) else state.value = value end
    if state.spec.input and valid(state.ui.input) then pcall(function() state.ui.input:SetText(FText(tostring(value))) end) end
    return true
end

function Modal.confirm()
    if not Modal.isOpen() then return false end
    local ui, spec = state.ui, state.spec
    local value = state.value
    if spec.input then value = valid(ui.input) and try(function() return ui.input:GetText():ToString() end) or "" end
    Modal.close()
    if spec.onConfirm then spec.onConfirm(value) end
    return true
end

-- WHY: every mod shares one dialog; scoping close, confirm and choose to the mod that opened it stops one mod's
-- cleanup (MiseryStorage closes dialogs while the inventory is shut) from closing the Hub's or another mod's dialog.
function Modal.forOwner(owner)
    local scoped = {}
    local function mine() return Modal.isOpen() and state.owner == owner end
    function scoped.open(hud, spec)
        local opened = Modal.open(hud, spec)
        if opened then state.owner = owner end
        return opened
    end
    function scoped.close() if mine() then Modal.close() end end
    function scoped.confirm() return mine() and Modal.confirm() end
    function scoped.choose(value) return mine() and Modal.choose(value) end
    return setmetatable(scoped, { __index = Modal })
end

local function pressed(key, button)
    local down = valid(button) and try(function() return button:IsPressed() end) == true
    local edge = down and not state.edges[key]
    state.edges[key] = down
    return edge
end

function Modal.poll()
    if not Modal.isOpen() then return end
    local ui, spec = state.ui, state.spec
    if spec.range then
        for index, preset in ipairs(ui.presets) do
            if pressed("preset" .. index, preset.button) then setValue(preset.value) end
        end
        local raw = valid(ui.slider) and try(function() return ui.slider:GetValue() end)
        if type(raw) == "number" and clamp(raw, spec.range) ~= state.value then setValue(raw) else showValue() end
    elseif #ui.choices > 0 then
        for index, choice in ipairs(ui.choices) do
            if pressed("choice" .. index, choice.button) then
                state.value = choice.value
                if spec.instant then
                    Modal.confirm()
                    return
                end
            end
        end
        showChoice()
    end
    if pressed("confirm", ui.map.YesButton) then
        Modal.confirm()
    elseif pressed("cancel", ui.map.NoButton) then
        Modal.close()
        if spec.onCancel then spec.onCancel() end
    end
end

return Modal

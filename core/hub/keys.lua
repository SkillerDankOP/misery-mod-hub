local MiseryUI = require("MiseryUI")

local Keys = {}

local NAMES = {
    "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
    "ZERO", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE",
    "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
    "NUM_ZERO", "NUM_ONE", "NUM_TWO", "NUM_THREE", "NUM_FOUR", "NUM_FIVE", "NUM_SIX", "NUM_SEVEN", "NUM_EIGHT", "NUM_NINE",
    "MULTIPLY", "ADD", "SUBTRACT", "DECIMAL", "DIVIDE",
    "INS", "DEL", "HOME", "END", "PAGE_UP", "PAGE_DOWN", "LEFT_ARROW", "UP_ARROW", "RIGHT_ARROW", "DOWN_ARROW",
    "TAB", "RETURN", "SPACE", "PAUSE",
    "OEM_ONE", "OEM_PLUS", "OEM_COMMA", "OEM_MINUS", "OEM_PERIOD", "OEM_TWO", "OEM_THREE", "OEM_FOUR", "OEM_FIVE", "OEM_SIX", "OEM_SEVEN", "OEM_102",
    "MIDDLE_MOUSE_BUTTON", "XBUTTON_ONE", "XBUTTON_TWO",
}
local MODIFIERS = { { prefix = "", keys = {} }, { prefix = "Ctrl+", keys = { "CONTROL" } }, { prefix = "Shift+", keys = { "SHIFT" } }, { prefix = "Alt+", keys = { "ALT" } } }
local DIGITS = { ZERO = "0", ONE = "1", TWO = "2", THREE = "3", FOUR = "4", FIVE = "5", SIX = "6", SEVEN = "7", EIGHT = "8", NINE = "9" }
local SPECIAL = {
    MULTIPLY = "Num *", ADD = "Num +", SUBTRACT = "Num -", DECIMAL = "Num .", DIVIDE = "Num /",
    INS = "Insert", DEL = "Delete", RETURN = "Enter", BACKSPACE = "Backspace",
    LEFT_ARROW = "Left", UP_ARROW = "Up", RIGHT_ARROW = "Right", DOWN_ARROW = "Down",
    OEM_ONE = ";", OEM_PLUS = "=", OEM_COMMA = ",", OEM_MINUS = "-", OEM_PERIOD = ".", OEM_TWO = "/", OEM_THREE = "`",
    OEM_FOUR = "[", OEM_FIVE = "\\", OEM_SIX = "]", OEM_SEVEN = "'", OEM_102 = "<",
    MIDDLE_MOUSE_BUTTON = "Middle mouse", XBUTTON_ONE = "Mouse 4", XBUTTON_TWO = "Mouse 5",
}

local ENGINE_NAMES = {
    ZERO = "Zero", ONE = "One", TWO = "Two", THREE = "Three", FOUR = "Four", FIVE = "Five", SIX = "Six", SEVEN = "Seven", EIGHT = "Eight", NINE = "Nine",
    NUM_ZERO = "NumPadZero", NUM_ONE = "NumPadOne", NUM_TWO = "NumPadTwo", NUM_THREE = "NumPadThree", NUM_FOUR = "NumPadFour",
    NUM_FIVE = "NumPadFive", NUM_SIX = "NumPadSix", NUM_SEVEN = "NumPadSeven", NUM_EIGHT = "NumPadEight", NUM_NINE = "NumPadNine",
    MULTIPLY = "Multiply", ADD = "Add", SUBTRACT = "Subtract", DECIMAL = "Decimal", DIVIDE = "Divide",
    INS = "Insert", DEL = "Delete", HOME = "Home", END = "End", PAGE_UP = "PageUp", PAGE_DOWN = "PageDown",
    LEFT_ARROW = "Left", UP_ARROW = "Up", RIGHT_ARROW = "Right", DOWN_ARROW = "Down",
    TAB = "Tab", RETURN = "Enter", SPACE = "SpaceBar", PAUSE = "Pause",
    OEM_ONE = "Semicolon", OEM_PLUS = "Equals", OEM_COMMA = "Comma", OEM_MINUS = "Hyphen", OEM_PERIOD = "Period", OEM_TWO = "Slash",
    OEM_THREE = "Tilde", OEM_FOUR = "LeftBracket", OEM_FIVE = "Backslash", OEM_SIX = "RightBracket", OEM_SEVEN = "Apostrophe",
    MIDDLE_MOUSE_BUTTON = "MiddleMouseButton", XBUTTON_ONE = "ThumbMouseButton", XBUTTON_TWO = "ThumbMouseButton2",
}

local valid = {}
for _, name in ipairs(NAMES) do
    for _, modifier in ipairs(MODIFIERS) do valid[modifier.prefix .. name] = true end
end

local CONFIRM_TRIES, CONFIRM_MS = 6, 30
local capture, dispatch, started, muted, bypass = nil, nil, false, false, nil
local engineKeys, controller = {}, nil

local function engineKey(name)
    local key = engineKeys[name]
    if key == nil then
        local engineName = ENGINE_NAMES[name] or (name:match("^%u$") and name) or (name:match("^F%d+$") and name)
        key = engineName and { KeyName = FName(engineName) } or false
        engineKeys[name] = key
    end
    return key
end

local function isLocal(candidate)
    return MiseryUI.valid(candidate) and select(2, pcall(function() return candidate:IsLocalController() end)) == true
end

local function gameSawKey(name)
    local key = engineKey(name)
    if not key then return true end
    if not isLocal(controller) then
        controller = nil
        for _, candidate in ipairs(FindAllOf("PlayerController") or {}) do
            if isLocal(candidate) and not candidate:GetFullName():find("Default__", 1, true) then
                controller = candidate
                break
            end
        end
        if not controller then return true end
    end
    local ok, seen = pcall(function()
        return controller:IsInputKeyDown(key) or controller:WasInputKeyJustPressed(key) or controller:WasInputKeyJustReleased(key)
    end)
    return not ok or seen == true
end

local fromEngine

function Keys.fromEngine(engineName)
    if not fromEngine then
        fromEngine = {}
        for name, engine in pairs(ENGINE_NAMES) do fromEngine[engine] = name end
    end
    if fromEngine[engineName] then return fromEngine[engineName] end
    if valid[engineName] then return engineName end
end

function Keys.setBypass(check)
    bypass = check
end

function Keys.isValid(combo)
    return combo == "" or valid[combo] == true
end

function Keys.display(combo)
    local T = require("lang").hub
    if combo == "" then return T("None") end
    local prefix, name = combo:match("^(%a+%+)(.+)$")
    if not prefix then prefix, name = "", combo end
    local text = DIGITS[name] or (SPECIAL[name] and T(SPECIAL[name]))
    if not text and name:match("^NUM_") then text = "Num " .. DIGITS[name:sub(5)] end
    if not text then text = name:gsub("_", " "):lower():gsub("^%l", string.upper) end
    if #name == 1 or name:match("^F%d+$") then text = name end
    return prefix .. text
end

local function fire(combo)
    if capture then
        local done = capture
        capture = nil
        done(combo)
        return
    end
    if not dispatch or muted then return end
    local name = combo:match("%+(.+)$") or combo
    local function attempt(tries)
        local open = bypass and select(2, pcall(bypass)) == true
        if open or gameSawKey(name) then
            dispatch(combo)
        elseif tries < CONFIRM_TRIES then
            ExecuteInGameThreadWithDelay(CONFIRM_MS, function() attempt(tries + 1) end)
        end
    end
    ExecuteInGameThread(function() attempt(1) end)
end

function Keys.setMuted(value)
    muted = value == true
end

function Keys.muted()
    return muted
end

function Keys.start(onKey)
    dispatch = onKey
    if started then return end
    started = true
    for _, name in ipairs(NAMES) do
        for _, modifier in ipairs(MODIFIERS) do
            local combo, modifiers = modifier.prefix .. name, {}
            for _, key in ipairs(modifier.keys) do modifiers[#modifiers + 1] = ModifierKey[key] end
            RegisterKeyBind(Key[name], modifiers, function() fire(combo) end)
        end
    end
    for key, result in pairs({ ESCAPE = false, BACKSPACE = "" }) do
        RegisterKeyBind(Key[key], function()
            if capture then
                local done = capture
                capture = nil
                done(result or nil)
            end
        end)
    end
end

function Keys.capture(done)
    capture = done
end

function Keys.cancelCapture()
    capture = nil
end

function Keys.capturing()
    return capture ~= nil
end

return Keys

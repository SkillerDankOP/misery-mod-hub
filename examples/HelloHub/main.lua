local Text = require("text")

local settings = Hub.settings({
    title = "Hello Hub",
    description = "Greets you in the mod log.",
    {
        key = "greeting", label = "Greeting", type = "choice", default = "hello", group = "Greeting",
        choices = { { value = "hello", label = "Hello" }, { value = "welcome", label = "Welcome back" } },
    },
    { key = "times", label = "Repeat", type = "number", min = 1, max = 5, step = 1, default = 1, group = "Greeting" },
    { key = "ask", label = "Ask on inventory open", type = "toggle", default = false, group = "Greeting",
      description = "Opens a dialog that sets Repeat." },
    { key = "greetKey", label = "Greet now", type = "keybind", default = "Ctrl+G", group = "Greeting" },
    { key = "clear", label = "Visit log", type = "button", text = "Clear", confirm = true, group = "Tools" },
    { key = "mark", label = "Map and Compass marker", type = "button", text = "Mark here", group = "Tools" },
    { key = "count", label = "Storage Overhaul items nearby", type = "button", text = "Count", group = "Tools" },
})

settings.onPress("count", function()
    local storage = Hub.shared and Hub.shared("MiseryStorage")
    if not storage or not storage.containers then return Hub.log("Storage Overhaul is not loaded") end
    local containers, total = storage.containers(30), 0
    for _, container in ipairs(containers) do
        for _, item in ipairs(container.items()) do total = total + item.amount end
    end
    local first = containers[1] and containers[1].items()[1]
    Hub.log(string.format("%d items in %d containers within 30 m%s", total, #containers,
        first and (", first: " .. first.name .. " (" .. first.category .. ")") or ""))
end)

settings.onPress("mark", function()
    local map = Hub.shared and Hub.shared("MiseryMap")
    if not map then return Hub.log("Map and Compass is not loaded") end
    for _, inventory in ipairs(FindAllOf("BP_PlayerInventory_C") or {}) do
        local ok, spot = pcall(function() return inventory:IsValid() and inventory.SGKCharacter:K2_GetActorLocation() end)
        if ok and type(spot) ~= "boolean" and spot then
            map.addMarker("hello", { X = spot.X, Y = spot.Y, Z = spot.Z }, "Hello", { R = 0.4, G = 0.7, B = 1 })
            return Hub.log("marked this spot on the map")
        end
    end
end)

local function greet()
    Hub.log(Text.repeated(settings.greeting, settings.times))
end

settings.onPress("greetKey", greet)
settings.onPress("clear", function()
    os.remove(Hub.dataPath("visits.txt"))
    Hub.log("visits cleared")
end)
Hub.onUnload(function() Hub.log("unloaded") end)

settings.onChange(function(changed)
    Hub.log("changed: " .. table.concat(changed, ", "))
    greet()
end)

local wasOpen = false
LoopInGameThreadWithDelay(250, function()
    local open = false
    for _, inventory in ipairs(FindAllOf("BP_PlayerInventory_C") or {}) do
        local ok, value = pcall(function() return inventory:IsValid() and inventory.InventoryOpen end)
        if ok and value == true then open = true end
    end
    if open and not wasOpen and settings.ask and not Hub.modal.isOpen() then
        Hub.modal.open({
            title = "Hello",
            text = "How many greetings?",
            range = { min = 1, max = 5, value = settings.times },
            presets = { { label = "ONE", value = 1 }, { label = "ALL", value = 5 } },
            format = function(value) return value .. " / 5" end,
            confirm = "Save", cancel = "Cancel",
            onConfirm = function(value) settings.set("times", value) end,
        })
    end
    wasOpen = open
end)

local file = io.open(Hub.dataPath("visits.txt"), "a")
if file then
    file:write(os.date("%Y-%m-%d %H:%M"), "\n")
    file:close()
end

greet()

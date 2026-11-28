local Text = require("text")

local settings = Hub.settings({
    title = "Hello Hub",
    {
        key = "greeting", label = "Greeting", type = "choice", default = "hello",
        choices = { { value = "hello", label = "Hello" }, { value = "welcome", label = "Welcome back" } },
    },
    { key = "times", label = "Repeat", type = "number", min = 1, max = 5, step = 1, default = 1 },
    { key = "ask", label = "Ask on inventory open", type = "toggle", default = false },
    { key = "greetKey", label = "Greet now", type = "keybind", default = "Ctrl+G" },
    { key = "clear", label = "Visit log", type = "button", text = "Clear", confirm = true },
})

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

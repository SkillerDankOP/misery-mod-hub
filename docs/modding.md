# Making mods for MISERY Mod Hub
The Hub loads Lua mods from the Workshop, gives each one a settings section on the Settings > Mods page, and shares the UI kit its own mods use. A Hub mod is plain Lua on top of UE4SS 4.0.0; no build step is needed.

## 1. A mod is a folder
```lua
HelloHub/
  misery-mod.lua   manifest (required, at the folder root)
  main.lua         entry script
  text.lua         any other modules you require
```
**misery-mod.lua** returns a table:
```lua
return {
    id = "HelloHub",            -- unique and permanent: settings and data are keyed by it
    name = "Hello Hub",         -- shown on the Mods page
    version = "1.0.0",          -- shown on the Mods page
    entry = "main.lua",         -- path relative to this folder, default "main.lua"
    requires = { "MiseryModHub", "SomeOtherMod" },   -- ids loaded before yours
    workshop = { SomeOtherMod = "1234567890" },      -- optional: Workshop ids shown when a requirement is missing
    hub = "1.0.0",              -- optional: oldest Hub version your mod works with
}
```
The manifest runs in an empty sandbox, so keep it to plain values.

## 2. When your mod runs
- The Hub starts once Steam reports subscriptions, usually about a second after launch and at most eight, and loads mods on the game thread.
- Mods load in dependency order. A mod whose requirement is missing shows **Missing** on the Mods page and loads later if the requirement turns up.
- Items that finish downloading after launch are picked up: the Hub rescans every 15 seconds for two minutes.
- A mod that asks for a newer Hub than installed shows **Outdated** and does not run.
- A script error stops only your mod. It is logged as *[MiseryModHub] failed <id>: <error>*, shown as **Error**, and the message appears under the mod on the Mods page.
- Everything your mod prints, and every error raised inside its hooks and loops, also shows under **Mod log** on the Mods page, newest first.
- Players can switch your mod off on the Mods page; it then shows **Off** and does not run at the next launch.

## 3. Your environment
- Your scripts get their own global table: globals you create stay inside your mod. Everything UE4SS provides (FindAllOf, RegisterHook, LoopInGameThreadWithDelay, ...) is readable as usual.
- **require("name")** looks in your folder first ("a.b" means a\b.lua), then the Hub's shared modules ("MiseryUI", "MiseryModal"), then UE4SS's own modules.
- **Hub** is the API below.

## 4. The Hub API
| Member | What it does |
|---|---|
| Hub.version, Hub.api | Hub version string and API level (3). |
| Hub.mod | A copy of your manifest. |
| Hub.log(message) | Writes *[<your id>] message* to UE4SS.log and the Mod log. |
| Hub.dataPath(name) | Full path for your own file: %LOCALAPPDATA%\MISERY\Saved\MiseryMods.<id>.<name>. Survives updates and reinstalls. |
| Hub.userFiles(folder, extensions) | Files the player put in ue4ss\Mods\MiseryModHub\<folder>, as a list of {name, path}; extensions such as {"ttf"} filter them. Read-only; API level 3. |
| Hub.settings(schema) | Adds your section to the Mods page and returns a settings handle. |
| Hub.onUnload(fn) | Runs fn before a hot reload; remove widgets and components your mod created. |
| Hub.mods(), Hub.isLoaded(id) | Every known mod with id, name, version, status and enabled; or whether one is loaded. |
| Hub.share(value), Hub.shared(id) | Offer a table to other mods, or get the one a loaded mod offered (nil otherwise). API level 3. |
| Hub.ui | The widget-cloning kit (same as require("MiseryUI")). |
| Hub.modal | The game-style dialog (same as require("MiseryModal")). |

## 5. Settings
```lua
local settings = Hub.settings({
    title = "Hello Hub",                                  -- section heading, default: your mod name
    { key = "ask", label = "Ask on open", type = "toggle", default = false },
    { key = "times", label = "Repeat", type = "number", min = 1, max = 5, step = 1, default = 1 },
    { key = "size", label = "Size", type = "number", min = 0.5, max = 1.5, step = 0.05, default = 1, display = "percent" },
    { key = "greeting", label = "Greeting", type = "choice", default = "hello",
      choices = { { value = "hello", label = "Hello" }, { value = "welcome", label = "Welcome back" } } },
    { key = "greetKey", label = "Greet now", type = "keybind", default = "Ctrl+G" },
    { key = "clear", label = "Visit log", type = "button", text = "Clear", confirm = true },
})

print(settings.times)                                     -- current value, always valid
settings.onChange(function(changedKeys, handle) end)      -- runs within a second of a change
settings.onPress("greetKey", function(handle) end)        -- the player pressed the bound key
settings.onPress("clear", function(handle) end)           -- the player clicked the button
settings.set("times", 3)                                  -- clamped and saved
local copy = settings.values()
```
Types are **toggle**, **choice**, **number**, **keybind** and **button**. Every entry except a button needs a key and a default. Numbers are clamped to min and max; any other invalid stored value falls back to the default.
- **keybind**: players click the key and press a new one; Esc cancels and Backspace clears it. Defaults look like "F5", "Ctrl+K", "Shift+Num 1" written as "Shift+NUM_ONE", or "" for none. Ctrl, Shift and Alt combine with letters, digits, F1 to F12, the number pad, navigation keys and mouse buttons 3 to 5.
- **button**: text is the button label; confirm = true asks for a second click within three seconds.
- Every section with values gets a Reset to defaults row.

**Translations**: the English text is the key, and missing entries fall back to it.
```lua
local T = Hub.translate({ ru = { ["Greeting"] = "Приветствие", ["%d items"] = "%d предметов" } })
T("Greeting"); T("%d items", 5)                           -- formats like string.format
Hub.settings({ title = "Hello Hub", translate = T, ... }) -- labels, choices and button text get translated
```
Hub.language is "en" or "ru": the player's Steam language, or their pick under MISERY Mod Hub on the Mods page. It is fixed until the next start.

## 6. UI kit
The Hub's own mods never hand-build layouts: they copy the game's live widget trees so fonts, textures and spacing match.
- **Hub.ui.clone(source, outer, options)** copies a widget tree with styles and slots and returns the copy plus a name-to-widget map. Options: *skip* (function: leave a widget out), *hide* (function: copy it hidden), *leaf* (set of names whose children are not copied), *wrap* (name to function that wraps the copy).
- **find(root, name)**, **treeRoot(userWidget)**, **children(panel)**, **copyStyle(target, source)**, **copySlot(slot, sourceWidget)**, **setText(textBlock, text)**, **fitText(outer, textBlock)** (shrinks long text to fit), **make(outer, "Border")**.
- **structValue(object, property, kind)** reads a struct only if it is really there. Passing a missing struct into a game function crashes the game, so check first.
**Hub.modal.open(spec)** shows the game's confirmation dialog, optionally with preset buttons and a slider, or a text field:
```lua
Hub.modal.open({
    title = "Take", text = "Ammo\nWardrobe", subtitle = "",
    range = { min = 1, max = 9, value = 9 },              -- omit for a plain yes/no dialog
    presets = { { label = "ONE", value = 1 }, { label = "ALL", value = 9 } },
    format = function(value) return value .. " / 9" end,
    confirm = "Take", cancel = "Cancel",
    onConfirm = function(value) end, onCancel = function() end,
})
Hub.modal.open({
    title = "Name", text = "Name this container.",
    input = { value = "Ammo", hint = "Wardrobe" },        -- Hub 1.2.0: onConfirm gets the typed text
    confirm = "Save", cancel = "Cancel",
    onConfirm = function(text) end,
})
```
Hub.modal.isOpen() and Hub.modal.close() are there too; the Hub handles input while it is open.

## 7. Rules that keep the game stable
- Never use LoopAsync or run Lua off the game thread; UE4SS 4.0.0 does not lock async Lua, and the game crashes. Use LoopInGameThreadWithDelay, LoopInGameThreadAfterFrames and hooks.
- Check object:IsValid() before calling anything on a game object. pcall cannot catch the crash from a dead object.
- On Blueprint functions, the first RegisterHook callback runs after the function returns, and the second never fires.
- Keep work per frame small: spread scans over several frames and cache what you read.
- Write files only through Hub.dataPath, never into the game or Workshop folders.

## 8. Test locally
1. Install the Hub once (Install.cmd in its Workshop folder).
2. Put your folder in **MISERY\Binaries\Win64\ue4ss\Mods\MiseryModHub\mods\**. To start from HelloHub under your own id, run **examples\NewMod.cmd** from the Hub's source repo; it finds the game and creates the folder there.
3. Start the game and check the Mod log on the Mods page, or ue4ss\UE4SS.log, for *[MiseryModHub] loaded <id>*.
4. Bind Reload local mods under MISERY Mod Hub on the Mods page. Pressing it reruns every local mod after removing its hooks and loops; the log lists what each unload removed.
A local copy wins over a Workshop copy with the same id, so you can test an update while subscribed. Changes to the Hub itself and to Workshop mods still need a restart.

## 9. Publish
- Upload the mod folder itself as the item content, with misery-mod.lua at its root.
- On the item page, use Add/Remove Required Items to add **MISERY Mod Hub**, so Steam offers it to your subscribers.
- Bump the version for each update and never change the id.
The HelloHub example in the Hub's source repo ({repo}, folder examples/HelloHub) covers all of the above in about 50 lines. Moving a Mods Framework mod over? See the {guide:porting}.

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
    description = "Says hello.", -- optional: shown on your mod's page
    author = "You",             -- optional: shown on your mod's page
}
```
The manifest runs in an empty sandbox, so keep it to plain values.

## 2. When your mod runs
- The Hub starts once Steam reports subscriptions, usually about a second after launch and at most eight, and loads mods on the game thread.
- Mods load in dependency order. A mod whose requirement is missing shows **Error** on the Mods page, its page names the missing mod, and it loads later if the requirement turns up.
- Items that finish downloading after launch are picked up: the Hub rescans every 15 seconds for two minutes.
- A mod that asks for a newer Hub than installed shows **Error**, its page says the Hub is too old, and it does not run.
- A script error stops only your mod. It is logged as *[MiseryModHub] failed <id>: <error>*, shown as **Error**, and the message appears on your mod's page.
- Everything your mod prints, and every error raised inside its hooks and loops, shows on your mod's page (last three lines) and in its **Mod log**, newest first.
- Players can switch your mod off on its page; it then shows **Off** and does not run at the next launch.

## 3. Your environment
- Your scripts get their own global table: globals you create stay inside your mod. Everything UE4SS provides (FindAllOf, RegisterHook, LoopInGameThreadWithDelay, ...) is readable as usual.
- **require("name")** looks in your folder first ("a.b" means a\b.lua), then the Hub's shared modules ("MiseryUI", "MiseryModal"), then UE4SS's own modules.
- **Hub** is the API below.

## 4. The Hub API
| Member | What it does |
|---|---|
| Hub.version, Hub.api | Hub version string and API level (12). |
| Hub.zone() | Where the player stands: {kind, hub, base, safe, level}, with kind "hub", "base", "zone" or "wild"; nil while no world is loaded. Cheap to call often. API level 12. |
| Hub.world() | The clock, night, day, weather, rain and emission (seconds until the next one); nil while no world is loaded. API level 12. |
| Hub.view | Panels in the game's style from plain rows of text; see section 7. API level 12. |
| Hub.mod | A copy of your manifest. |
| Hub.log(message) | Writes *[<your id>] message* to UE4SS.log and the Mod log. |
| Hub.dataPath(name) | Full path for your own file: %LOCALAPPDATA%\MISERY\Saved\MiseryMods.<id>.<name>. Survives updates and reinstalls. |
| Hub.readData(name), Hub.writeData(name, text) | Read and write that file; writes go to a temporary file first, so a crash never leaves half a file (API level 10). |
| Hub.userFiles(folder, extensions) | Files the player put in ue4ss\Mods\MiseryModHub\<folder>, as a list of {name, path}; extensions such as {"ttf"} filter them. Read-only; API level 3. |
| Hub.settings(schema) | Adds your section to the Mods page and returns a settings handle. |
| Hub.onUnload(fn) | Runs fn before a hot reload; remove widgets and components your mod created. |
| Hub.mods(), Hub.isLoaded(id) | Every known mod with id, name, version, status and enabled; or whether one is loaded. |
| Hub.player(), Hub.slot() | Your own BP_PlayerInventory_C, never another co-op player's (its PlayerHUD and SGKCharacter lead to your screen and character); and the loaded save's slot name, or nil while none is loaded. In someone else's co-op game the slot is coop_ plus the host's name. API level 8. |
| Hub.share(value), Hub.shared(id) | Offer a table to other mods, or get the one a loaded mod offered (nil otherwise). API level 3. |
| Hub.ui | The widget-cloning kit (same as require("MiseryUI")). |
| Hub.modal | The game-style dialog (same as require("MiseryModal")). |
| Hub.layout | Places on-screen panels so mods do not overlap; see section 7. API level 6. |
| Hub.notify(text, color) | Shows a game-style note at the top of the screen. API level 6. |
| Hub.actions | Adds your own entries to the right-click menu of inventory items; see section 7. API level 6. |
| Hub.events | Tells your mod when a save loads, the player respawns, dies or saves, a day passes, an emission ends or a stat grows; see below. API level 7. |
| Hub.dev | For tools: dev.log(limit) returns the newest Mod log lines as {time, source, text, severity}, dev.reload() reruns every local mod like Reload local mods, dev.openLog() opens UE4SS.log. API level 11. |

**Data other mods share** (check for nil: the mod may not be installed):
- **Hub.shared("MiseryMap")**: *addMarker(key, {X, Y, Z}, label, {R, G, B})* puts a marker on the compass and mini-map, *removeMarker(key)* takes it away. Markers last until removed or until Map and Compass reloads; up to 64.
- **Hub.shared("MiseryChronicle")**: *note(text)* adds a line to the player's chronicle with the in-game day and time.
- **Hub.shared("MiseryStorage")**: *containers(radiusMeters)* lists nearby storage with key, name, role, distance and an *items()* function; *item(id)* gives name, category, weight and maxStack; *places()* lists named or role-marked containers with their position. Read-only. A container scan takes milliseconds, so call it from a button or every few seconds, not every frame.
HelloHub's last two buttons use both.

**Hub.events** (API level 7) hooks the game once for every mod, so you need no RegisterHook of your own for these:
```lua
local handle = Hub.events.on("load", function(event) end)   -- event.slot, event.first
handle.off()                                                -- stop listening
```
- **load**: a save finished loading. *slot* is its slot name, *first* is true for the first load since the game started, *client* is true in someone else's co-op game, where the host saves and the save event never fires. Subscribe while a save is already loaded and your handler runs once within a second.
- **respawn**: the player came back after dying, in the same save, without a load. *slot*. Loading a save in game, even the same slot, is a load, not a respawn.
- **death**: the player died (not an NPC). *location* is {X, Y, Z}, or nil if it could not be read.
- **save**: the game saved. *slot* is the slot written; an autosave's ends in _Auto.
- **day**: the in-game day changed. *day* is the day of the year (1 to 360), *passed* how many days went by (1 to 30).
- **emission**: the player lived through an emission. *count* is the new total for the save.
- **emissionNear**: the next emission is two minutes away. *left* is the time in seconds (API level 12).
- **zone**: the player moved to another kind of place. *zone* and *from* look like Hub.zone() (API level 12).
- **stat**: the game added to one of the player's stats. *name* such as "WOLF_KILLED", *amount*.
Every event also carries *slot*. Day and emission stay quiet for 10 seconds after a load or respawn, so values the game restores never count as new. Handlers run on the game thread; an error is logged under your mod and never stops other mods' handlers. Handlers are removed when your mod unloads.

## 5. Zone Director events
**Hub.shared("MiseryDirector")** runs one event at a time, on the host only, and picks the next one from player state. Check for nil: the Zone Director may not be installed.
- *register(event)* adds yours to the automatic picks. It needs *id*; *start(ctx, options)*, which returns a run table or nil and a reason; and *step(run, ctx)*, which runs once a second and returns an outcome such as "cleared" when the event ends.
- Optional fields: *zones* weights by where the player stands ({zone = 2, wild = 1, base = 0}); *canStart(ctx, options)* returns false and a reason to skip; *stop(run, ctx, outcome)* cleans up; *onDeath(run, ctx)* may return an outcome; *anywhere = true* marks an event that spawns nothing.
- *ctx* gives *pawn*, *here* {X, Y, Z}, *notify(text)*, *mark(key, spot, label, color)*, *unmark(key)*, *journal(text)* and *spot(nearM, farM)*, a reachable point around the player. *options* holds the difficulty's guards, pack and lead.
- *start(id)* starts an event now and returns true, or false and a reason; *active()* returns the running id or nil.
Spread spawns over steps, one actor per step, and check IsValid before touching anything you spawned.

## 6. Settings
```lua
local settings = Hub.settings({
    title = "Hello Hub",                                  -- section heading, default: your mod name
    description = "Greets you when you open the menu.",   -- line at the top of your mod's page
    { key = "ask", label = "Ask on open", type = "toggle", default = false,
      group = "Greeting", description = "Shows a dialog first." },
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
- **group** puts a heading above each run of entries with the same group; the search box finds groups too. **description** adds a small line under an entry, or at the top of your mod's page when set on the schema. API level 4; older Hubs ignore both.

**Translations**: the English text is the key, and missing entries fall back to it.
```lua
local T = Hub.translate({ ru = { ["Greeting"] = "Приветствие", ["%d items"] = "%d предметов" } })
T("Greeting"); T("%d items", 5)                           -- formats like string.format
Hub.settings({ title = "Hello Hub", translate = T, ... }) -- labels, choices, groups, descriptions and button text get translated
```
Hub.language is "en" or "ru": the player's Steam language, or their pick under MISERY Mod Hub on the Mods page. It is fixed until the next start.

## 7. UI kit
The Hub's own mods never hand-build layouts: they copy the game's live widget trees so fonts, textures and spacing match.
- **Hub.ui.clone(source, outer, options)** copies a widget tree with styles and slots and returns the copy plus a name-to-widget map. Options: *skip* (function: leave a widget out), *hide* (function: copy it hidden), *leaf* (set of names whose children are not copied), *wrap* (name to function that wraps the copy).
- **find(root, name)**, **treeRoot(userWidget)**, **children(panel)**, **copyStyle(target, source)**, **copySlot(slot, sourceWidget)**, **setText(textBlock, text)**, **fitText(outer, textBlock)** (shrinks long text to fit), **make(outer, "Border")**.
- **surface(hud, content, padding)** returns the dark framed panel the Hub's own mods use for maps, boards and the journal; it scales to any size. Stretch it under your widgets, or pass *content* with a number or margin as *padding* to wrap it. API level 9.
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
*choices = { { label = "Expedition", value = "exp" }, ... }* with *value* shows a list to pick from instead (without range); onConfirm gets the picked value and *format* fills the subtitle for it. API level 5.
Hub.modal.isOpen(), Hub.modal.close(), Hub.modal.choose(value) and Hub.modal.confirm() are there too; the Hub handles input while it is open. isOpen() sees any mod's dialog, but close, choose and confirm act only on a dialog your mod opened. Pass cancel = false for a dialog with one button.

**Hub.view** (API level 12) is the quickest way to a panel. It takes rows of text, looks like the game and follows the player's text size and contrast settings:
```lua
local panel = Hub.view.panel({ id = "status", title = "My mod", edge = "right" })   -- same options as Hub.layout.panel
panel.show({ { text = "Base", tone = "heading", step = "heading" }, { text = "Stove: Out of fuel", tone = "danger" }, "Plain text" })
panel.hide()
```
Call show again whenever something changes; only rows that differ are redrawn. Hub.view.tones() lists the colours. The Text styles page in Dev Tools shows them all.

**Hub.layout** (API level 6) keeps panels from different mods apart. Build your widget as usual, then let the Hub place and show it:
```lua
local panel = Hub.layout.panel({
    id = "board", title = "Base board", edge = "right", order = 20,   -- right, left, bottomleft, bottomright
    settings = settings, modeKey = "board", toggleKey = "boardKey",    -- a choice setting with hud, inventory, always, off
    cycle = { "hud", "always", "inventory", "off" }, labels = { hud = "On screen" },
    avoidContainers = true,                                            -- step aside while a container is open
})
panel.attach(hud, myBorder)      -- the Hub adds it to the HUD and positions it
panel.show(hasContent)           -- your content flag; the Hub decides visibility from screen and mode
Hub.layout.claim("bigmap")       -- a full-screen view: every panel hides until release("bigmap")
Hub.layout.reserve("minimap", "right", 0.28)   -- keep the top 28% of the right edge free
local screen = Hub.layout.screen()             -- inventory, container, paused, fullscreen, view size
```
Panels on one edge stack by order below reserved space; the toggle key cycles the mode, saves it and shows a note. Panels, claims and reserves are removed when your mod unloads.

**Hub.actions** (API level 6) adds entries to the menu the game opens when you right-click an item in an inventory:
```lua
local action = Hub.actions.item({
    id = "store", label = "STORE",                                  -- upper case like the game's labels
    when = function(itemId, inventory, slotIndex) return true end,  -- show the entry for this item?
    run = function(itemId, inventory, slotIndex) end,               -- clicked; the menu is already closed
})
action.press()     -- runs the entry on the open menu as if clicked; false when it is not shown
action.remove()
```
*inventory* is the item's inventory component and *slotIndex* its top-left cell. The entry copies the game's own buttons, sits below the game's actions and appears only while *when* returns true; keep *when* quick, it runs each time the menu opens. Move items in *run* only through the game's RPCs. Entries are removed when your mod unloads.

## 8. Rules that keep the game stable
- Never use LoopAsync or run Lua off the game thread; UE4SS 4.0.0 does not lock async Lua, and the game crashes. Use LoopInGameThreadWithDelay, LoopInGameThreadAfterFrames and hooks.
- Check object:IsValid() before calling anything on a game object. pcall cannot catch the crash from a dead object.
- On Blueprint functions, the first RegisterHook callback runs after the function returns, and the second never fires.
- Returning true does not stop LoopInGameThreadWithDelay or LoopInGameThreadAfterFrames. Keep the handle they return and call CancelDelayedAction(handle) from inside the callback.
- Keep work per frame small: spread scans over several frames and cache what you read.
- Write files only through Hub.dataPath, never into the game or Workshop folders.

## 9. Test locally
1. Install the Hub once (Install.cmd in its Workshop folder).
2. Put your folder in **MISERY\Binaries\Win64\ue4ss\Mods\MiseryModHub\mods\**. To start from HelloHub under your own id, run **examples\NewMod.cmd** from the Hub's source repo; it finds the game and creates the folder there.
3. Start the game and check the Mod log on the Mods page, or ue4ss\UE4SS.log, for *[MiseryModHub] loaded <id>*.
4. Bind Reload local mods under MISERY Mod Hub on the Mods page. Pressing it reruns every local mod after removing its hooks and loops; the log lists what each unload removed.
Autocomplete: open the mod folder in VS Code with the Lua extension (LuaLS). HelloHub ships types/hub.lua and .luarc.json, which describe the whole Hub API, the shared Map and Storage data and the UE4SS globals.
A local copy wins over a Workshop copy with the same id, so you can test an update while subscribed. Changes to the Hub itself and to Workshop mods still need a restart.
The {item:devtools} mod adds an inspector for what you look at and the widgets on screen, a Lua console on the game thread, safe teleports, the Mod log on screen and a Reload button.

## 10. Publish
- Upload the mod folder itself as the item content, with misery-mod.lua at its root.
- On the item page, use Add/Remove Required Items to add **MISERY Mod Hub**, so Steam offers it to your subscribers.
- Bump the version for each update and never change the id.
- Optional: a **CHANGES.txt** next to misery-mod.lua feeds the "What's new" section on your mod's page and the update count on the Mods button. Each block is a version on its own line followed by one note per line; separate blocks with a blank line, newest first.
The HelloHub example in the Hub's source repo ({repo}, folder examples/HelloHub) covers all of the above in about 50 lines. Moving a Mods Framework mod over? See the {guide:porting}.
**MiseryKit mods** (Hub 1.14.0): a Workshop item laid out as MISERY\Binaries\Win64\ue4ss\Mods\<Name>\Scripts\main.lua that requires "MiseryKit" runs under the Hub as MK_<Name>, with a switch, its settings, the Mod log and safe mode. The Hub carries its own copy of the MiseryKit API (MIT licence), so players need neither MiseryKit nor a ue4ss\Mods copy. When MiseryKit itself is installed in ue4ss\Mods and the mod is there too, the Hub leaves it to MiseryKit. Lens effects that need a pak file do not load under the Hub.

## 11. Game reference
What the Hub's own mods rely on, all read through UE4SS. Struct fields carry the game's Blueprint suffixes; copy them exactly.
- **Player**: FindAllOf("BP_PlayerInventory_C"), skipping the Default__ object. Fields: SGKCharacter (the pawn, BP_SGKMasterCharacter_C), PlayerHUD (BP_InventoryHUD_C, whose root canvas HUDCanvasPanel takes extra HUD widgets), InventoryOpen. The view direction is pawn:GetController():GetControlRotation().
- **Save slot**: Hub.slot(); keep per-save files apart with it. BP_SaveSystem_C.SlotName belongs to the host's save; a co-op guest has none of its own.
- **Containers**: BP_MasterInventory_C components. Player-built storage has an owner that IsA BP_MasterStorageBuildPart_C. InventoryDetails holds the grid width and name; Inventory is an array of cell structs.
- **Moving items**: player:ServerMoveItem(fromSlot, toSlot, rotated, split, 0) goes through the game's own action, so it is safe in co-op; split moves half a stack, rounded down. Never write inventory arrays directly.
- **Item catalog**: FindFirstOf("BP_SGKGameInstance_C"): CachedItemIDToDetailsIndex maps an item id to a row of CachedItemDetails. MaxStack only counts when AllowStacking is true. Reading all rows takes about 14 ms, so spread it over frames.
- **Recipes**: DataTables /Game/SurvivalGameKitV2/Blueprints/Items/MasterLists/MasterCraftingRecipeList and MasterCookingList, read with ForEachRow.
- **Stoves, smelters and planters**: BP_CookingComponent_C. CookingSlots counts each slot's Time down; SwitchedOn, RequireFuel and FuelItems describe fuel (planters take Ash or Poop).
- **What the player looks at**: the visible BP_ItemName_C plate's LastActor.
- **Death**: BP_SGKMasterCharacter_C:OnDied also fires for NPCs; compare the character with the player's pawn.
```lua
cell:      Occupied_7_0F396F8C4E8A3B8E24C3BF9D4E366AAC, RootIndex_4_31C49987405FF01267287D9E3381FC5E,
           SelfIndex_2_277281E743D41F5A7B4963B58ABB6819, Item_10_95D912F14C7740665FD844AF7EA87327
item:      ID_2_84C2CB8945979246059C568DCD463423, Amount_5_62DB2267439500D86A52E0B2266494D2,
           Rotated_18_66B00C8648A7E3BEB56C4282929D015D
details:   ContainerColumns_14_F97E5A5744D6545EC3C5FD967C512BF1, ContainerName_12_EE9C9F0B4A29370B9E8EF09A188E8C15
slot:      { InvComponent_5_A1D58E004822DA933B61B28C627EDF23 = inventory, Index_4_ABD9C3F64229CF5D88D6FC8CCDD577B6 = cell }
item row:  Name_126_D03100674B3BD75EEF9FD9A1E4F9CC34, Weight_7_794436A247BB7BC85C7BF3BC8B1D13BA,
           MaxStack_18_C57243124FFDE0AB28797AA6F2C1E5F5, AllowStacking_48_02CFD0D74B05709E8E432E824709C714
cooking:   ItemID_12_BF71A7764CB5AA9C7414C8B6682828FC, Time_6_51E1F19A4EC9904979CC80B79F2EEE7B
```
Storage Overhaul (storage_core.lua) and Survival Info (data.lua) in their public repos show each of these in working code.

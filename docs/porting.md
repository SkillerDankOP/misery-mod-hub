# Porting a Mods Framework mod to MISERY Mod Hub
A Mods Framework item is a plain UE4SS Lua mod plus a bridge file. The same Lua runs under MISERY Mod Hub with a manifest instead of the bridge file, and players get a settings page, a mod switch and safe mode for it. Most ports take a few minutes.

Since Hub 1.4.0 your Mods Framework item already runs under the Hub unchanged, listed with an MF tag. Porting is still worth it: only a ported mod gets its own settings section, a real name and version, translations and hot reload.

## 1. What changes in the item
| Mods Framework item | Hub item |
|---|---|
| misery-ue4ss-bridge.txt (format=1, entry=Mods/<Name>/Scripts/main.lua) | misery-mod.lua at the item root |
| Mods/<Name>/enabled.txt | Not needed: players switch mods on the Mods page |
| Mods/<Name>/Scripts/main.lua | Scripts/main.lua, or any path the manifest names |
| Required item: Mods Framework | Required item: MISERY Mod Hub |
Ship one format per item. An item with both files would run twice for players who have both loaders installed.

## 2. Move the files
1. Move the **Scripts** folder from Mods/<Name>/ to the item root, then delete the empty Mods folder, enabled.txt and misery-ue4ss-bridge.txt.
2. Add **misery-mod.lua** next to Scripts:
```lua
return {
    id = "EasyNeeds",            -- keep your old folder name; never change it later
    name = "Easy Needs",
    version = "1.0.0",
    entry = "Scripts/main.lua",
    requires = { "MiseryModHub" },
    hub = "1.2.0",
}
```
3. Copy the folder to MISERY\Binaries\Win64\ue4ss\Mods\MiseryModHub\mods\, start the game and open Settings, then Mods. Your mod is listed as On, and the Mod log shows *loaded EasyNeeds*.
Your script runs unchanged at this point: FindAllOf, RegisterHook, the loop functions and require of modules next to main.lua all work as before.

## 3. What behaves differently
- **Globals**: each Hub mod has its own global table. Globals you set stay inside your mod, so mods cannot clash, and you cannot reach another mod's globals.
- **require** looks in your entry script's folder first, then the Hub's shared modules, then UE4SS's own.
- **Files**: write through Hub.dataPath("name.txt") instead of paths next to your script. The Workshop folder is replaced on every update.
- **Errors**: an error while loading stops only your mod and is shown on its page in the Mods list. Errors inside hooks and loops are listed in the Mod log.
- **Safe mode**: if the game crashes while your mod loads twice in a row, the Hub switches it off and says why.

## 4. Turn constants into settings
Most Mods Framework mods ship one variant per value (50%, 25%, ...). With the Hub, one item covers them all:
```lua
local settings = Hub.settings({
    title = "Easy Needs",
    { key = "hunger", label = "Hunger drain", type = "number", min = 0.1, max = 1, step = 0.05, default = 0.5, display = "percent" },
    { key = "thirst", label = "Thirst drain", type = "number", min = 0.1, max = 1, step = 0.05, default = 0.5, display = "percent" },
})
-- read settings.hunger where the code used a constant; changes apply within a second
```
Replace RegisterKeyBind with a keybind setting so players can pick the key:
```lua
local settings = Hub.settings({ { key = "toggleKey", label = "Toggle bars", type = "keybind", default = "F6" } })
settings.onPress("toggleKey", function() end)
```

## 5. Hot reload while you work
Bind Reload local mods under MISERY Mod Hub on the Mods page. Pressing it removes your hooks and loops and runs your mod again. Remove anything else you created, such as widgets and components, in Hub.onUnload:
```lua
Hub.onUnload(function()
    if widget and widget:IsValid() then widget:RemoveFromParent() end
end)
```

## 6. Publish the port
1. Update your existing Workshop item with the new folder as its content, so subscribers keep it.
2. Under Add/Remove Required Items, remove Mods Framework and add **MISERY Mod Hub**.
3. Say in the change note that players run the Hub's Install.cmd once; after that, updates arrive through Steam.
The {guide:modding} covers the whole Hub API, the UI kit and the rules that keep the game stable.

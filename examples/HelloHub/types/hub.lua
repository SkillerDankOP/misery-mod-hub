---@meta

---@class HubManifest
---@field id string
---@field name string
---@field version string
---@field entry string
---@field requires string[]
---@field workshop table<string, string>
---@field hub string?
---@field description string? One or two sentences on the mod's page in the Mods menu; API level 4.
---@field author string? Shown on the mod's page; API level 4.

---@class HubChoice
---@field value any
---@field label string

---@class HubSettingEntry
---@field key string
---@field label string
---@field type "toggle"|"choice"|"number"|"keybind"|"button"
---@field default any
---@field min number?
---@field max number?
---@field step number?
---@field display "percent"?
---@field choices HubChoice[]?
---@field text string? Button label.
---@field confirm boolean? Button asks for a second click.
---@field restart boolean?
---@field group string? Heading over each run of entries that share it; searchable; API level 4.
---@field description string? Small line under the row; API level 4.

---@class HubSettingsSchema
---@field title string?
---@field description string? Line at the top of the mod's page; API level 4.
---@field translate fun(text: string, ...: any): string? Also translates group and description.
---@field [integer] HubSettingEntry

---@class HubSettings
---@field [string] any Current value of each setting, always valid.
local HubSettings = {}

---@param fn fun(changedKeys: string[], handle: HubSettings)
function HubSettings.onChange(fn) end

---@param key string
---@param fn fun(handle: HubSettings)
function HubSettings.onPress(key, fn) end

---@param key string
---@param value any
function HubSettings.set(key, value) end

---@return table<string, any>
function HubSettings.values() end

---@class HubModInfo
---@field id string
---@field name string
---@field version string
---@field source "local"|"workshop"
---@field status "loaded"|"disabled"|"error"|"pending"|"outdated"|"external"
---@field problem string?
---@field overlap string?
---@field enabled boolean
---@field update string?
---@field description string? From the manifest; API level 4.
---@field author string? From the manifest; API level 4.

---@class HubPlayerFile
---@field name string
---@field path string

---@class HubModalSpec
---@field title string
---@field text string?
---@field subtitle string?
---@field range { min: number, max: number, value: number }?
---@field presets { label: string, value: number }[]?
---@field format fun(value: any): string?
---@field input { value: string?, hint: string? }?
---@field choices { label: string, value: any }[]? API level 5: a list to pick from instead of range.
---@field value any? The choice selected when the dialog opens.
---@field instant boolean? API level 12: clicking a choice confirms it at once.
---@field confirm string?
---@field cancel string?
---@field onConfirm fun(value: any)?
---@field onCancel fun()?

---@class HubModal
local HubModal = {}
---@param spec HubModalSpec
function HubModal.open(spec) end
---@return boolean
function HubModal.isOpen() end
function HubModal.close() end
---@param value any Selects a choice, sets the slider or fills the text field.
---@return boolean
function HubModal.choose(value) end
---@return boolean
function HubModal.confirm() end

---@class HubCloneOptions
---@field skip fun(widget: any, name: string, kind: string): boolean?
---@field hide fun(widget: any, name: string, kind: string): boolean?
---@field leaf table<string, boolean>?
---@field wrap table<string, fun(copy: any): any>?

---@class HubUI
local HubUI = {}
---@param source any
---@param outer any
---@param options HubCloneOptions?
---@return any copy
---@return table<string, any> byName
function HubUI.clone(source, outer, options) end
---@return any?
function HubUI.find(root, name) end
---@return any?
function HubUI.treeRoot(userWidget) end
---@return any[]
function HubUI.children(panel) end
function HubUI.copyStyle(target, source) end
function HubUI.copySlot(slot, sourceWidget) end
---@param text string
function HubUI.setText(textBlock, text) end
---@return any
function HubUI.fitText(outer, textBlock) end
---@param class string UMG class name such as "Border" or "TextBlock".
---@return any?
function HubUI.make(outer, class) end
---@param hud any The player's HUD widget; owns the new widgets and supplies the frame style.
---@param content any? Widget placed inside the surface.
---@param padding number|table? Space around content.
---@return any? overlay Dark framed panel that scales to any size; API level 9.
function HubUI.surface(hud, content, padding) end
---@param kind "margin"|"color"|"slateColor"|"vector"|"brush"|"font"|"transform"|"childSize"|"buttonStyle"
---@return any?
function HubUI.structValue(object, property, kind) end
---@return boolean
function HubUI.valid(object) end
---@return any
function HubUI.try(fn) end
---@return string
function HubUI.className(object) end
---@return string
function HubUI.nameOf(object) end
function HubUI.clear(panel) end

---@class MiseryMapShared
local MiseryMapShared = {}
---@param key string
---@param position { X: number, Y: number, Z: number? }
---@param label string
---@param color { R: number, G: number, B: number, A: number? }?
---@return boolean added False when the key is invalid or 64 markers exist.
function MiseryMapShared.addMarker(key, position, label, color) end
---@param key string
function MiseryMapShared.removeMarker(key) end

---@class MiseryStorageItem
---@field id string
---@field name string
---@field category "weapons"|"ammo"|"gear"|"tools"|"medical"|"food"|"resources"|"building"|"artifacts"|"other"
---@field weight number
---@field maxStack integer
---@field amount integer? Only for items read from a container.

---@class MiseryStorageContainer
---@field key string
---@field name string
---@field role string
---@field distance number Meters from the player.
---@field items fun(): MiseryStorageItem[]

---@class MiseryStoragePlace
---@field X number
---@field Y number
---@field Z number
---@field role string?
---@field name string?

---@class MiseryStorageShared
local MiseryStorageShared = {}
---@param radiusMeters number? Scans take milliseconds; call from a button or every few seconds.
---@return MiseryStorageContainer[]
function MiseryStorageShared.containers(radiusMeters) end
---@param id string
---@return MiseryStorageItem
function MiseryStorageShared.item(id) end
---@return MiseryStoragePlace[]
function MiseryStorageShared.places() end

---@class HubPanelSpec
---@field id string
---@field title string? Shown in the note when the toggle key switches modes.
---@field edge "right"|"left"|"bottomleft"|"bottomright"?
---@field order number? Lower stacks first along the edge.
---@field settings HubSettings? Handle that holds the mode choice.
---@field modeKey string? Choice setting with values hud, inventory, always, off.
---@field toggleKey string? Keybind setting that cycles the mode.
---@field cycle string[]? Mode order for the toggle key.
---@field labels table<string, string>? Mode names for the note.
---@field avoidContainers boolean? Hide while a container is open in the inventory.

---@class HubPanel
local HubPanel = {}
---@return boolean attached
function HubPanel.attach(hud, widget) end
---@param hasContent boolean
---@return boolean visible
function HubPanel.show(hasContent) end
---@return boolean
function HubPanel.visible() end
---@return boolean Whether the current screen and mode would show the panel.
function HubPanel.allowed() end
function HubPanel.detach() end
function HubPanel.remove() end

---@class HubScreen
---@field ready boolean
---@field inventory boolean
---@field container boolean
---@field paused boolean
---@field fullscreen boolean
---@field view { width: number, height: number }?

---@class HubLayout
local HubLayout = {}
---@param spec HubPanelSpec
---@return HubPanel
function HubLayout.panel(spec) end
---@return HubScreen
function HubLayout.screen() end
---@param id string
function HubLayout.claim(id) end
---@param id string
function HubLayout.release(id) end
---@param id string
---@param edge "right"|"left"|"bottomleft"|"bottomright"
---@param share number Fraction of the viewport height kept free from that edge.
function HubLayout.reserve(id, edge, share) end
---@param id string
function HubLayout.unreserve(id) end
---@param fn fun(screen: HubScreen) Runs within a frame when the inventory, a container or the pause state changes; API level 12.
---@return { remove: fun() }
function HubLayout.onScreen(fn) end

---@alias HubTone "text"|"dim"|"heading"|"warning"|"danger"|"good"|"info"
---@alias HubStep "small"|"body"|"heading"|"large"

---@class HubViewRow
---@field text string
---@field tone HubTone? Default "text".
---@field step HubStep? Text size; default is the panel's step.

---@class HubViewPanelSpec: HubPanelSpec
---@field frame boolean? false leaves out the metal frame and gives the text a shadow instead.
---@field step HubStep? Text size of rows that name none; default "body".

---@class HubViewPanel
local HubViewPanel = {}
---@param rows (string|HubViewRow)[] The panel's whole content; only what changed is redrawn. An empty list hides it.
---@return boolean visible
function HubViewPanel.show(rows) end
function HubViewPanel.hide() end
---@return boolean
function HubViewPanel.visible() end
---@return boolean allowed Whether the player's settings and the screen let the panel show now.
function HubViewPanel.allowed() end
---@return string? mode Next value of the panel's cycle setting.
function HubViewPanel.cycle() end
function HubViewPanel.remove() end

---@class HubView
local HubView = {}
---@param spec HubViewPanelSpec
---@return HubViewPanel
function HubView.panel(spec) end
---@param tone HubTone
---@return { R: number, G: number, B: number, A: number } color Follows the player's contrast setting.
function HubView.color(tone) end
---@return HubTone[]
function HubView.tones() end

---@class HubItemActionSpec
---@field id string
---@field label string Upper case like the game's own entries.
---@field when (fun(itemId: string, inventory: userdata, slotIndex: integer): boolean)? Show the entry for this item; runs each time the menu opens.
---@field run fun(itemId: string, inventory: userdata, slotIndex: integer) Called after the menu closed; slotIndex is the item's top-left cell.

---@class HubItemAction
local HubItemAction = {}
---@return boolean pressed False when the menu is closed or the entry is not shown.
function HubItemAction.press() end
function HubItemAction.remove() end

---@class HubActions
local HubActions = {}
---@param spec HubItemActionSpec
---@return HubItemAction
function HubActions.item(spec) end

---@alias HubEventName "load"|"respawn"|"death"|"save"|"day"|"emission"|"stat"|"zone"|"emissionNear"

---@class HubEvent
---@field slot string Loaded save slot; for save, the slot written.
---@field first boolean? load: true for the first load since the game started.
---@field location { X: number, Y: number, Z: number }? death: where the player died, nil if unreadable.
---@field day integer? day: day of the in-game year, 1 to 360.
---@field passed integer? day: days since the last day event, 1 to 30.
---@field count integer? emission: emissions survived in this save, after the new one.
---@field name string? stat: stat name such as "WOLF_KILLED".
---@field amount number? stat: amount added.
---@field zone HubZone? zone: where the player is now; API level 12.
---@field from HubZone? zone: where the player was before; API level 12.
---@field left number? emissionNear: seconds until the emission, 120 or less; API level 12.

---@class HubEventHandle
local HubEventHandle = {}
function HubEventHandle.off() end

---@class HubEvents
local HubEvents = {}
---@param name HubEventName
---@param fn fun(event: HubEvent) Runs on the game thread; an error is logged under your mod and stops only this call.
---@return HubEventHandle
function HubEvents.on(name, fn) end

---@class MiseryChronicleShared
local MiseryChronicleShared = {}
---@param text string Up to 200 characters.
---@return boolean added
function MiseryChronicleShared.note(text) end

---@class HubLogEntry
---@field time string Clock time such as "22:36:48".
---@field source string Mod id or [tag] of the line, "Lua" when it has none.
---@field text string
---@field severity "info"|"warning"|"error"

---@class HubDev
local HubDev = {}
---@param limit integer? Newest lines to return, default 40.
---@return HubLogEntry[] lines Newest first, from every mod's Mod log.
function HubDev.log(limit) end
---@return integer loaded, integer total Reruns every local mod like Reload local mods.
function HubDev.reload() end
---@return boolean opened Opens UE4SS.log in the default text editor.
function HubDev.openLog() end

---@class HubZone
---@field kind "hub"|"base"|"zone"|"wild"
---@field hub boolean Inside the safe hub where the traders are.
---@field trader boolean Same as hub: every trader lives in the safe hub.
---@field base boolean Inside one of the game's base build zones.
---@field safe boolean hub or base: the quiet places where no zone ambience or events belong.
---@field level string? World preset under the player, such as "L_SafeHub" or "L_Meadows04"; nil in the base bunker or out on open terrain.

---@class HubApi
---@field version string Hub version.
---@field api integer API level, 12 since Hub 1.15.0.
---@field mod HubManifest Copy of this mod's manifest.
---@field language "en"|"ru"
---@field ui HubUI
---@field modal HubModal
---@field layout HubLayout
---@field view HubView Panels in the game's style from plain rows of text; API level 12.
---@field actions HubActions Entries in the inventory item right-click menu; API level 6.
---@field events HubEvents Game lifecycle events hooked once by the Hub; API level 7.
---@field dev HubDev Mod log, hot reload and UE4SS.log for tools; API level 11.
---@field zone fun(): HubZone? Where the player stands, from the game's own level and build zone data; API level 12.
Hub = {}

---Cheap to call often: the Hub reads the game twice a second and holds a new zone for a second at a border.
---@return HubZone? nil when no world is loaded
function Hub.zone() end

---@class HubWorld
---@field time number Game clock from 0 to 2400, such as 1350 for 13:30.
---@field clock string "13:30"
---@field night boolean 18:00 to 06:00, when the game's clock runs faster.
---@field day integer? Day of the in-game year, 1 to 360.
---@field weather "sunny"|"cloudy"|"rainy"|"thunder"|nil
---@field rain number Rain strength from 0 to 1.
---@field emission number? Seconds until the next emission; nil while the game holds its timer.

---Time, weather and the emission countdown, read twice a second for every mod; API level 12.
---@return HubWorld? nil when no world is loaded
function Hub.world() end

---@param text string
---@param color { R: number, G: number, B: number, A: number? }?
---@return boolean shown
function Hub.notify(text, color) end

---@param message any
function Hub.log(message) end

---@param name string
---@return string path Full path in %LOCALAPPDATA%\MISERY\Saved for this mod's own file.
function Hub.dataPath(name) end

---@param name string
---@return string? text This mod's data file, or nil when it does not exist; API level 10.
function Hub.readData(name) end

---@param name string
---@param text string
---@return boolean ok Written to a temporary file, then swapped in, so a crash never leaves half a file; API level 10.
function Hub.writeData(name, text) end

---@param folder string Hub subfolder the player fills, such as "fonts".
---@param extensions string[]?
---@return HubPlayerFile[]
function Hub.userFiles(folder, extensions) end

---@param schema HubSettingsSchema
---@return HubSettings
function Hub.settings(schema) end

---@param translations table<string, table<string, string>>
---@return fun(text: string, ...: any): string
function Hub.translate(translations) end

---@param fn fun() Runs before a hot reload; remove widgets and components the mod created.
function Hub.onUnload(fn) end

---@return HubModInfo[]
function Hub.mods() end

---@param id string
---@return boolean
function Hub.isLoaded(id) end

---@param value table
function Hub.share(value) end

---@overload fun(id: "MiseryMap"): MiseryMapShared?
---@overload fun(id: "MiseryStorage"): MiseryStorageShared?
---@overload fun(id: "MiseryChronicle"): MiseryChronicleShared?
---@param id string
---@return table?
function Hub.shared(id) end

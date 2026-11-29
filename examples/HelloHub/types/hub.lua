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

---@class MiseryChronicleShared
local MiseryChronicleShared = {}
---@param text string Up to 200 characters.
---@return boolean added
function MiseryChronicleShared.note(text) end

---@class HubApi
---@field version string Hub version.
---@field api integer API level, 5 since Hub 1.6.0.
---@field mod HubManifest Copy of this mod's manifest.
---@field language "en"|"ru"
---@field ui HubUI
---@field modal HubModal
Hub = {}

---@param message any
function Hub.log(message) end

---@param name string
---@return string path Full path in %LOCALAPPDATA%\MISERY\Saved for this mod's own file.
function Hub.dataPath(name) end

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

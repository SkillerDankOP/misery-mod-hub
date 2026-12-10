local Settings = require("settings")

local KitShim = {}

local KIT_FOLDER = ((debug.getinfo(1, "S").source or ""):match("^@(.+)\\[^\\]+$") or ".") .. "\\kit"
local PARTS = { "find", "config", "game", "net", "data", "input" }

local function loadPart(env, part)
    local path = KIT_FOLDER .. "\\" .. part .. ".lua"
    local text = Settings.readFile(path)
    if not text then error("MiseryKit part missing: " .. path, 0) end
    local chunk = assert(load(text, "@MiseryKit/" .. part .. ".lua", "t", env))
    return chunk()
end

function KitShim.build(env, record, api)
    local Kit = loadPart(env, "core")
    Kit.Hub = {
        id = record.id,
        folder = record.folder,
        language = api.language,
        stepPath = api.dataPath("step.txt"),
        dataPath = api.dataPath,
        settings = api.settings,
        onUnload = api.onUnload,
        describe = function(opts)
            local manifest = record.manifest
            local title = Kit.Text(opts.title)
            if type(title) == "string" and title ~= "" then record.name = title end
            local description = Kit.Text(opts.description)
            if type(description) == "string" and description ~= "" then manifest.description = description:gsub("[\r\n]+", " ") end
            if type(opts.author) == "string" then manifest.author = opts.author end
            if opts.version ~= nil then record.version = tostring(opts.version) end
        end,
    }
    for _, part in ipairs(PARTS) do
        local install = loadPart(env, part)
        install(Kit)
    end
    return Kit
end

function KitShim.install(env, record, api)
    local kit
    local fallback = env.require
    env.require = function(name)
        if name == "MiseryKit" or (type(name) == "string" and name:match("^MiseryKit%.")) then
            if not kit then kit = KitShim.build(env, record, api) end
            return kit
        end
        return fallback(name)
    end
end

return KitShim

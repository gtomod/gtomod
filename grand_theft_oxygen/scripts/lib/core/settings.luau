-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Every setting, button and live line the mod offers. The panel and the VISE Menu page are
-- both built from this list, so whatever registers here shows up in both.

export type Item = {
    kind: string, -- "number", "switch", "choice", "action" or "info"
    tab: string,
    key: string,
    label: string | () -> string,
    help: string,
    default: any,
    -- number: the panel moves from `min` to `max` by `step`; the VISE Menu goes round `presets`
    unit: string?,
    min: number?,
    max: number?,
    step: number?,
    presets: { number }?,
    options: { string }?, -- choice
    was: any, -- the default in older versions, or a list of them: a saved value that is the same follows the new one, once
    unless: { string }?, -- keys that may hold the new default already, and then the saved value stays
    renamed: { [string]: string }?, -- choice: what options were called before, for values saved then
    run: (() -> ())?, -- action
    closes: boolean?, -- action: close the panel first
    shown: (() -> boolean)?, -- not there while this says no. Only in our own screen
    text: (() -> string)?, -- info
    has_help: boolean?, -- info: can be stepped onto, to read its help
}

local Host = require("@/host")

local Settings = {}

-- The current values, by key. Read these freely, but change them with Settings.set.
local own: { [string]: any } = {}
local fixed: { [string]: any } = {}
Settings.values = setmetatable({}, {
    __index = function(_, key)
        local value = fixed[key]
        return if value == nil then own[key] else value
    end,
    __newindex = own,
}) :: any
Settings.items = {} :: { Item }

local by_key: { [string]: Item } = {}
local listeners: { [string]: { (any) -> () } } = {}

-- Whether a setting may have this value.
function Settings.fits(item: Item, value: any): boolean
    if item.kind == "number" then
        return type(value) == "number" and value >= item.min :: number and value <= item.max :: number
    elseif item.kind == "choice" then
        return table.find(item.options :: { string }, value) ~= nil
    end
    return type(value) == "boolean"
end

-- True when another setting holds the new default already, such as the same key for something else.
local function in_use(item: any): boolean
    for _, key in item.unless or {} do
        if Host.load(key) == item.default then
            return true
        end
    end
    return false
end

local function add(kind: string, spec: any)
    assert(type(spec.key) == "string" and by_key[spec.key] == nil, "a setting needs a key of its own")
    local item: Item = table.clone(spec)
    item.kind = kind
    item.help = item.help or ""
    if kind == "number" or kind == "switch" or kind == "choice" then
        assert(Settings.fits(item, item.default), spec.key .. " has a default it does not allow")
        local saved = Host.load(item.key)
        if item.renamed ~= nil and type(saved) == "string" then
            saved = item.renamed[saved] or saved
        end
        if item.was ~= nil and Host.load("moved_" .. item.key) ~= item.default then
            if (saved == item.was or (type(item.was) == "table" and table.find(item.was, saved) ~= nil)) and not in_use(item) then
                saved = item.default
                Host.save(item.key, saved)
            end
            Host.save("moved_" .. item.key, item.default)
        end
        Settings.values[item.key] = if Settings.fits(item, saved) then saved else item.default
    end
    by_key[item.key] = item
    table.insert(Settings.items, item)
end

function Settings.number(spec: any)
    add("number", spec)
end

function Settings.switch(spec: any)
    add("switch", spec)
end

function Settings.choice(spec: any)
    add("choice", spec)
end

function Settings.action(spec: any)
    add("action", spec)
end

function Settings.info(spec: any)
    add("info", spec)
end

function Settings.on_change(key: string, fn: (any) -> ())
    local list = listeners[key] or {}
    listeners[key] = list
    table.insert(list, fn)
end

local changed: { string } = {}
local quiet_for = 0.0

function Settings.set(key: string, value: any)
    if own[key] ~= value then
        quiet_for = 0
        if table.find(changed, key) == nil then
            table.insert(changed, key)
        end
    end
    own[key] = value
    Host.save(key, value)
    for _, fn in listeners[key] or {} do
        fn(value)
    end
end

-- Holds these at a value of their own, whatever the player picked, until it is called with an empty table.
-- The daily challenge uses it, so that everyone plays by the same rules.
function Settings.fix(values: { [string]: any })
    fixed = values
end

-- What the player picked, also while it is held at something else.
function Settings.picked(key: string): any
    return own[key]
end

function Settings.item(key: string): Item?
    return by_key[key]
end

-- Whether a setting is held like that now.
function Settings.is_fixed(key: string): boolean
    return fixed[key] ~= nil
end

-- Adds something to a choice, or takes it out again. A saved pick of it counts as soon as it is there.
function Settings.allow(key: string, option: string, allowed: boolean)
    local item = by_key[key]
    local options = item.options :: { string }
    local at = table.find(options, option)
    if allowed and at == nil then
        table.insert(options, option)
        if Settings.values[key] ~= option and Host.load(key) == option then
            Settings.set(key, option)
        end
    elseif not allowed and at ~= nil then
        table.remove(options, at)
        if Settings.values[key] == option then
            Settings.set(key, item.default)
        end
    end
end

function Settings.reset()
    for _, item in Settings.items do
        if item.default ~= nil and own[item.key] ~= item.default then
            Settings.set(item.key, item.default)
        end
    end
end

-- Every frame. Writes to the log what was changed, once the player has settled on a value.
function Settings.tick(dt: number)
    quiet_for += dt
    if #changed > 0 and quiet_for >= 1.5 then
        local words = {}
        for _, key in changed do
            table.insert(words, key .. "=" .. tostring(own[key]))
        end
        table.clear(changed)
        Host.log("settings changed: " .. table.concat(words, ", "))
    end
end

-- Every setting that is not at its default now, for the log.
function Settings.summary(): string
    local words = {}
    for _, item in Settings.items do
        if item.default ~= nil and Settings.values[item.key] ~= item.default then
            table.insert(words, item.key .. "=" .. tostring(Settings.values[item.key]))
        end
    end
    return if #words == 0 then "settings: all at their defaults" else "settings that are not at their default: " .. table.concat(words, ", ")
end

function Settings.label(item: Item): string
    local label = item.label
    return if type(label) == "function" then label() else label
end

return Settings

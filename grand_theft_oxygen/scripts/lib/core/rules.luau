-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The numbers the zombies live by: the player's settings, with whatever the running mode puts in their
-- place. Read Rules.values where a mode may want a say, and Settings.values everywhere else.
--
-- Some rules have no setting:
--   hunt_you     every zombie comes for you, and only stops for people right in its way
--   scan_zombies  how many zombies to look for people around at a time (1)
--   look_far      they notice people from far away, whatever the setting says
--   lose_radius  a zombie this many metres from you is lost (220)
--   head_only    a bullet through the head kills, and any other only slows them
--   harmless     special powers do not hurt you, and bites do not count for whoever is with you
--   car_is_safe  nobody pulls you out of a vehicle, or grabs you next to the one the mode is about
--   prices       multiplies what things cost

local Settings = require("@/core/settings")

local Rules = {}

local changed: { [string]: any } = {}
local forced: { [string]: any } = {}
local twists: { { [string]: (any) -> any } } = {}
local listeners: { () -> () } = {}
local more: { [string]: (any) -> any } = {}

Rules.values = setmetatable({}, {
    __index = function(_, key)
        if forced[key] ~= nil then
            return forced[key]
        end
        local value = changed[key]
        if value == nil then
            value = Settings.values[key]
        end
        for _, twist in twists do
            if twist[key] ~= nil then
                value = twist[key](value)
            end
        end
        if more[key] ~= nil then
            value = more[key](value)
        end
        return value
    end,
}) :: any

local function tell()
    for _, fn in listeners do
        fn()
    end
end

-- Puts these in place of the settings of the same name. An empty table gives the settings back.
function Rules.use(rules: { [string]: any })
    changed = rules
    tell()
end

-- Changes values on top of the settings and of the mode, in this order. Each entry has functions by key that
-- get the value and return the new one. Mutators use this.
function Rules.twist(list: { { [string]: (any) -> any } })
    twists = list
    tell()
end

-- One more change to a value, on top of the mutators and for good. An add-on that has its own reasons uses this, such as
-- the night; its function returns the value as it is when it has none.
function Rules.also(key: string, fn: (any) -> any)
    local first = more[key]
    more[key] = if first ~= nil then function(value)
        return fn(first(value))
    end else fn
end

-- Holds these, whatever the settings, the mode and the mutators say, until it gets an empty table. For test runs.
function Rules.force(rules: { [string]: any })
    forced = rules
    tell()
end

function Rules.on_change(fn: () -> ())
    table.insert(listeners, fn)
end

return Rules

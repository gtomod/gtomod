-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the mutators, switches that change how any mode plays. There is a goofy set and a
-- realistic set, each with a tab of its own, and any of them can be on together.
--
-- To add one, give it a line here:
--
--   key      a name for its setting, never changed again
--   name     what the panel calls it
--   set      "Goofy" or "Realistic"
--   help     a sentence for the panel
--   easy     true: it makes things easier, so a game with it does not count for best scores and unlocks
--   options  picks instead of a switch; the first one means off. `picks` names the setting it stands in for.
--   daily_in the only modes in which the daily challenge picks it; it makes no difference in the others
--   not_with a mutator that the daily challenge does not put it with
--
-- and what it does, either or both:
--
--   rules    changes to the numbers the zombies live by: functions by setting that get the value and return the
--            new one. core/rules.luau lists the ones without a setting.
--   load     a file in the mutators folder. It returns { start, tick(step), stop }, all optional. `stop` has to
--            put everything back the way it was.

local Kinds = require("@/core/joined_base")("core/kinds")

local function silent(): string
    return "Off"
end

local function times(by: number): (any) -> any
    return function(value)
        return (value or 1) * by
    end
end

local function off(): any
    return false
end

return {
    { key = "big_heads", name = "Big heads", set = "Goofy", help = "Every zombie's head is twice the size.", load = function() return require("@/core/joined_tricks")("mutators/big_heads") end },
    { key = "moon_gravity", name = "Moon gravity", set = "Goofy", help = "Long, slow jumps for you, and zombies that bounce after you.", load = function() return require("@/core/joined_tricks")("mutators/moon_gravity") end },
    {
        key = "all_one",
        name = "Everyone is",
        set = "Goofy",
        help = "Whoever turns becomes this one within seconds.",
        options = function(): { string }
            local names = Kinds.names()
            names[1] = "Themselves"
            return names
        end,
        rules = {
            evolve_seconds = function(): number
                return 4
            end,
        },
        picks = "next_kind",
    },
    {
        key = "one_hit",
        name = "One-hit kills",
        set = "Goofy",
        help = "Anything you do to a zombie finishes it, bosses aside. Best scores do not count.",
        easy = true,
        rules = { bulletproof = off },
        load = function() return require("@/core/joined_tricks")("mutators/one_hit") end,
    },
    { key = "slapstick", name = "Slapstick", set = "Goofy", help = "Hit a zombie and it goes flying. Best scores do not count.", easy = true, load = function() return require("@/core/joined_tricks")("mutators/slapstick") end },
    { key = "coffee", name = "Too much coffee", set = "Goofy", help = "Zombies are much faster and burn out twice as fast.", rules = { speed_percent = times(1.6), air_seconds = times(0.5), evolve_seconds = times(0.5) } },
    { key = "poppers", name = "Party poppers", set = "Goofy", help = "Zombies go out with a bang and a cloud of color.", load = function() return require("@/core/joined_tricks")("mutators/poppers") end },

    { key = "night_shift", name = "Night shift", set = "Realistic", help = "It stays night until it is over.", load = function() return require("@/core/joined_tricks")("mutators/night_shift") end },
    { key = "storm", name = "Thunderstorm", set = "Realistic", help = "Heavy rain, lightning and poor sight.", load = function() return require("@/core/joined_tricks")("mutators/storm") end },
    { key = "fog", name = "Heavy fog", set = "Realistic", help = "You barely see ahead of you, all the way through. They last longer in it.", load = function() return require("@/core/joined_extras")("addons/fog").twist end },
    { key = "runners", name = "Runners", set = "Realistic", help = "They sprint, and notice you from further off.", rules = { speed_percent = times(1.35), notice_range = times(1.5) } },
    { key = "hardy", name = "Hard to kill", set = "Realistic", help = "Twice the health.", rules = { health_percent = times(2) } },
    {
        key = "head_only",
        not_with = "one_hit",
        name = "Aim for the head",
        set = "Realistic",
        help = "In every mode, a bullet only kills through the head. Hitting them up close still works.",
        rules = {
            head_only = function(): boolean
                return true
            end,
            bulletproof = function(): boolean
                return true
            end,
        },
    },
    { key = "contagious", name = "Highly contagious", set = "Realistic", help = "Three times as many victims turn, and bites hurt you twice as much.", rules = { turn_percent = times(3), bite_damage = times(2) } },
    { key = "no_warning", name = "No warning", set = "Realistic", help = "No marks on the map, no purple breath, no coughs and no voices. Trust nobody.", rules = { show_blips = off, show_area = off, show_ring = off, show_breath = off, breathing = silent, zombie_voices = silent } },
    { key = "scarce", name = "Short supplies", set = "Realistic", daily_in = { "Rounds", "Last Breath" }, help = "Bob charges half as much again. Food, water and air tanks do half as much.", rules = { prices = times(1.5), water_focus = times(0.5), food_health = times(0.5), breath_tank = times(0.5) } },
}

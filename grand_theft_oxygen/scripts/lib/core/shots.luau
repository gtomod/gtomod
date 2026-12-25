-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What bullets do to zombies: yours, and those of the police. A mode or a mutator that has its own idea sets the
-- rule `bulletproof` (nobody's bullets kill, or everybody's do), and `head_only` on top of the first.

local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local HEAD, ALL, NONE = "Headshots kill", "All kill", "Only slow them"

Settings.choice({ tab = "Zombies", key = "bullets", label = "Your bullets", help = "Hits up close, fire and cars always kill. Some modes have their own rule.", default = HEAD, options = { HEAD, ALL, NONE } })
Settings.switch({ tab = "Zombies", key = "cop_bullets", label = "Cops' bullets kill too", help = "Off, the police only slow them down.", default = false })

Settings.number({ tab = "Zombies", key = "head_shots", label = "Headshots to kill", help = "With Headshots kill. One that does not kill knocks them down.", unit = "", default = 1, min = 1, max = 5, step = 1, presets = { 1, 2, 3 } })
Settings.number({ tab = "Zombies", key = "head_shots_evolved", label = "For evolved ones", help = "The same, for runners and characters.", unit = "", default = 2, min = 1, max = 5, step = 1, presets = { 1, 2, 3, 4 } })

local cfg = Rules.values
local Shots = {}

-- Whether the game itself keeps bullets from hurting them, so that what a bullet does is up to us.
function Shots.proof(): boolean
    if cfg.bulletproof ~= nil then
        return cfg.bulletproof
    end
    return not (cfg.bullets == ALL and cfg.cop_bullets)
end

function Shots.head_kills(): boolean
    return cfg.head_only == true or (cfg.bulletproof == nil and cfg.bullets == HEAD)
end

-- How many shots in the head it takes. Where any bullet kills, one is enough.
function Shots.heads_needed(evolved: boolean): number
    if Shots.body_hurts() then
        return 1
    end
    return if evolved then cfg.head_shots_evolved else cfg.head_shots
end

function Shots.body_hurts(): boolean
    return cfg.bulletproof == nil and cfg.bullets == ALL
end

function Shots.cops_hurt(): boolean
    return cfg.bulletproof == nil and cfg.cop_bullets
end

function Shots.on_change(fn: () -> ())
    Settings.on_change("bullets", fn)
    Settings.on_change("cop_bullets", fn)
    Rules.on_change(fn)
end

return Shots

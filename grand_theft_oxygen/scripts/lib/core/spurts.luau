-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The game's own blood particles, played where a hit lands in Realistic and Gory.
--
-- Effects go by the hash of their name, and the names for this game are not known. Never play one that is only a guess:
-- "blood_animal_maul" most likely crashed the game (bug 101). The logs show that the two here ran in the
-- real game: Big for 14 minutes, Small for 44 seconds.

local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local ASSET = "core"
local BIG, SMALL, NONE = "Big", "Small", "None"
local EFFECTS = { [BIG] = "blood_entry_sniper", [SMALL] = "blood_exit" }
local EVERY = 0.12 -- seconds between two
local MOST, WITHIN = 5, 1.0 -- so many in so many seconds, whatever the weapon

local Spurts = { told = false }
local played: { number } = {}

Settings.choice({ tab = "Display", key = "blood_spray", label = "Blood spray", help = "What flies from a hit in Realistic and Gory.", default = BIG, options = { BIG, SMALL, NONE } })

local cfg = Rules.values

-- Turned this way, in radians.
function Spurts.play(x: number, y: number, z: number, heading: number)
    local effect = EFFECTS[cfg.blood_spray]
    while #played > 0 and Game.now - played[1] >= WITHIN do
        table.remove(played, 1)
    end
    if effect == nil or #played >= MOST or (#played > 0 and Game.now - played[#played] < EVERY) then
        return
    end
    table.insert(played, Game.now)
    if not Spurts.told then
        Spurts.told = true
        Host.log("blood spray: " .. effect)
    end
    Game.call("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", Host.hash(ASSET))
    Game.call("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", Host.hash(effect), x, y, z, 0.0, 0.0, heading, 1.0, false, false, false, false, 0)
end

return Spurts

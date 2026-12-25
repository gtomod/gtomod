-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Red: every hit from you makes it faster, up to a point.

local Zombies = require("@/core/zombies")

local FASTER = 1.18 -- a hit
local FASTEST = 2.0

local Trick = {}

function Trick.hit(z: Zombies.Zombie)
    local traits = table.clone(z.traits :: Zombies.Traits)
    traits.speed = math.min(traits.speed * FASTER, FASTEST)
    Zombies.set_traits(z, traits)
end

return Trick

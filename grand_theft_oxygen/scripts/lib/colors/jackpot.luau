-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gold: runs away from you and bites nobody.

local Zombies = require("@/core/zombies")

local Trick = {}

function Trick.start(z: Zombies.Zombie)
    z.flees = true
end

return Trick

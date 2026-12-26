-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Whistle Wendy: blows her whistle, and every zombie that hears it runs at whoever she has her eye on.

local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Puffs = require("@/core/joined_screens")("ui/puffs")
local Zombies = require("@/core/zombies")

local HEARD = 45.0 -- metres
local FOR = 10.0 -- seconds they stay after them
local LOOKS = 20.0 -- metres; when you are her, it is whoever is closest within this
local RINGS = 12

return {
    label = "Everybody In",
    help = "Whistle Wendy. Every zombie nearby runs at the one she is after.",
    sound = "whistle.wav",
    reach = 18.0,
    warn = 1.0,
    lasts = 0.6,
    needs = "zombies",
    start = function(use)
        for i = 1, RINGS do
            local turn = i / RINGS * math.pi * 2
            Puffs.add({ x = use.x, y = use.y, z = use.height + 0.7, vx = math.cos(turn) * 6, vy = math.sin(turn) * 6, vz = 0, life = 0.7, size = 0.5, thick = 0.7, color = Look.YELLOW })
        end
        local target = use.target
        if use.z == Zombies.you then
            local closest = nil
            for _, who in use.near(LOOKS) do
                if closest == nil or who.distance < closest.distance then
                    closest = who
                end
            end
            if closest == nil then
                Notices.say("Nobody close enough to whistle at")
                return
            end
            target = closest.ped
        end
        local heard = Zombies.call(use.z, target, HEARD, FOR)
        if heard > 0 and target == use.player then
            Notices.say(string.format("%d of them heard that. Run", heard))
        end
    end,
}

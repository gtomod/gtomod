-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Zombies with a head too big for them.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Zombies = require("@/core/zombies")

local SIZE = 2.1
local EVERY = 0.4 -- seconds
local LASTS_MS = 1200 -- a little longer, so that it never flickers and is gone soon after
local ENOUGH = 20 -- tries without a single one that works

local on = false
local next_real = 0.0
local next_at = 0.0
local failed = 0

-- Photo mode stops our clock, but not the one that lets a head shrink back.
Events.on("frozen", function(seconds)
    if on and seconds >= next_real then
        next_real = seconds + EVERY
        for _, z in Zombies.everyone() do
            if Game.exists(z.ped) then
                Host.swell_head(z.ped, SIZE, LASTS_MS)
            end
        end
    end
end)

return {
    start = function()
        on, next_at, next_real, failed = true, 0.0, 0.0, 0
    end,
    stop = function()
        on = false
    end,
    tick = function()
        if Game.now < next_at or failed > ENOUGH then
            return
        end
        next_at = Game.now + EVERY
        for _, z in Zombies.everyone() do
            if Game.exists(z.ped) then
                local done, problem = Host.swell_head(z.ped, if Grab.in_your_eyes(z.ped) then 1 else SIZE, LASTS_MS)
                if done then
                    failed = -math.huge
                else
                    failed += 1
                    if failed > ENOUGH then
                        Host.problem("big heads do not work here: " .. tostring(problem))
                        Notices.say("Big heads do not work with this VISE")
                        return
                    end
                end
            end
        end
    end,
}

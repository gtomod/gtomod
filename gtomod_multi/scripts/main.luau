-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Co-op for Grand Theft Oxygen, a mod beside it. Everything that has to do with the internet is in here, and it needs the same
-- version of Grand Theft Oxygen, which shows our pages in its settings and the friends in the world. Without us it is the same
-- mod as ever, and never talks to anybody.
--
-- Up to four people in the city around the host, with the host's zombies, people, cars and modes. There is also a pretend friend, who
-- joins over the network of your own PC as a real one would, walks where you walked a few seconds ago, gets hunted and bitten, and
-- needs your help to get up. No game starts by itself, and it is never saved as on. What asks the internet while you play alone, whether
-- a saved friend hosts and whether there is a newer version, has a switch each.
--
--   lib/link.luau     who is there, and words between the games
--   lib/pages.luau    our settings, and what they do
--   lib/friends.luau  friends you have played with, to join again without a code
--   lib/gto.luau      the line to Grand Theft Oxygen
--   lib/host.luau     what we take from VISE
--   plugins/gto-coop.asi  the network, recordings, and the question for the newest version

local Gto = require("@/gto")
local Host = require("@/host")
local Link = require("@/link")
local Pages = require("@/pages")
local Version = require("@/version")

Host.log(string.format("version %d%s", Version.number, Version.letter))

vise.on_tick(function(dt: number)
    local step = math.clamp(dt, 0.0, 0.25)
    Link.now += step
    Gto.tick(step)
    Link.tick()
    Pages.tick(step)
end)

vise.on_unload(function(reason: string)
    if reason ~= "shutdown" then
        Link.leave()
        Gto.say("bye")
    end
end)

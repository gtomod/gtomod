-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Something that has to keep going at one place while zombies come for it: it only gets further while you and
-- the one you look after are both there.

local Companion = require("@/core/companion")
local Game = require("@/core/game")
local Notices = require("@/ui/notices")

local REMIND_EVERY = 8.0
local HEIGHT = 6.0 -- metres up or down that still count as there

export type Hold = { x: number, y: number, z: number, reach: number, seconds: number, done: number, at: number, remind_at: number }

local Hold = {}

function Hold.new(x: number, y: number, z: number, reach: number, seconds: number): Hold
    return { x = x, y = y, z = z, reach = reach, seconds = seconds, done = 0, at = Game.now, remind_at = Game.now + REMIND_EVERY }
end

-- Call a few times a second. True once it is finished.
function Hold.tick(h: Hold, player: string): boolean
    local step = Game.now - h.at
    h.at = Game.now
    local x, y, z = Game.position(player)
    local here = x ~= nil and Game.distance(x, y, 0, h.x, h.y, 0) <= h.reach and math.abs(z - h.z) <= HEIGHT
    local working = Companion.is_near(h.x, h.y, h.z, h.reach)
    if here and working then
        h.done += step
    elseif Game.now >= h.remind_at then
        h.remind_at = Game.now + REMIND_EVERY
        Notices.say(if here then "It has stopped. Get your scientist back on their feet" else "It has stopped. Go back")
    end
    return h.done >= h.seconds
end

-- From 0 to 1.
function Hold.part(h: Hold): number
    return math.clamp(h.done / h.seconds, 0, 1)
end

function Hold.words(h: Hold): string
    return string.format("%d%%", math.floor(Hold.part(h) * 100))
end

return Hold

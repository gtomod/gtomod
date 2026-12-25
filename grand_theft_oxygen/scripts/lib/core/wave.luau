-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Keeps zombies coming at you until there are so many of them, for the modes where the fight comes to you.

local Game = require("@/core/game")
local Spots = require("@/core/spots")
local Zombies = require("@/core/zombies")

local AWAY = 32.0 -- metres
local LOST = 15.0 -- seconds after which one that never arrived is written off

local Wave = {}

local coming: { number } = {} -- when each one was sent for
local next_at = 0.0
local game = 0

local function write_off()
    for i = #coming, 1, -1 do
        if Game.now - coming[i] > LOST then
            table.remove(coming, i)
        end
    end
end

-- How many were sent for and are not there yet.
function Wave.on_the_way(): number
    write_off()
    return #coming
end

-- Call a few times a second. `most` is how many there should be, `every` the seconds between two.
-- `on_ready` gets each new zombie, and `where` finds a place for one instead of a street around you (both
-- optional).
function Wave.tick(player: string, most: number, every: number, on_ready: ((Zombies.Zombie) -> ())?, where: (() -> (number?, number, number))?)
    write_off()
    if #Zombies.list + #coming >= most or Game.now < next_at then
        return
    end
    next_at = Game.now + every
    local x, y, z = nil, 0.0, 0.0
    if where ~= nil then
        x, y, z = where()
    else
        x, y, z = Spots.near(player, AWAY, true)
    end
    if x == nil then
        if where == nil then
            Zombies.infect_near(player, 1) -- nowhere to put one, so somebody here will have to do
        end
        return
    end
    local sent = Game.now
    local this_game = game
    table.insert(coming, sent)
    Zombies.spawn(x, y, z, function(zombie)
        if this_game ~= game then
            return
        end
        local at = table.find(coming, sent)
        if at ~= nil then
            table.remove(coming, at)
        end
        if zombie ~= nil and on_ready ~= nil then
            on_ready(zombie)
        end
    end)
end

-- When a mode starts and when it is over.
function Wave.reset()
    game += 1
    next_at = 0.0
    table.clear(coming)
end

return Wave

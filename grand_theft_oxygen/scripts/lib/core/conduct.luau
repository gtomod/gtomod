-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What you do to real people during a game. A zombie, dead or alive, is not one of them. The police and the criminal
-- profile ask here before they take something back.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Zombies = require("@/core/zombies")

local A_CRIME = 3 -- one stray bullet is less than this, unless it kills
local STRAY_FOR = 20.0 -- seconds after which a stray one is forgotten
local CRIME_FOR = 60.0 -- and a crime, once the stars are gone too
local AFTER = 60.0 -- seconds after the end; the game can take its time to send a star
local LOOK_EVERY = 0.25
local GATHER_EVERY = 2.0 -- after the end nobody else looks for people any more

local Conduct = {}

local harm = 0 -- 1 for hurting somebody, 3 for a death
local harm_at = -math.huge
local told = false -- the log knows about this crime
local health: { [string]: number } = {}
local running = false
local watch_until = -math.huge
local next_look = 0.0
local near: { string } = {} -- the people near you, after the end
local next_gather = 0.0
local zombies: { [string]: boolean } = {} -- everybody who was one in this game

-- True while a game runs and for a while after it.
function Conduct.watching(): boolean
    return running or Game.now < watch_until
end

-- True once you have gone for real people.
function Conduct.a_crime(): boolean
    return harm >= A_CRIME
end

-- Seconds since you last hurt a real person.
function Conduct.since(): number
    return Game.now - harm_at
end

-- True when the player has hurt this ped since the last look.
local function hurt_by(ped: string, player: string): boolean
    if not Game.exists(ped) then
        return false
    end
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    if type(now) ~= "number" then
        return false
    end
    local before = health[ped]
    health[ped] = now
    if before == nil or now >= before or Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", ped, player, true, true) ~= true then
        return false
    end
    Game.call("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", ped) -- or a bite or bleeding after it would be yours too
    return not Grab.is_held(ped) -- shooting at the zombie that has them
end

local function was_zombie(z)
    zombies[z.ped] = true
    health[z.ped] = nil
end

Events.on("lies", was_zombie) -- a victim that gets up later
Events.on("turned", was_zombie)
Events.on("body_ready", was_zombie)

local function people(player: string): { string }
    if running then
        return Zombies.people()
    end
    if Game.now >= next_gather then
        next_gather = Game.now + GATHER_EVERY
        table.clear(near)
        local found: { [string]: boolean } = {}
        Game.add_people_near(player, found)
        for ped in found do
            if not zombies[ped] and (health[ped] ~= nil or Game.is_bystander(ped, player)) then
                table.insert(near, ped)
            end
        end
    end
    return near
end

Events.on("started", function()
    running = true
    harm, harm_at, told = 0, -math.huge, false
    table.clear(health)
    table.clear(zombies)
end)

Events.on("ended", function()
    running = false
    watch_until = Game.now + AFTER
    next_gather = 0.0
end)

Events.on("tick", function()
    if Game.now < next_look or not Conduct.watching() then
        return
    end
    next_look = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    for _, ped in people(player) do
        if not zombies[ped] and hurt_by(ped, player) then
            harm += if Game.dead(ped) then A_CRIME else 1
            harm_at = Game.now
            if not Conduct.a_crime() then
                Host.log("you hurt a person, which may have been a stray one")
            elseif not told then
                told = true
                Host.log("you hurt a person, which counts as a crime now")
            end
        end
    end
    if harm > 0 and Conduct.since() > (if Conduct.a_crime() then CRIME_FOR else STRAY_FOR) then
        local wanted = if Conduct.a_crime() then Game.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", player) else 0
        if wanted == 0 then
            harm, told = 0, false
        end
    end
end)

return Conduct

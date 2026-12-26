-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Notices when you hurt a zombie, and how you killed one. Fires "hit" with the zombie, the health it lost
-- and the weapon in your hands. Fires "lost_health" with the zombie and how much, whoever or whatever did it.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Shield = require("@/core/joined_2")("core/shield")
local Zombies = require("@/core/zombies")

local UNARMED = 0xA2719263
local JUST_NOW = 4.0 -- seconds: a zombie you hurt this long ago dies of it, unless somebody else did it
local DIES_WITHIN = 0.6 -- seconds after one through the head
local CERTAIN = 10000 -- that much harm is meant to kill
local STILL_UP = 0.15 -- seconds after which one that should be dead is made dead (bug 99)
local ARMS_LENGTH = 3.0 -- metres
local SAME_BLOW = 0.3 -- seconds: it dies of a blow of yours no longer ago than this, whoever else the game names
local SWING = 5.0 -- metres: a blow can knock it back a bit
local KNOCKED_OUT = 10 -- what this game leaves of somebody's health when it knocks them out
local LOGGED = 12 -- kills written to vise.log in each game, to check what the real game answers

export type Kill = { melee: boolean, headshot: boolean, splash: boolean }

local Hits = {}

local health: { [string]: number } = {}
local splashed: { [string]: boolean } = {} -- hurt last by a blast of ours, not by the weapon itself
local finished_by: { [string]: number } = {} -- the weapon whose extra damage came last
local through_head: { [string]: number } = {} -- when; the game can take a moment to notice that it is dead
local hurt: { [string]: { at: number, weapon: number } } = {} -- when you last hurt it, and with what
local thrown: { weapon: number, at: number }? = nil -- a bat or the like that has just left your hands
local doomed: { [string]: number } = {} -- shot in the head for good, whatever else happens to its health
local held = 0
local carried: { [number]: boolean } = {} -- everything you had in your hands in this game that is not for swinging
local logged, unsure = 0, 0
local out_cold, refilled = 0, 0

function Hits.weapon(player: string): number
    local weapon = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player)
    return if type(weapon) == "number" then weapon else 0
end

-- The guns you have had in your hands in this game.
function Hits.guns(): { number }
    local list = {}
    for weapon in carried do
        table.insert(list, weapon)
    end
    return list
end

local function is_melee(weapon: any): boolean
    return weapon == UNARMED or (type(weapon) == "number" and Game.call("WEAPON::IS_WEAPON_MELEE_WEAPON", "u32->b", weapon) == true)
end

-- Whether you fight with your fists or something to swing. With empty hands the game sometimes answers 0.
local function swings(player: string): boolean
    local weapon = Hits.weapon(player)
    return weapon == 0 or is_melee(weapon)
end

local function metres_between(ped: string, player: string): number?
    local x, y, z = Game.position(ped)
    local px, py, pz = Game.position(player)
    return if x ~= nil and px ~= nil then Game.distance(x, y, z, px, py, pz) else nil
end

-- What you hurt somebody with just now: a bat you have thrown is no longer in your hands.
local function used(player: string): number
    return if thrown ~= nil and Game.now - thrown.at < JUST_NOW then thrown.weapon else Hits.weapon(player)
end

local function watch_hands(player: string)
    local now = Hits.weapon(player)
    if now ~= held then
        if held ~= UNARMED and held ~= 0 and is_melee(held) then
            thrown = { weapon = held, at = Game.now }
        end
        held = now
        if now ~= 0 and not is_melee(now) then
            carried[now] = true
        end
    end
    if thrown ~= nil and (now == thrown.weapon or Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true) then
        thrown = nil -- it was not thrown, or something else is in use since
    end
end

-- Whether the health it has just lost is your doing. The game does not always say so for a bat or a fist.
local function by_you(ped: string, player: string): boolean
    if Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", ped, player, true, true) == true then
        return true
    end
    if thrown ~= nil and Game.now - thrown.at < JUST_NOW then
        return Game.call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", ped) ~= true
    end
    if Game.call("PED::IS_PED_IN_MELEE_COMBAT", "h->b", player) ~= true or not swings(player) then
        return false
    end
    local away = metres_between(ped, player)
    return away ~= nil and away < ARMS_LENGTH
end

-- Damage from you that does not set off another "hit".
local function harm(z: Zombies.Zombie, amount: number, player: string)
    Game.damage(z.ped, amount, player)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    if type(now) == "number" then
        health[z.ped] = now
    end
    hurt[z.ped] = { at = Game.now, weapon = used(player) }
end

-- Your bullet hit it, whether or not it lost health. Some bleed out a moment later, and then the game names nobody.
function Hits.touched(z: Zombies.Zombie, player: string)
    hurt[z.ped] = { at = Game.now, weapon = Hits.weapon(player) }
end

-- More damage on top of a hit. If it kills, it counts as that weapon's kill.
function Hits.bonus(z: Zombies.Zombie, amount: number, player: string)
    finished_by[z.ped] = Hits.weapon(player)
    harm(z, amount, player)
end

-- The same for a bullet through the head, in the game's own words a headshot.
function Hits.through_head(z: Zombies.Zombie, amount: number, player: string)
    through_head[z.ped] = Game.now
    if amount >= CERTAIN then
        doomed[z.ped] = Game.now
    end
    Hits.bonus(z, amount, player)
end

-- Damage to a zombie standing near the one you hit.
function Hits.splash(z: Zombies.Zombie, amount: number, player: string)
    if not Game.dead(z.ped) then
        splashed[z.ped] = true
        harm(z, amount, player)
    end
end

-- Takes health from a zombie without it being anyone's doing.
function Hits.wither(z: Zombies.Zombie, amount: number)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    if type(now) == "number" and now > amount then
        health[z.ped] = now - math.floor(amount)
        Grab.withered(z.ped, health[z.ped])
        Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, health[z.ped], Game.NOBODY, false, false)
    end
end

local function last_hurt(ped: string): string
    return if hurt[ped] ~= nil then string.format("you hurt it %.1f s before", Game.now - hurt[ped].at) else "you never hurt it"
end

-- Whether you hurt it no longer ago than so many seconds.
function Hits.lately(z: Zombies.Zombie, seconds: number): boolean
    local last = hurt[z.ped]
    return last ~= nil and Game.now - last.at <= seconds
end

local function how_far(ped: string, player: string): string
    local away = metres_between(ped, player)
    return if away ~= nil then string.format("%.0f m", away) else "unknown"
end

-- How you killed a zombie that has just died, or nil when it was not you.
function Hits.kill(z: Zombies.Zombie, player: string): Kill?
    if not Game.exists(z.ped) then
        return nil
    end
    local killer = Game.call("PED::GET_PED_SOURCE_OF_DEATH", "h->h", z.ped)
    local driving = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    local by_car = driving ~= nil and killer == driving
    local named = killer == player or by_car
    -- For a bat the game may name the bat, or nobody. Then it is yours if you were the last to hurt it.
    if not named then
        local last = hurt[z.ped]
        local blow = last ~= nil and Game.now - last.at < SAME_BLOW -- the butt of a gun too
        local before = health[z.ped]
        if before ~= nil and before > 0 and by_you(z.ped, player) then -- the blow that killed it, not seen yet
            hurt[z.ped] = { at = Game.now, weapon = used(player) }
        end
        local mine = hurt[z.ped] ~= nil and Game.now - hurt[z.ped].at < JUST_NOW
        local someone = Game.valid(killer) and killer ~= z.ped and Game.exists(killer) and Game.call("ENTITY::IS_ENTITY_A_PED", "h->b", killer) == true
        if someone and not blow and swings(player) then -- in a crowd it can name the one beside it
            local away = metres_between(z.ped, player)
            blow = away ~= nil and away < ARMS_LENGTH and Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", player, 0, 0) == true
        end
        if someone and blow then
            local away = metres_between(z.ped, player)
            blow = away ~= nil and away < SWING
        end
        local counts = mine and (blow or not someone)
        if unsure < LOGGED then
            unsure += 1
            Host.log(string.format("the game does not name you for this kill: it names %s, cause %s, %s, %s away, so it %s", if someone then "someone else" elseif Game.valid(killer) then "a thing" else "nobody", tostring(Game.call("PED::GET_PED_CAUSE_OF_DEATH", "h->u32", z.ped)), last_hurt(z.ped), how_far(z.ped, player), if counts then "counts" else "does not count"))
        end
        if not counts then
            return nil
        end
    end
    local splash = splashed[z.ped] == true
    local weapon = Game.call("PED::GET_PED_CAUSE_OF_DEATH", "h->u32", z.ped)
    if not splash and finished_by[z.ped] ~= nil and weapon == UNARMED then
        weapon = finished_by[z.ped]
    end
    if not is_melee(weapon) and (not named or weapon == 0) and hurt[z.ped] ~= nil then
        weapon = hurt[z.ped].weapon
    end
    local melee = is_melee(weapon)
    if not melee and named and not carried[weapon] and swings(player) then
        -- The game can name a cause for a bat or a fist that is no weapon it knows (bug 34). Up close and with nothing
        -- else in your hands since the start, it was a blow.
        local away = metres_between(z.ped, player)
        melee = away ~= nil and away < SWING
    end
    local shot_there = through_head[z.ped] ~= nil and Game.now - through_head[z.ped] < DIES_WITHIN
    local headshot = shot_there or Game.call("PED::_PED_WAS_KILLED_BY_HEADSHOT", "h->b", z.ped) == true
    if logged < LOGGED then
        logged += 1
        Host.log(string.format("kill: weapon %s, in hand 0x%08X, %s away, melee %s, headshot %s, splash %s", if type(weapon) == "number" then string.format("0x%08X", weapon) else "unknown", Hits.weapon(player), how_far(z.ped, player), tostring(melee), tostring(headshot), tostring(splash)))
    end
    return {
        melee = melee and not splash and not by_car,
        headshot = headshot and not melee and not splash,
        splash = splash,
    }
end

-- One with a reserve of health is dead once only that is left; see core/zombies.luau.
local function finish_off(z: Zombies.Zombie, player: string)
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped)
    if type(now) ~= "number" or now <= 0 or now > Zombies.reserve(z) then
        return
    end
    local last = hurt[z.ped]
    if last ~= nil and Game.now - last.at < JUST_NOW then
        Hits.bonus(z, now, player)
    end
    if not Game.dead(z.ped) then
        Game.kill(z.ped, if last ~= nil and Game.now - last.at < JUST_NOW then player else Game.NOBODY)
    end
end

-- A bad fall knocks a zombie out, and the game then takes nearly all of its health and gives some back when it wakes up
-- (bug 115). It keeps what it had, unless it was your blow that did it. A special one always does: it would be dead.
local function knocked_out(z: Zombies.Zombie, before: number, now: number, player: string): boolean
    if now ~= KNOCKED_OUT or before <= KNOCKED_OUT or doomed[z.ped] ~= nil or Game.dead(z.ped) then
        return false
    end
    local yours = by_you(z.ped, player)
    if out_cold < LOGGED then
        out_cold += 1
        Host.log(string.format("knocked out: health %d to %d, evolved %s, by you %s", before, now, tostring(z.evolved), tostring(yours)))
    end
    if yours and not z.boss then
        return false
    end
    Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, before, Game.NOBODY, false, false)
    return true
end

Events.on("tick", function()
    if Outbreak.phase == "off" or #Zombies.list == 0 then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    watch_hands(player)
    for _, z in table.clone(Zombies.list) do
        local now = if Game.exists(z.ped) then Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", z.ped) else nil
        if type(now) ~= "number" then
            continue
        end
        local before = health[z.ped]
        if before ~= nil and now < before and knocked_out(z, before, now, player) then
            now = before
        elseif before == KNOCKED_OUT and now > before and refilled < LOGGED then
            refilled += 1
            Host.log(string.format("knocked out: the game gave it %d health back", now - before))
        end
        if before ~= nil and now < before and doomed[z.ped] == nil and not is_melee(Hits.weapon(player)) and Shield.absorbs(z.ped, before - now) and now > 0 then
            now = before
            Game.call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", z.ped, now, Game.NOBODY, false, false)
        end
        health[z.ped] = now
        if before ~= nil and now < before then
            Events.fire("lost_health", z, before - now) -- to whatever it was
        end
        if before ~= nil and now < before and by_you(z.ped, player) then
            hurt[z.ped] = { at = Game.now, weapon = used(player) }
            splashed[z.ped] = nil
            Events.fire("hit", z, before - now, Hits.weapon(player))
        end
        if doomed[z.ped] ~= nil and Game.now - doomed[z.ped] > STILL_UP then
            doomed[z.ped] = math.huge -- once; and it stays marked, for its health can go later than its life
            if now > 0 and not Game.dead(z.ped) then
                Host.log(string.format("a headshot left it %d health, so it is finished off", now))
                through_head[z.ped] = Game.now
                Game.kill(z.ped, player)
            end
        end
        if z.boss and Game.exists(z.ped) then
            finish_off(z, player)
        end
    end
end)
-- One that you were fighting, but that something else finished off.
Events.on("died", function(z, cause)
    if cause ~= "shot" and hurt[z.ped] ~= nil and unsure < LOGGED then
        unsure += 1
        Host.log(string.format("not your kill: it died of %s, %s", cause, last_hurt(z.ped)))
    end
end)
Events.on("body_gone", function(z)
    doomed[z.ped] = nil
end)
Events.on("started", function()
    thrown, held = nil, 0
    table.clear(carried)
    logged, unsure = 0, 0
    out_cold, refilled = 0, 0
end)
Events.on("ended", function()
    table.clear(health)
    table.clear(splashed)
    table.clear(finished_by)
    table.clear(through_head)
    table.clear(doomed)
    table.clear(hurt)
end)

return Hits

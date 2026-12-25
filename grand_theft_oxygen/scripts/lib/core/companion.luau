-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Someone who comes with you: walks behind you, rides in your vehicle, sprays zombies that get too close, and
-- goes down when bitten too often. Get them back up in time or they are gone.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Puffs = require("@/ui/puffs")
local Rules = require("@/core/rules")
local Spots = require("@/core/spots")
local Zombies = require("@/core/zombies")

local APPEARS_AT = 90.0 -- metres
local TRY_EVERY = 5.0
local THINK_EVERY = 0.5
local TASK_EVERY = 2.0
local KEEPS_BEHIND = 3.5
local RUNS_FROM = 7.0 -- metres behind at which walking is not enough
local LOST_AT = 45.0 -- so far behind that they catch up out of your sight
local LOST_FOR = 6.0
local CATCHES_UP_AT = 14.0
local GETS_IN_FROM = 12.0
local GETS_IN_WITHIN = 7.0 -- seconds to walk to the door, then they are simply in
local SEATS = 6
local SPRAY_EVERY = 7.0
local SPRAY_REACH = 4.0
local HEALS_EVERY = 25.0 -- seconds without a bite to get over one
local REVIVE_AT = 2.5
local REVIVE_FOR = 3.0
local DOWN_EVERY = 1.5
local DOWN_MS = 2500
local QUIET_FOR = 40.0 -- seconds between things said for no reason

export type Person = {
    name: string,
    stand_ins: { string },
    says: { [string]: { string } },
    bites: number, -- how many they survive
    down_for: number, -- seconds you have to help them up
    talks: boolean,
}

local Companion = {}

-- "off", "waiting" (to be found), "following", "staying", "down" or "gone"
Companion.state = "off"

local who: Person? = nil
local spot = { x = 0.0, y = 0.0, z = 0.0 } -- where to wait or stay
local safe = false -- zombies leave them alone
local ped: string? = nil
local mark: number? = nil
local coming = false
local bites = 0 -- had so far
local before_down = "following"
local down_until = 0.0
local helped_since: number? = nil
local bitten_at = 0.0
local behind_since: number? = nil
local wants_in_since: number? = nil
local next_try, next_think, next_task, next_spray, next_fall, next_words = 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
local game = 0

local spawner = Host.new_spawner()
local marks = Host.new_map_marks()

-- One of the lines for this moment, if they are the talking kind.
function Companion.say(moment: string)
    if who == nil or not who.talks or who.says[moment] == nil then
        return
    end
    local lines = who.says[moment]
    next_words = Game.now + QUIET_FOR
    Notices.say(string.format("%s: %s", who.name, lines[math.random(#lines)]))
end

function Companion.distance(x: number, y: number, z: number): number
    if ped == nil or not Game.exists(ped) then
        return math.huge
    end
    local px, py, pz = Game.position(ped)
    return if px == nil then math.huge else Game.distance(px, py, pz, x, y, z)
end

-- In the world, and not only on their way.
function Companion.is_here(): boolean
    return ped ~= nil and Game.exists(ped)
end

-- On their feet and this close to a place.
function Companion.is_near(x: number, y: number, z: number, within: number): boolean
    return (Companion.state == "following" or Companion.state == "staying") and Companion.distance(x, y, z) <= within
end

-- A few words for the scorecard.
function Companion.health(): string
    if Companion.state == "down" then
        return string.format("down, %d s", math.max(0, math.ceil(down_until - Game.now)))
    elseif Companion.state == "gone" then
        return "gone"
    elseif Companion.state == "waiting" or who == nil then
        return "missing"
    end
    return string.format("%d%%", math.ceil(100 * (1 - bites / who.bites)))
end

local on_bite: (Zombies.Zombie) -> ()

local function set_target()
    if ped == nil then
        return
    end
    if (Companion.state == "following" or Companion.state == "staying") and not safe and not Game.in_vehicle(ped) then
        Zombies.add_target(ped, on_bite)
    else
        Zombies.remove_target(ped)
    end
end

local function go_down()
    before_down = Companion.state
    Companion.state = "down"
    down_until = Game.now + (who :: Person).down_for
    helped_since = nil
    next_fall = Game.now
    set_target()
    Companion.say("down")
    Events.fire("companion_down")
end

on_bite = function(z)
    if Companion.state ~= "following" and Companion.state ~= "staying" then
        return
    end
    if Rules.values.harmless then
        z.target = nil
        return
    end
    bites += 1
    bitten_at = Game.now
    z.target = nil
    next_task = Game.now
    if bites >= (who :: Person).bites then
        go_down()
    else
        Companion.say("bitten")
    end
end

local function get_up()
    Companion.state = before_down
    bites = math.floor((who :: Person).bites / 2)
    bitten_at = Game.now
    next_task = Game.now
    if ped ~= nil and Game.exists(ped) then
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
    end
    set_target()
    Companion.say("up")
    Events.fire("companion_up")
end

local function arrived(new: string)
    ped = new
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", new, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", new, true) -- only our own bites count
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", new, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", new, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", new, 634, true) -- no chatting
    mark = marks:add_entity_blip(new, { color = Host.MARK_GOAL, scale = 1.1 })
    next_task = Game.now
    set_target()
end

local function forget()
    if mark ~= nil then
        marks:remove_blip(mark)
        mark = nil
    end
    if ped ~= nil then
        Zombies.remove_target(ped)
        ped = nil
    end
end

local function bring(player: string)
    local person = who :: Person
    local x, y, z: number? = spot.x, spot.y, spot.z
    if Companion.state == "following" or Companion.state == "down" then
        x, y, z = Spots.near(player, CATCHES_UP_AT, true)
    end
    local model = Kinds.character(person.name, person.stand_ins)
    if x == nil or model == nil then
        return
    end
    coming = true
    local this_game = game
    spawner:spawn_async({ model = model, x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(new: string?, problem: string?)
        if this_game ~= game then
            if new ~= nil then
                spawner:untrack(new)
                Game.delete_ped(new)
            end
            return
        end
        coming = false
        if new == nil then
            Host.problem(person.name .. " could not appear: " .. tostring(problem))
            return
        end
        spawner:untrack(new)
        arrived(new)
    end)
end

-- Puts someone at a place, for you to find.
function Companion.open(person: Person, x: number, y: number, z: number)
    game += 1
    who = person
    spot = { x = x, y = y, z = z }
    safe, coming, bites = false, false, 0
    behind_since, wants_in_since, helped_since = nil, nil, nil
    next_try = Game.now
    next_words = Game.now + QUIET_FOR
    Companion.state = "waiting"
end

-- Comes with you from now on.
function Companion.follow()
    if Companion.state == "down" then
        before_down = "following"
        return
    elseif Companion.state == "off" or Companion.state == "gone" then
        return
    end
    Companion.state = "following"
    safe = false
    next_task = Game.now
    set_target()
end

-- Goes to a place and stays there. `out_of_reach` keeps zombies off them.
function Companion.stay(x: number, y: number, z: number, out_of_reach: boolean?)
    spot = { x = x, y = y, z = z }
    safe = out_of_reach == true
    if Companion.state == "down" then
        before_down = "staying"
    elseif Companion.state == "following" or Companion.state == "waiting" then
        Companion.state = "staying"
        next_task = Game.now
        set_target()
    end
end

-- Puts them down somewhere at once.
function Companion.place(x: number, y: number, z: number)
    if ped ~= nil and Game.exists(ped) then
        if Game.in_vehicle(ped) then
            Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
        end
        Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
        next_task = Game.now
    end
end

function Companion.close()
    game += 1
    if ped ~= nil and Game.exists(ped) then
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, false)
        Game.release(ped)
    end
    forget()
    spawner:cleanup("delete")
    Companion.state = "off"
    who = nil
end

local function walk_to(target: string, speed: number)
    Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, target, -1, KEEPS_BEHIND - 1, speed)
    Game.call("PED::SET_PED_KEEP_TASK", "h,b->", ped, true)
end

local function stand()
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", ped, -1)
end

local function free_seat(vehicle: string): number?
    for seat = 0, SEATS - 1 do
        if Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, seat) == true then
            return seat
        end
    end
    return nil
end

-- Into the vehicle you are in. True while there is nothing else to do.
local function ride(vehicle: string, away: number): boolean
    if Game.in_vehicle(ped :: string) then
        wants_in_since = nil
        return Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) == vehicle
    end
    local seat = free_seat(vehicle)
    if seat == nil then
        return false -- a bike with no room; they catch up on foot
    end
    if wants_in_since == nil then
        wants_in_since = Game.now
        if away <= GETS_IN_FROM then
            Game.call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, vehicle, 5000, seat, 2.0, 0)
        end
    elseif away > GETS_IN_FROM * 2 or Game.now - wants_in_since > GETS_IN_WITHIN then
        wants_in_since = nil
        Game.call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, vehicle, seat)
        Companion.say("ride")
        set_target()
    end
    return true
end

local function follow(player: string, away: number)
    local vehicle = if Game.in_vehicle(player) then Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
    if Game.valid(vehicle) then
        if ride(vehicle, away) then
            return
        end
    else
        wants_in_since = nil
    end
    if Game.in_vehicle(ped :: string) then
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false) -- out they get
        next_task = Game.now
    end
    if away > LOST_AT then
        behind_since = behind_since or Game.now
        if Game.now - (behind_since :: number) > LOST_FOR then
            behind_since = nil
            local x, y, z = Spots.near(player, CATCHES_UP_AT, true)
            if x ~= nil then
                Companion.place(x, y, z + 1)
            end
        end
    else
        behind_since = nil
    end
    if Game.now >= next_task then
        next_task = Game.now + TASK_EVERY
        if away > KEEPS_BEHIND then
            walk_to(player, if away > RUNS_FROM then 2.0 else 1.0)
        else
            stand()
        end
    end
end

local function stay()
    if Game.now < next_task then
        return
    end
    next_task = Game.now + TASK_EVERY * 2
    if Companion.distance(spot.x, spot.y, spot.z) > 4 then
        Companion.place(spot.x, spot.y, spot.z + 1)
    end
    stand()
end

-- A puff of oxygen at whatever is too close. It also makes a zombie let go of you.
local function spray(player: string)
    if Game.now < next_spray or Grab.is_held(ped :: string) or Game.in_vehicle(ped :: string) then
        return
    end
    local x, y, z = Game.position(ped :: string)
    if x == nil then
        return
    end
    local hit = false
    for _, zombie in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if Game.exists(zombie.ped) and not Game.dead(zombie.ped) then
            zx, zy, zz = Game.position(zombie.ped)
        end
        if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) <= SPRAY_REACH then
            hit = true
            Zombies.stagger(zombie, Grab.is_held(player) and Grab.is_holding(zombie.ped))
            local dx, dy = (zx - x) * 1.5, (zy - y) * 1.5
            Puffs.add({ x = x, y = y, z = z + 0.4, vx = dx, vy = dy, vz = 0.1, life = 0.8, size = 0.8, thick = 0.8, color = Look.FRESH })
        end
    end
    if hit then
        next_spray = Game.now + SPRAY_EVERY
    end
end

local function lie_there(player: string)
    if Game.now >= down_until then
        Companion.state = "gone"
        Events.fire("companion_gone")
        return
    end
    if Game.now >= next_fall then
        next_fall = Game.now + DOWN_EVERY
        Game.knock_over(ped :: string, DOWN_MS)
    end
    local x, y, z = Game.position(player)
    if x == nil or Game.dead(player) or Game.in_vehicle(player) or Companion.distance(x, y, z) > REVIVE_AT then
        helped_since = nil
        return
    end
    if helped_since == nil then
        helped_since = Game.now
        Notices.say("Stay close. You are helping " .. (who :: Person).name .. " up")
    elseif Game.now - helped_since >= REVIVE_FOR then
        get_up()
    end
end

local function think(player: string)
    if ped ~= nil and (not Game.exists(ped) or Game.dead(ped)) then
        forget() -- the game took them away; they come back, no harm done
    end
    if ped == nil then
        if Companion.state == "down" and Game.now >= down_until then
            down_until = Game.now + 5 -- nobody could have reached them
        end
        local x, y = Game.position(player)
        local close = x ~= nil and (Companion.state == "following" or Companion.state == "down" or Game.distance(x, y, 0, spot.x, spot.y, 0) < APPEARS_AT)
        if close and not coming and Game.now >= next_try then
            next_try = Game.now + TRY_EVERY
            bring(player)
        end
        return
    end
    if Companion.state == "down" then
        lie_there(player)
        return
    end
    if bites > 0 and Game.now - bitten_at > HEALS_EVERY then
        bites -= 1
        bitten_at = Game.now
    end
    if Grab.is_held(ped) then
        return
    end
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true) -- a grab switches it off
    set_target()
    spray(player)
    if Companion.state == "following" then
        local x, y, z = Game.position(player)
        if x ~= nil then
            follow(player, Companion.distance(x, y, z))
        end
        if Game.now >= next_words then
            Companion.say("idle")
        end
    else
        stay()
    end
end

Events.on("tick", function(step)
    spawner:tick(step)
    marks:tick()
    if Companion.state == "off" or Companion.state == "gone" or Game.now < next_think then
        return
    end
    next_think = Game.now + THINK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        think(player)
    end
end)
Events.on("ended", Companion.close)
Events.on("unload", function()
    Companion.close()
    marks:cleanup()
end)

return Companion

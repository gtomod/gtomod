-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: Krabby Karen. Now and then she turns up near the zombies, walks right up to them and tells them that they are too
-- close. Then every zombie around drops what it is doing and goes for her. She never turns and never gets away, and she
-- does not count as somebody you lost.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Karen = require("@/karen")
local Kinds = require("@/core/kinds")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/ui/stage")
local Zombies = require("@/core/zombies")

local TAB = "Karen"
local THINK_EVERY = 0.25
local SOONEST = 0.5 -- of the time between two visits, and as much more at most
local AGAIN = 10.0 -- seconds until the next try when there is no crowd or no room for her
local AWAY = 16.0 -- metres from the zombie she picks
local NEAR_YOU = 45.0 -- metres; it has to be a zombie you can see something of
local STOPS_AT = 5.0 -- metres from a zombie
local WALKS_FOR = 15.0 -- seconds at most, and then she says it where she stands
local WALK_EVERY = 2.0
local RUSH = 45.0 -- seconds; whoever is still busy with her then ends it at once
local LONGEST = 90.0 -- seconds; over even if none of them can get to her, or they would leave you alone for good
local CALL_EVERY = 1.0
local REACH = 4.0 -- metres
local NAMED_FROM = 35.0 -- metres
local OVER_HEAD = 1.15 -- metres above the middle of her
local SIZE = 22

Settings.switch({ tab = TAB, key = "karen", label = "Krabby Karen", help = "Now and then she tells the zombies that they are too close. They disagree.", default = true })
Settings.number({ tab = TAB, key = "karen_every", label = "She turns up every", help = "About that often, while there are enough zombies around you.", unit = " s", default = 150, min = 30, max = 900, step = 30, presets = { 60, 120, 150, 300, 600 } })
Settings.number({ tab = TAB, key = "karen_crowd", label = "Zombies it takes", help = "So many have to be about before she comes.", default = 3, min = 1, max = 15, step = 1, presets = { 1, 3, 5, 8 } })
Settings.number({ tab = TAB, key = "karen_draws", label = "Heard from", help = "Zombies this close to her all go for her.", unit = " m", default = 60, min = 10, max = 200, step = 10, presets = { 20, 40, 60, 100, 200 } })
Settings.number({ tab = TAB, key = "karen_bites", label = "Bites she takes", help = "Until she is dead. More of them keep the zombies busy for longer.", default = 3, min = 1, max = 15, step = 1, presets = { 1, 3, 5, 10 } })

local cfg = Settings.values
local spawner = Host.new_spawner()

type Visit = {
    ped: string,
    stage: string, -- "walking", "talking" or "rushed"
    since: number, -- when that began
    next_task: number,
    bites: number,
    lasts: number, -- seconds the line takes
}
local visit: Visit? = nil
local coming = false
local game = 0
local comes_at = math.huge
local asked = false -- from the button
local next_think = 0.0

local function later()
    comes_at = Game.now + cfg.karen_every * (SOONEST + math.random())
end

local function gone()
    if visit ~= nil then
        Zombies.remove_target(visit.ped)
        visit = nil
    end
    later()
end

local function usable(z: Zombies.Zombie): boolean
    return Game.exists(z.ped) and not Game.dead(z.ped) and not z.hidden and z.lies_until == nil
end

-- The zombie closest to a point and how far it is.
local function closest(x: number, y: number, height: number): (Zombies.Zombie?, number)
    local best, away = nil, math.huge
    for _, z in Zombies.list do
        if usable(z) then
            local zx, zy, zz = Game.position(z.ped)
            local d = if zx ~= nil then Game.distance(x, y, height, zx, zy, zz) else math.huge
            if d < away then
                best, away = z, d
            end
        end
    end
    return best, away
end

local function arrived(ped: string)
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true) -- she is theirs
    Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
    Game.call("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
    Game.call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, 634, true) -- no chatting
    visit = { ped = ped, stage = "walking", since = Game.now, next_task = Game.now, bites = 0, lasts = 0 }
    Host.log("karen: here she comes")
end

-- False when there is nobody to complain to, or nowhere to come from.
local function bring(player: string): boolean
    local px, py, pz = Game.position(player)
    if px == nil then
        return false
    end
    local near = {}
    for _, z in Zombies.list do
        local x, y, height = nil, 0.0, 0.0
        if usable(z) then
            x, y, height = Game.position(z.ped)
        end
        if x ~= nil and Game.distance(px, py, pz, x, y, height) < NEAR_YOU then
            table.insert(near, z)
        end
    end
    if #near < (if asked then 1 else cfg.karen_crowd) then
        return false
    end
    local x, y, z = Spots.near(near[math.random(#near)].ped, AWAY, true)
    local model = Kinds.character(Karen.name, Karen.stand_ins)
    if x == nil or model == nil then
        Host.log("karen: not now, " .. (if model == nil then "neither she nor a stand-in is in this game" else "no room for her"))
        return false
    end
    coming = true
    local this_game = game
    spawner:spawn_async({ model = model, x = x, y = y, z = z, behavior = "none", timeout_ms = 8000 }, function(ped: string?, problem: string?)
        if ped ~= nil then
            spawner:untrack(ped)
        end
        if this_game ~= game then
            if ped ~= nil then
                Game.delete_ped(ped)
            end
            return
        end
        coming = false
        if ped == nil then
            Host.log("karen: she could not appear: " .. tostring(problem))
            later()
        else
            arrived(ped)
        end
    end)
    return true
end

local function die(v: Visit)
    local ped = v.ped
    Host.log(string.format("karen: gone after %.0f s and %d bites", Game.now - v.since, v.bites))
    gone()
    for _, z in Zombies.list do
        if z.target == ped then
            z.target = nil -- or she would count as a victim
        end
        if z.called_to == ped then
            z.called_until = 0.0
        end
    end
    Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    Game.kill(ped, Game.NOBODY)
    if Zombies.keep_body ~= nil then
        Zombies.keep_body(ped)
    end
    Game.release(ped)
    Notices.say(Karen.name .. " would like to speak to the manager. Too late")
end

local function bitten(z: Zombies.Zombie)
    local v = visit
    if v == nil or v.stage ~= "rushed" then
        z.target = nil
        return
    end
    v.bites += 1
    if v.bites >= cfg.karen_bites then
        die(v)
    end
end

-- Everybody within earshot, also those who are eating, or have hold of somebody.
local function call_all(v: Visit, first: boolean): number
    local x, y, height = Game.position(v.ped)
    local heard = 0
    for _, z in Zombies.list do
        local zx, zy, zz = nil, 0.0, 0.0
        if usable(z) and not z.boss and not z.flees then
            zx, zy, zz = Game.position(z.ped)
        end
        if x ~= nil and zx ~= nil and Game.distance(x, y, height, zx, zy, zz) <= cfg.karen_draws then
            heard += 1
            z.called_to, z.called_until, z.called_only = v.ped, Game.now + CALL_EVERY * 2, true
            if first then
                z.busy_until, z.still_until = 0.0, math.min(z.still_until, Game.now)
                z.tasked_at = -100.0
                Grab.break_hold(z.ped) -- not your doing, so nobody you saved
            end
        end
    end
    return heard
end

local function speak(v: Visit)
    local take = Karen.takes[math.random(#Karen.takes)]
    v.stage, v.since, v.lasts = "talking", Game.now, take[2]
    Game.call("TASK::TASK_STAND_STILL", "h,i32->", v.ped, -1)
    Sounds.at(take[1], v.ped, 1)
    Notices.say(Karen.name .. ": " .. Karen.line)
end

local function go_on(v: Visit)
    if not Game.exists(v.ped) or Game.dead(v.ped) then
        gone()
        return
    end
    local x, y, height = Game.position(v.ped)
    if x == nil then
        return
    end
    local z, away = closest(x, y, height)
    if v.stage == "walking" then
        if away <= STOPS_AT or (z ~= nil and Game.now - v.since > WALKS_FOR) then
            speak(v)
        elseif z ~= nil and Game.now >= v.next_task then
            v.next_task = Game.now + WALK_EVERY
            Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", v.ped, z.ped, -1, STOPS_AT - 1, 1.0)
            Game.call("PED::SET_PED_KEEP_TASK", "h,b->", v.ped, true)
        end
    elseif v.stage == "talking" then
        if Game.now - v.since >= v.lasts then
            v.stage, v.since, v.next_task = "rushed", Game.now, Game.now + CALL_EVERY
            Zombies.add_target(v.ped, bitten)
            local people = Zombies.people()
            if table.find(people, v.ped) == nil then
                table.insert(people, v.ped) -- the next look around would only be in a second
            end
            Host.log(string.format("karen: %d zombies go for her", call_all(v, true)))
        end
    elseif Game.now - v.since > (if away < REACH then RUSH else LONGEST) then
        die(v) -- they cannot get hold of her
    elseif Game.now >= v.next_task then
        v.next_task = Game.now + CALL_EVERY
        call_all(v, false)
    end
end

Events.on("started", function()
    game += 1
    coming, asked = false, false
    later()
end)

Events.on("tick", function(dt)
    spawner:tick(dt)
    if Outbreak.phase == "off" or Game.now < next_think then
        return
    end
    next_think = Game.now + THINK_EVERY
    if visit ~= nil then
        go_on(visit)
        return
    elseif coming or not (asked or (cfg.karen and Outbreak.mode.name ~= "Testing" and Game.now >= comes_at)) then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) and not Game.dead(player) then
        if not bring(player) then
            comes_at = Game.now + AGAIN
            if asked then
                Notices.say("She needs a zombie near you to complain about")
            end
        end
        asked = false
    end
end)

-- Hers is not a body of ours any more: the game over, she walks off like anybody else.
local function leave()
    game += 1
    coming, asked = false, false
    local v = visit
    if v ~= nil then
        gone()
        if Game.exists(v.ped) and not Game.dead(v.ped) then
            Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v.ped, false)
            Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", v.ped, false)
            Game.call("TASK::CLEAR_PED_TASKS", "h,b->", v.ped, false)
            Game.release(v.ped)
        end
    end
    spawner:cleanup("delete")
end
Events.on("ended", leave)
Events.on("unload", leave)

-- Her name over her head, and the words while she says them.
local kit = Host.screens
local tag: { x: number, y: number, words: string, loud: boolean }? = nil
Events.on("tick", function()
    tag = nil
    local v = visit
    if v == nil or kit == nil or not Game.exists(v.ped) then
        return
    end
    local x, y, z = Game.position(v.ped)
    local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if x == nil or px == nil or Game.distance(x, y, z, px, py, pz) > NAMED_FROM then
        return
    end
    local sx, sy = Game.on_screen(x, y, z + OVER_HEAD)
    if sx ~= nil then
        local loud = v.stage == "talking"
        tag = { x = sx * kit.draw.width(), y = sy * 1080, words = if loud then Karen.line else Karen.name, loud = loud }
    end
end)
if kit ~= nil then
    Stage.hud(function()
        local t = tag
        if t == nil or kit.busy() then
            return
        end
        local wide = kit.draw.measure(t.words, SIZE, "heavy") + 24
        kit.draw.rect(t.x - wide / 2 - 3, t.y - 45, wide + 6, 40, Look.INK)
        kit.draw.rect(t.x - wide / 2, t.y - 42, wide, 34, if t.loud then Look.CREAM else Look.YELLOW)
        kit.draw.text(t.words, t.x, t.y - 38, { size = SIZE, face = "heavy", color = Look.INK, align = "center" })
    end)
end

Settings.action({
    tab = TAB,
    key = "karen_now",
    label = "Call her now",
    help = "In a game, with a zombie near you.",
    run = function()
        if Outbreak.phase == "off" then
            Notices.say("Start a game first")
        else
            asked = true
        end
    end,
    closes = true,
})

return true

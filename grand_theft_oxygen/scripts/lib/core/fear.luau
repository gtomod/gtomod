-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- How people take it when you are the zombie. Whoever has you or one of yours in sight runs at once, and so do those next
-- to them a moment later. A few freeze on the spot, and a few put up a fight. Those who look the other way notice nothing
-- until somebody near them is bitten or runs.
--
-- In the other modes people run on sight too with "How scared people are" on that, under Victims.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Grab = require("@/core/grab")
local Host = require("@/host")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local TAB = "Your zombie"
local OFF, UNEASY, SCARED, TERRIFIED = "Not at all", "A bit", "Scared", "Terrified"
-- From how far off they know what you are, how many of a hundred care, how far panic jumps from one to the next, how
-- often it does, and how far off a bite is noticed, also by those who look the other way. Distances are metres.
type Level = { sees: number, cares: number, spreads: number, jumps: number, bite: number }
local LEVELS: { [string]: Level } = {
    [UNEASY] = { sees = 12, cares = 60, spreads = 5, jumps = 1, bite = 14 },
    [SCARED] = { sees = 40, cares = 100, spreads = 8, jumps = 1, bite = 22 },
    [TERRIFIED] = { sees = 70, cares = 100, spreads = 14, jumps = 2, bite = 35 },
}
local ON_SIGHT: Level = { sees = 40, cares = 100, spreads = 0, jumps = 0, bite = 0 } -- in the other modes
local MOST_LOOKS = 12 -- lines of sight in one go; the rest have their turn a moment later
local EVERY = 0.25 -- seconds
local GRACE = 3.0 -- seconds after you turn before anybody notices
local CATCHES_ON = { 0.3, 1.1 } -- seconds until the next one runs too
local AGAIN_AFTER = 12.0 -- seconds; whoever has got away by then can be scared again
local BRAVE_AGAIN = 6.0 -- the same for those who did not care
local COWERS = { 3.0, 6.0 } -- seconds
local COWER_SPREAD = 500 -- milliseconds longer, so that they never stand up by themselves first
local FIGHTS_FOR = 7.0 -- seconds; then they think better of it

Settings.choice({ tab = TAB, key = "you_fear", label = "How scared people are", help = "Scared: whoever sees a zombie runs at once. Those with their backs turned do not notice.", default = SCARED, options = { OFF, UNEASY, SCARED, TERRIFIED } })
Settings.number({ tab = TAB, key = "you_freeze", label = "Too scared to run", help = "How many crouch down for a few seconds. They are easy to get.", unit = "%", default = 15, min = 0, max = 100, step = 5, presets = { 0, 15, 30, 50 } })
Settings.number({ tab = TAB, key = "you_fight", label = "Fight back", help = "How many come at you with their fists.", unit = "%", default = 5, min = 0, max = 100, step = 5, presets = { 0, 5, 15, 30 } })

local cfg = Settings.values
local again: { [string]: number } = {} -- when somebody can be scared the next time
local soon: { { ped: string, at: number, jumps: number } } = {}
local runs_at: { [string]: number } = {} -- those who freeze or fight, and when they run after all
local next_look = 0.0
local began = 0.0
local turn = 0 -- which of the others is looked at next
local counts = { ran = 0, froze = 0, fought = 0 }

local Fear = {}

local function can_be(ped: string): boolean
    return Game.exists(ped) and not Zombies.is_cast(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) and not Grab.is_held(ped) and not Game.is_cop(ped)
end

local function react(ped: string, you: string, jumps: number)
    again[ped] = Game.now + AGAIN_AFTER
    local dice = math.random() * 100
    if dice < cfg.you_freeze then
        counts.froze += 1
        local seconds = COWERS[1] + math.random() * (COWERS[2] - COWERS[1])
        runs_at[ped] = Game.now + seconds
        Game.call("TASK::TASK_COWER", "h,i32,h,i32->", ped, math.floor(seconds * 1000) + COWER_SPREAD, you, 0)
    elseif dice < cfg.you_freeze + cfg.you_fight then
        counts.fought += 1
        runs_at[ped] = Game.now + FIGHTS_FOR
        Game.fight(ped, you)
    else
        counts.ran += 1
        Game.scare_up(ped, you, false)
    end
    local level = LEVELS[cfg.you_fear]
    if jumps <= 0 or level == nil then
        return
    end
    local x, y, z = Game.position(ped)
    if x == nil then
        return
    end
    for _, other in Zombies.people() do
        if other ~= ped and Game.now >= (again[other] or 0) and can_be(other) then
            local ox, oy, oz = Game.position(other)
            if ox ~= nil and Game.distance(x, y, z, ox, oy, oz) < level.spreads then
                again[other] = Game.now + AGAIN_AFTER
                table.insert(soon, { ped = other, at = Game.now + CATCHES_ON[1] + math.random() * (CATCHES_ON[2] - CATCHES_ON[1]), jumps = jumps - 1 })
            end
        end
    end
end

-- Everybody who has this zombie in sight. With `bite` it is about the moment its teeth land, which is heard as well.
local function look_round(zombie: string, level: Level, bite: boolean, tell: (string, string, number) -> ())
    local x, y, z = Game.position(zombie)
    if x == nil then
        return
    end
    local looks = 0
    for _, ped in Zombies.people() do
        if (not bite and Game.now < (again[ped] or 0)) or runs_at[ped] ~= nil or not can_be(ped) then
            continue
        end
        local px, py, pz = Game.position(ped)
        if px == nil or Game.distance(x, y, z, px, py, pz) >= (if bite then level.bite else level.sees) then
            continue
        end
        if not bite then
            local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
            if type(heading) == "number" and (x - px) * -math.sin(heading) + (y - py) * math.cos(heading) <= 0 then
                continue
            elseif looks >= MOST_LOOKS then
                return
            end
            looks += 1
            if Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", ped, zombie, true, false) == false then
                continue
            end
        end
        if bite or math.random() * 100 < level.cares then
            tell(ped, zombie, level.jumps)
        else
            again[ped] = Game.now + BRAVE_AGAIN
        end
    end
end

-- One of the zombies in the list, a different one each time.
local function another(): string?
    for _ = 1, #Zombies.list do
        turn = turn % #Zombies.list + 1
        local z = Zombies.list[turn]
        if not z.hidden and not Zombies.is_lying(z) and Game.exists(z.ped) and not Game.dead(z.ped) then
            return z.ped
        end
    end
    return nil
end

function Fear.start()
    Fear.clear()
    began = Game.now
end

-- Every frame while you are the zombie.
function Fear.tick(you: string)
    for i = #soon, 1, -1 do
        local one = soon[i]
        if Game.now >= one.at then
            table.remove(soon, i)
            if runs_at[one.ped] == nil and can_be(one.ped) then
                react(one.ped, you, one.jumps)
            end
        end
    end
    if Game.now < next_look or Game.now - began < GRACE then
        return
    end
    next_look = Game.now + EVERY
    for ped, at in runs_at do
        if Game.now >= at then
            runs_at[ped] = nil
            if can_be(ped) then
                Game.scare_up(ped, you, false)
            end
        end
    end
    local level = LEVELS[cfg.you_fear]
    if level == nil then
        return
    end
    look_round(you, level, false, react)
    local other = another()
    if other ~= nil then
        look_round(other, level, false, react)
    end
end

-- Your teeth have landed.
function Fear.saw_a_bite(you: string)
    local level = LEVELS[cfg.you_fear]
    if level ~= nil then
        look_round(you, level, true, react)
    end
end

-- In the other modes, with the setting for it.
Events.on("tick", function()
    if cfg.people_fear ~= Zombies.ON_SIGHT or Zombies.you ~= nil or #Zombies.list == 0 or cfg.hunt_you or Game.now < next_look then
        return
    end
    next_look = Game.now + EVERY / 2
    local zombie = another()
    if zombie ~= nil then
        look_round(zombie, ON_SIGHT, false, function(ped, from)
            again[ped] = Game.now + AGAIN_AFTER
            Game.scare_up(ped, from, false)
        end)
    end
end)
Events.on("ended", function()
    if Zombies.you == nil then
        table.clear(again)
        next_look = 0
    end
end)

function Fear.clear()
    if counts.ran + counts.froze + counts.fought > 0 then
        Host.log(string.format("fear: %d ran from you, %d froze, %d fought back", counts.ran, counts.froze, counts.fought))
    end
    counts = { ran = 0, froze = 0, fought = 0 }
    table.clear(again)
    table.clear(soon)
    table.clear(runs_at)
    next_look = 0
end

return Fear

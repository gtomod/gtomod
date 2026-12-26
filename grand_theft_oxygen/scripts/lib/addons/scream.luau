-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a runner of the Gruesome look that spots someone stops, looks at them and screams. Then it sprints, bent forward.

local Bones = require("@/core/joined")("core/bones")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

-- To change the screams, change these files. The number is how long it stands still for one, in seconds.
local FOLDER = "@/assets/sounds/runner/"
local MEN = { { "runner_scream_man_1.wav", 1.5 }, { "runner_scream_man_2.wav", 1.8 }, { "runner_scream_man_3.wav", 1.25 } }
local NEW_MAN, NEW_WOMAN = { "runner_scream_man_4.wav", 1.6 }, { "runner_scream_woman_4.wav", 1.8 } -- recorded by khaosm0nst3r
local WOMEN = { { "runner_scream_woman_1.wav", 1.5 }, { "runner_scream_woman_2.wav", 1.8 }, { "runner_scream_woman_3.wav", 1.25 } }

local FROM = 25.0 -- metres
local TOO_CLOSE = 4.0 -- it just grabs them
local RESTS = 20.0 -- seconds before the same one screams again
local QUIET = 1.0 -- seconds between the end of one scream and the next one of anybody
local NEAR, FAR = 3.0, 60.0 -- metres: as loud as it gets, and not to be heard any more
local TURNS = 5.0 -- radians a second
local MIX, NEW, FIRST = "Both", "khaosm0nst3r's", "The first ones"
local JAW, JAW_OPENS = "fb_jaw", 22 -- degrees
local LEANS_IN = 0.6 -- seconds until it is bent all the way
local BEND_EVERY = 0.1
local BEND_LASTS_MS = 400

Settings.switch({ tab = "Zombies", key = "runner_scream", label = "Runners scream first", help = "They stop, look at you, scream, then charge.", default = true })
Settings.choice({ tab = "Zombies", key = "scream_kinds", label = "Which screams", help = "The ones by khaosm0nst3r, the first ones or a mix.", default = MIX, options = { MIX, NEW, FIRST } })
Settings.number({ tab = "Zombies", key = "runner_lean", label = "Runners bend forward", help = "While they sprint. 0 is off.", unit = "°", default = 18, min = 0, max = 40, step = 2, presets = { 0, 10, 18, 26 } })

type Runner = { met: { [string]: boolean }, next: number, target: string?, until_when: number, runs_from: number }

local cfg = Rules.values
local runners: { [Zombies.Zombie]: Runner } = {}
local free_at = 0.0
local bend_at = 0.0
local no_bend = false

local function is_runner(z: Zombies.Zombie): boolean
    return z.gruesome and z.evolved
end

local function runner_of(z: Zombies.Zombie): Runner
    local r = runners[z]
    if r == nil then
        r = { met = {}, next = 0, target = nil, until_when = 0, runs_from = 0 }
        runners[z] = r
    end
    return r
end

local function scream(z: Zombies.Zombie, r: Runner, target: string)
    local woman = Game.call("PED::IS_PED_MALE", "h->b", z.ped) == false
    local first = if woman then WOMEN else MEN
    local one = first[math.random(#first)]
    if cfg.scream_kinds == NEW or cfg.scream_kinds == MIX and math.random() < 0.5 then
        one = if woman then NEW_WOMAN else NEW_MAN
    end
    local file, seconds = one[1] :: string, one[2] :: number
    r.target, r.until_when, r.next = target, Game.now + seconds, Game.now + RESTS
    free_at = Game.now + seconds + QUIET
    Zombies.hold(z, seconds)
    z.target = nil -- so that it sets off again right after
    local x, y, height = Game.position(z.ped)
    if x ~= nil and cfg.sound_volume > 0 then
        local head = Heads.at(z.ped, x, y, height)
        local heard = Host.play_at(FOLDER .. file, head.x, head.y, head.z, NEAR, FAR, cfg.sound_volume / 100)
        local you = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        local px, py, pz = Game.position(you)
        Host.log(string.format("scream: %s at %s, %.0f m from you%s", file, if target == you then "you" else "somebody", if px ~= nil then Game.distance(x, y, height, px, py, pz) else -1, if heard then "" else ", but the sound did not play"))
    end
end

-- True when it stops to scream, so that it does not go after them just yet.
Zombies.add_habit(function(z, target, distance): boolean
    if not is_runner(z) or not cfg.runner_scream then
        return false
    end
    local r = runner_of(z)
    if r.met[target] or distance > FROM then
        return false
    end
    if distance > TOO_CLOSE and Game.now >= r.next and Game.now >= free_at then
        if Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", z.ped, target, true, false) == false then
            return false -- it has not seen them yet
        end
        r.met[target] = true
        scream(z, r, target)
        return true
    end
    r.met[target] = true
    return false
end)

local function look_at(z: Zombies.Zombie, target: string, step: number)
    local x, y = Game.position(z.ped)
    local tx, ty = nil, 0.0
    if Game.exists(target) then
        tx, ty = Game.position(target)
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", z.ped)
    if x == nil or tx == nil or type(heading) ~= "number" then
        return
    end
    local off = (math.atan2(-(tx - x), ty - y) - heading + math.pi) % (2 * math.pi) - math.pi
    if math.abs(off) > 0.03 then
        local new = heading + math.clamp(off, -TURNS * step, TURNS * step)
        Game.call("ENTITY::SET_ENTITY_HEADING", "h,f32->", z.ped, (new + math.pi) % (2 * math.pi) - math.pi)
    end
end

-- The jaw turns around its own x, which points sideways.
local function open_jaw(ped: string)
    if no_bend then
        return
    end
    local fine, problem = Host.lean(ped, "jaw", JAW_OPENS, BEND_LASTS_MS, function()
        return Host.bend(ped, JAW, JAW_OPENS, 0, 0, BEND_LASTS_MS)
    end)
    if not fine and problem ~= nil then
        no_bend = true
        Host.log("runners cannot bend here: " .. problem)
    end
end

Events.on("tick", function(step)
    Host.keep_ears()
    if #Zombies.list == 0 then
        return
    end
    local bends = Game.now >= bend_at
    if bends then
        bend_at = Game.now + BEND_EVERY
    end
    for _, z in Zombies.list do
        if not is_runner(z) or not Game.exists(z.ped) or Game.dead(z.ped) then
            continue
        end
        local r = runner_of(z)
        if r.target ~= nil and Game.now < r.until_when then
            look_at(z, r.target, step)
            r.runs_from = 0
            if bends then
                open_jaw(z.ped)
            end
        elseif z.target ~= nil and Game.now >= z.still_until and not Zombies.is_grabbing(z) and cfg.runner_lean > 0 then
            if r.runs_from == 0 then
                r.runs_from = Game.now
            end
            if bends then
                Bones.lean(z.ped, cfg.runner_lean * math.min(1, (Game.now - r.runs_from) / LEANS_IN), BEND_LASTS_MS)
            end
        else
            r.runs_from = 0
        end
    end
end)

Events.on("died", function(z)
    runners[z] = nil
end)
Events.on("removed", function(z)
    runners[z] = nil
end)
Events.on("ended", function()
    table.clear(runners)
    free_at, bend_at = 0, 0
end)

return true

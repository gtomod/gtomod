-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: zombie voices near you, and your own heartbeat when you are badly hurt. The recordings are by khaosm0nst3r.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local FOLDER = "@/assets/sounds/"
local MEN = { "voice_man_1.wav", "voice_man_2.wav", "voice_man_3.wav" }
local WOMEN = { "runner/runner_scream_woman_4.wav" }
local WOMEN_LOUD = 0.6 -- a screech is sharper than a growl
local LASTS = 3.4 -- seconds, the longest of them
local NEAR, FAR = 3.0, 45.0 -- metres: as loud as it gets, and not to be heard any more

type Amount = { within: number, rest: number, varies: number }
local OFF, SELDOM, OFTEN = "Off", "Now and then", "Often"
local AMOUNTS: { [string]: Amount } = { -- metres, and seconds between two voices of anybody
    [SELDOM] = { within = 25, rest = 14, varies = 10 },
    [OFTEN] = { within = 35, rest = 5, varies = 4 },
}

local BEAT = "heartbeat.wav"
local SLOW, FAST = 1.1, 0.6 -- seconds from beat to beat, at the limit and near the end

Settings.choice({ tab = "Display", key = "zombie_voices", label = "Zombie voices", help = "Growls and screeches from zombies near you.", default = SELDOM, options = { OFF, SELDOM, OFTEN } })
Settings.number({ tab = "Display", key = "voices_volume", label = "Loudness of the voices", help = "On top of Sound effects. 0 is off.", unit = "%", default = 80, min = 0, max = 200, step = 10, presets = { 0, 40, 80, 120, 200 } })
Settings.number({ tab = "Display", key = "heart_volume", label = "Your heartbeat", help = "When you are badly hurt, faster the worse it is. On top of Sound effects. 0 is off.", unit = "%", default = 80, min = 0, max = 200, step = 10, presets = { 0, 40, 80, 120, 200 } })
Settings.number({ tab = "Display", key = "heart_below", label = "Heartbeat starts below", help = "How much of your health is left.", unit = "%", default = 30, min = 10, max = 90, step = 10, presets = { 20, 30, 50, 70 } })

local cfg = Rules.values
local next_voice = 0.0
local next_beat = 0.0
local speaks: { z: Zombies.Zombie, id: number, till: number }? = nil
local last_file = ""

local function pick(list: { string }): string
    local file = list[math.random(#list)]
    if file == last_file and #list > 1 then -- not the same one twice running
        file = list[(table.find(list, file) :: number) % #list + 1]
    end
    last_file = file
    return file
end

local function mouth(z: Zombies.Zombie): (number?, number, number)
    if not Game.exists(z.ped) then
        return nil, 0, 0
    end
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return nil, 0, 0
    end
    local head = Heads.at(z.ped, x, y, height)
    return head.x, head.y, head.z
end

local function can_speak(z: Zombies.Zombie): boolean
    return not z.hidden and not z.headless and Game.exists(z.ped) and not Game.dead(z.ped)
end

local function speak(player: string, amount: Amount)
    local x, y, height = Game.position(player)
    if x == nil then
        return
    end
    local near = {}
    for _, z in Zombies.list do
        if can_speak(z) then
            local zx, zy, zz = Game.position(z.ped)
            if zx ~= nil and Game.distance(x, y, height, zx, zy, zz) < amount.within then
                table.insert(near, z)
            end
        end
    end
    if #near == 0 then
        return
    end
    local z = near[math.random(#near)]
    local woman = Game.call("PED::IS_PED_MALE", "h->b", z.ped) == false
    local mx, my, mz = mouth(z)
    if mx == nil then
        return
    end
    local volume = cfg.sound_volume / 100 * cfg.voices_volume / 100 * (if woman then WOMEN_LOUD else 1)
    local _, id = Host.play_at(FOLDER .. pick(if woman then WOMEN else MEN), mx, my, mz, NEAR, FAR, volume)
    speaks = if id ~= nil then { z = z, id = id, till = Game.now + LASTS } else nil
end

-- What is left of your health, from 0 to 1, or nil when there is no telling.
local function health_left(player: string): number?
    local now = Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player)
    local most = Game.call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", player)
    if type(now) ~= "number" or type(most) ~= "number" or most <= 0 then
        return nil
    end
    return now / most
end

local function beat(player: string)
    local left = health_left(player)
    local limit = cfg.heart_below / 100
    if left == nil or left <= 0 or left >= limit then
        next_beat = Game.now + 0.25 -- soon enough to look again
        return
    end
    next_beat = Game.now + FAST + (SLOW - FAST) * left / limit
    Host.play_sound(FOLDER .. BEAT, cfg.sound_volume / 100 * cfg.heart_volume / 100)
end

Events.on("tick", function()
    if speaks ~= nil then -- the voice walks along with its mouth
        local x, y, height = mouth(speaks.z)
        if x == nil or Game.now >= speaks.till then
            speaks = nil
        else
            Host.move_sound(speaks.id, x, y, height)
        end
    end
    if cfg.sound_volume <= 0 then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return
    end
    if cfg.heart_volume > 0 and Game.now >= next_beat then
        beat(player)
    end
    local amount = AMOUNTS[cfg.zombie_voices]
    if amount ~= nil and cfg.voices_volume > 0 and Game.now >= next_voice and #Zombies.list > 0 then
        next_voice = Game.now + amount.rest + math.random() * amount.varies
        speak(player, amount)
    end
end)

Events.on("started", function()
    next_voice, next_beat, speaks = Game.now + 2, 0, nil
end)
Events.on("ended", function()
    speaks = nil
end)

return true

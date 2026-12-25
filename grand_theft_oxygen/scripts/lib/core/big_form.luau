-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Patient Zero's big form: he stops, swells up in a purple cloud, and comes out of it several times the size of
-- everybody else. What he becomes is in patient_zero.luau.
--
-- The size is that of the character: a script cannot make a body bigger.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local PatientZero = require("@/patient_zero") :: any
local Puffs = require("@/ui/puffs")
local Settings = require("@/core/settings")
local Sounds = require("@/ui/sounds")
local Spots = require("@/core/spots")
local Zombies = require("@/core/zombies")

local USUAL = 4 -- the size that is taken when the picked one is not installed
local STANDS = 1.8 -- seconds he stands still for it
local ROOM_WITHIN = 40.0 -- metres
local PUFF_EVERY = 0.12
local HEAD = 3.0 -- times its size, while he has no big body
local HEAD_EVERY = 0.4
local HEAD_LASTS_MS = 1200

Settings.number({ tab = "Hunt", key = "hunt_size", label = "How big he gets", help = "Patient Zero, after your first hit. Times the size of a normal zombie.", unit = "x", default = USUAL, min = 3, max = 5, step = 1, presets = { 3, 4, 5 } })

Settings.number({ tab = "Hunt", key = "hunt_brain", label = "A shot in the brain takes", help = "Of his health, once he is big. 0 makes it no weak spot.", unit = "%", default = 3, min = 0, max = 25, step = 1, presets = { 0, 1, 3, 5, 10 } })

local BigForm = {}

type Growing = { until_when: number, puff_at: number, head_at: number, cloudy: boolean, body: string, waits: boolean, size: number }
local growing: { [Zombies.Zombie]: Growing } = {}

local function of_size(size: number): Kinds.Kind
    local entry = table.clone(PatientZero.big)
    entry.name = PatientZero.big_sizes[size] or PatientZero.big.name
    return Kinds.make(entry)
end

-- What he turns into now, and its size: the picked one, or the usual one when the game does not have that.
function BigForm.pick(): (Kinds.Kind, number)
    local size = Settings.values.hunt_size
    local kind = of_size(size)
    if Kinds.installed(kind) == nil then
        kind, size = of_size(USUAL), USUAL
    end
    return kind, size
end

-- Whether he has started to grow, or is done.
function BigForm.done(z: Zombies.Zombie): boolean
    return growing[z] ~= nil
end

-- `into` is for the testing mode, which wants one particular look.
function BigForm.grow(z: Zombies.Zombie, into: Kinds.Kind?)
    if growing[z] ~= nil then
        return
    end
    local kind, size = BigForm.pick()
    Zombies.hold(z, STANDS)
    Sounds.at("gust.wav", z.ped)
    -- He would be stuck in a roof otherwise.
    local x, y, height = Game.position(z.ped)
    if x ~= nil then
        local rx, ry, rz = Spots.room(x, y, height, ROOM_WITHIN)
        if rx == nil then
            Host.log("no room around here for him to grow")
        elseif rx ~= x or ry ~= y then
            Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", z.ped, rx, ry, rz, false, false, false, 0.0)
        end
    end
    local body = z.ped
    local waits = Zombies.transform(z, into or kind)
    growing[z] = { until_when = Game.now + STANDS, puff_at = 0, head_at = 0, cloudy = true, body = body, waits = waits, size = size }
    Events.fire("growing", z)
end

local function cloud(z: Zombies.Zombie, size: number, pieces: number, push: number)
    local x, y, height = Game.position(z.ped)
    if x == nil then
        return
    end
    for i = 1, pieces do
        local turn = i / pieces * math.pi * 2 + math.random()
        Puffs.add({ x = x, y = y, z = height - 0.6 + math.random() * 1.7 * size, vx = math.cos(turn) * push, vy = math.sin(turn) * push, life = 1.2, size = 0.9 + 0.5 * size, thick = 0.85, color = Look.BREATH_DEEP })
    end
end

Events.on("tick", function()
    for z, g in growing do
        if table.find(Zombies.list, z) == nil then
            growing[z] = nil
            continue
        elseif not Game.exists(z.ped) then
            continue
        end
        if g.cloudy and Game.now >= g.puff_at then
            g.puff_at = Game.now + PUFF_EVERY
            cloud(z, if g.waits then g.size else 1, 3, 1.0)
        end
        if g.waits and z.ped ~= g.body then
            g.waits = false -- the big body is here
            g.until_when = Game.now
            z.size = g.size
        end
        if g.cloudy and Game.now >= g.until_when then
            g.cloudy = false
            cloud(z, z.size, 12, 2.0 + z.size)
            Sounds.at("stomp.wav", z.ped)
            if z.size > 1 and Settings.values.hunt_brain > 0 then
                Notices.say("Shoot him in the brain")
            end
        end
        if z.size > 1 then -- the weak spot glows
            local x, y, bottom, tall = Zombies.outline(z)
            if x ~= nil then
                Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, bottom + tall * 1.05, 255, 90, 170, 3.0 * z.size, 3 + 2 * math.sin(Game.now * 5))
            end
        end
        if z.ped == g.body and Game.now >= g.head_at then
            g.head_at = Game.now + HEAD_EVERY
            Host.swell_head(z.ped, HEAD, HEAD_LASTS_MS)
        end
    end
end)

return BigForm

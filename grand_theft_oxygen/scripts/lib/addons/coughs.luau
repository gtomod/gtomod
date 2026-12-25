-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: you can hear them. Whoever turns coughs, and zombies near you wheeze, more often as the air gets
-- to them. Only one at a time and with a rest in between, so a crowd does not turn into noise.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Sounds = require("@/ui/sounds")
local Zombies = require("@/core/zombies")

local LATE = 2.5 -- seconds; a cough that had to wait for others longer than this is left out
type Amount = { near: number, loud: number, cough_rest: number, rest: number, sooner: number, varies: number }
local OFF, SELDOM, OFTEN = "Off", "Now and then", "Often"
local AMOUNTS: { [string]: Amount } = { -- metres, how loud, and seconds: between coughs, between wheezes, less as the air gets to them
    [SELDOM] = { near = 12, loud = 0.45, cough_rest = 2.0, rest = 30, sooner = 10, varies = 15 },
    [OFTEN] = { near = 25, loud = 1, cough_rest = 1.2, rest = 7, sooner = 4, varies = 2 },
}
local FIRST_COUGH = 0.3 -- seconds after turning, along with the breath

Settings.choice({ tab = "Display", key = "breathing", label = "Coughs and wheezes", help = "What you hear from zombies near you.", default = SELDOM, options = { OFF, SELDOM, OFTEN } })
if Host.load("coughs") == false and Host.load("breathing") == nil then -- the switch it was before
    Settings.set("breathing", OFF)
end

local cfg = Rules.values
local cough_at: { [Zombies.Zombie]: number } = {}
local next_cough = 0.0
local next_wheeze = 0.0

Events.on("started", function()
    next_wheeze = 0
end)

Events.on("turned", function(z)
    cough_at[z] = Game.now + FIRST_COUGH
end)
Events.on("stirs", function(z)
    cough_at[z] = Game.now
end)
Events.on("died", function(z)
    cough_at[z] = nil
end)
Events.on("ended", function()
    table.clear(cough_at)
end)

-- One of those near you, and how spent it is, from 0 to 1.
local function somebody_near(within: number): (Zombies.Zombie?, number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    if x == nil then
        return nil, 0
    end
    local near = {}
    for _, zombie in Zombies.list do
        if Game.exists(zombie.ped) and not zombie.hidden then
            local zx, zy, zz = Game.position(zombie.ped)
            if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) < within then
                table.insert(near, zombie)
            end
        end
    end
    if #near == 0 then
        return nil, 0
    end
    local one = near[math.random(#near)]
    return one, math.clamp(one.breathed / Zombies.lifespan(one), 0, 1)
end

Events.on("tick", function()
    local amount = AMOUNTS[cfg.breathing]
    if amount == nil then
        return
    end
    for z, at in cough_at do
        if Game.now >= at and Game.now >= next_cough then
            cough_at[z] = nil
            if not z.hidden and Game.now - at < LATE then
                next_cough = Game.now + amount.cough_rest
                Sounds.at("cough.wav", z.ped, amount.loud)
                break
            end
        end
    end
    if #Zombies.list > 0 and Game.now >= next_wheeze then
        local z, spent = somebody_near(amount.near)
        next_wheeze = Game.now + amount.rest - amount.sooner * spent + math.random() * amount.varies
        if z ~= nil then
            Sounds.at(if spent > 0.6 and math.random() < 0.5 then "cough.wav" else "wheeze.wav", z.ped, amount.loud)
        end
    end
end)

return true

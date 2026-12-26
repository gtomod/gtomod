-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a small bar over evolved zombies and Patient Zero, for how much they can still take.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Shots = require("@/core/joined_2")("core/shots")
local Stage = require("@/ui/stage")
local Wear = require("@/core/joined_2")("core/wear")
local Zombies = require("@/core/zombies")

local OFF, HURT, ALWAYS = "Off", "Once hurt", "Always"
local MOST = 5 -- the closest ones
local FROM, BOSS_FROM = 30.0, 60.0 -- metres
local LOOK_EVERY = 0.2
local OVERHEAD = 0.9 -- metres above the middle of the body
local OVER_LYING = 0.45 -- the same for one that is down
local WIDE, HIGH = 0.9, 9 -- metres, and how high on a screen of 1080
local NARROWEST, WIDEST = 46, 110
local BOSS_WIDER = 1.8

Settings.choice({ tab = "Display", key = "health_bars", label = "Health bars", help = "Over evolved zombies and Patient Zero, while you can see them.", default = ALWAYS, options = { OFF, HURT, ALWAYS } })

local cfg = Rules.values
local kit = Host.screens
local picked: { { z: Zombies.Zombie, left: number, away: number, down: boolean } } = {}
local shown: { { x: number, y: number, wide: number, left: number, boss: boolean } } = {}
local next_look = 0.0

-- Where only shots in the head count, those are what it can still take.
local function left_of(z: Zombies.Zombie): number
    local left = Zombies.health_left(z)
    if not z.boss and Shots.head_kills() then
        left = math.min(left, 1 - z.head_hits / Shots.heads_needed(true))
    end
    return math.clamp(left, 0, 1)
end

local function pick()
    table.clear(picked)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if cfg.health_bars == OFF or Zombies.you ~= nil or not Game.exists(player) then
        return
    end
    local px, py, pz = Game.position(player)
    local bosses_only = Outbreak.mode ~= nil and Outbreak.mode == Outbreak.called("Testing") -- the others have a label there already
    for _, z in Zombies.list do
        if px == nil or z.hidden or not (z.boss or (z.evolved and not bosses_only)) or not Game.exists(z.ped) or Game.dead(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local away = if x ~= nil then Game.distance(x, y, height, px, py, pz) else math.huge
        if away > (if z.boss then BOSS_FROM else FROM) then
            continue
        end
        local left = left_of(z)
        if left <= 0 or (cfg.health_bars == HURT and left >= 0.995) then
            continue
        end
        table.insert(picked, { z = z, left = left, away = away, down = Game.call("PED::IS_PED_RAGDOLL", "h->b", z.ped) == true or Game.call("PED::_IS_PED_LYING_DOWN", "h->b", z.ped) == true })
    end
    table.sort(picked, function(a, b)
        return a.away < b.away
    end)
    for i = #picked, 1, -1 do
        if i > MOST or Game.call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", player, picked[i].z.ped, true, false) == false then
            table.remove(picked, i)
        end
    end
end

Events.on("tick", function()
    table.clear(shown)
    if kit == nil then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        pick()
    end
    for _, p in picked do
        local z = p.z
        if table.find(Zombies.list, z) == nil or not Game.exists(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        if x == nil then
            continue
        end
        local up = height + (if p.down then OVER_LYING * z.size else math.max(OVERHEAD + Zombies.taller(z), (Wear.tops[z.ped] or 0) + 0.1))
        local sx, sy = Game.on_screen(x, y, up)
        local _, above = Game.on_screen(x, y, up + 0.5)
        if sx ~= nil and above ~= 0 then
            local wide = math.clamp(math.abs(sy - above) * 2 * 1080 * WIDE, NARROWEST, WIDEST) * (if z.boss then BOSS_WIDER else 1)
            table.insert(shown, { x = sx * kit.draw.width(), y = sy * 1080, wide = wide, left = p.left, boss = z.boss })
        end
    end
end)
Events.on("ended", function()
    table.clear(picked)
    table.clear(shown)
end)

if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        for _, s in shown do
            local x = s.x - s.wide / 2
            kit.draw.rect(x - 3, s.y - 3, s.wide + 6, HIGH + 6, Look.INK)
            kit.draw.rect(x, s.y, s.wide * s.left, HIGH, if s.boss then Look.BREATH_DEEP else Look.RED)
        end
    end)
end

return true

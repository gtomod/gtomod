-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Power-up cans: now and then a zombie you kill leaves one behind. Walk over it to use it. The list of them is in
-- cans.luau; a mode that wants them calls Drops.open, Drops.roll for every kill, and Drops.clear.

local cans = require("@/cans")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Gear = require("@/core/gear")
local Hits = require("@/core/hits")
local Host = require("@/host")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Pickups = require("@/core/pickups")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Sounds = require("@/ui/sounds")
local Spots = require("@/core/spots")
local Stage = require("@/ui/stage")

local MODEL = "prop_am_energy_blackdragon_can_01a"
local MOST = 5 -- lying about at once
local BLINKS = 5.0 -- the last seconds before one goes, in which it blinks
local HOVERS = 0.75 -- metres above the ground
local TALL = 0.55 -- how big the picture is
local SEEN_FROM, NAMED_FROM = 60.0, 14.0 -- metres
local SMALLEST, LARGEST = 26, 170 -- on a screen that is 1080 high
local SURE = 100000
local BOSS_HARM = 100
local HINT_EVERY = 4.0
local CARD_TOP = 1080 - 236 - 24 -- the small scorecard; what is on is listed above it

export type Can = { key: string, name: string, color: { number }, help: string, lasts: string? }
type Lying = { can: Can, pickup: Pickups.Pickup, goes_at: number }

local TAB = "Cans"
Settings.number({ tab = "Rounds", key = "can_chance", label = "Power-up cans", help = "How many of your kills leave one. What each does is under Extras.", unit = "%", default = 4, min = 0, max = 100, step = 1, presets = { 0, 4, 8, 15, 30 } })
Settings.number({ tab = TAB, key = "can_seconds", label = "They stay for", help = "Then they are gone. They blink at the end.", unit = " s", default = 20, min = 5, max = 120, step = 5, presets = { 10, 20, 40, 60 } })
for _, can in cans :: { Can } do
    Settings.switch({ tab = TAB, key = can.key, label = can.name, help = can.help, default = true })
end
Settings.number({ tab = TAB, key = "glass_seconds", label = "Glass Lungs lasts", help = "How long any hit kills.", unit = " s", default = 30, min = 5, max = 120, step = 5, presets = { 15, 30, 60 } })
Settings.number({ tab = TAB, key = "double_seconds", label = "Double Bubble lasts", help = "How long you get double points.", unit = " s", default = 60, min = 10, max = 180, step = 5, presets = { 30, 60, 90 } })

local cfg = Rules.values
local kit = Host.screens
local Drops = {}

local open = false
local lying: { Lying } = {}
local useless: { [string]: boolean } = {} -- cans that do nothing in this mode
local bag: { Can } = {} -- each one comes once before any comes again
local on_until: { [string]: number } = {}
local next_hint = 0.0
local shown: { { x: number, y: number, size: number, color: { number }, name: string? } } = {}

local function is_on(key: string): boolean
    return (on_until[key] or 0) > Game.now
end

local function draw_one(): Can?
    for i = #bag, 1, -1 do
        if not cfg[bag[i].key] then
            table.remove(bag, i)
        end
    end
    if #bag == 0 then
        for _, can in cans :: { Can } do
            if cfg[can.key] and not useless[can.key] then
                table.insert(bag, can)
            end
        end
    end
    return if #bag > 0 then table.remove(bag, math.random(#bag)) else nil
end

local USES: { [string]: (string) -> (boolean, string) } = {
    can_oxygen = Gear.big_breath,
    can_refill = Gear.refill,
    can_wind = Gear.second_wind,
}

-- True when it did something. One that would be wasted stays where it is.
local function use(can: Can, player: string): boolean
    local worked, words = true, ""
    if can.lasts ~= nil then
        on_until[can.key] = Game.now + cfg[can.lasts]
        words = string.format("%d seconds", cfg[can.lasts])
    else
        worked, words = USES[can.key](player)
    end
    if worked then
        Sounds.at("pop.wav", player)
        Host.log("can taken: " .. can.name)
        Notices.say(can.name .. "! " .. words)
    elseif Game.now >= next_hint then
        next_hint = Game.now + HINT_EVERY
        Notices.say(can.name .. ": " .. words)
    end
    return worked
end

local function forget(l: Lying)
    local at = table.find(lying, l)
    if at ~= nil then
        table.remove(lying, at)
    end
end

-- Puts one on the ground.
function Drops.put(can: Can, x: number, y: number, z: number)
    if #lying >= MOST then
        Pickups.remove(lying[1].pickup)
        table.remove(lying, 1)
    end
    local l = { can = can, goes_at = Game.now + cfg.can_seconds } :: any
    l.pickup = Pickups.add({
        x = x,
        y = y,
        z = z,
        model = if kit == nil then MODEL else nil, -- our own picture is easier to see, and leaves the game alone
        color = can.color,
        on_take = function(): boolean
            if not use(can, Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
                return false
            end
            forget(l)
            return true
        end,
    })
    table.insert(lying, l)
    Host.log("can left behind: " .. can.name)
end

-- After a kill of yours: perhaps it leaves one. `chance` in percent, or the one from the settings for Rounds.
function Drops.roll(ped: string, chance: number?)
    local percent = chance or cfg.can_chance
    if not open or percent <= 0 or math.random() * 100 >= percent or not Game.exists(ped) then
        return
    end
    local x, y, z = Game.position(ped)
    local can = if x ~= nil then draw_one() else nil
    if can ~= nil then
        Drops.put(can, x :: number, y, Spots.under(x :: number, y, z + 0.5) or z - 0.9)
        Notices.say("It left a can of " .. can.name .. ". Walk over it")
    end
end

-- One of each in a half circle in front of you, for the tests.
function Drops.put_all(player: string): boolean
    local x, y, z = Game.position(player)
    if x == nil then
        return false
    end
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0
    for i, can in cans :: { Can } do
        local turn = heading + (i - (#cans + 1) / 2) * 0.55
        local cx, cy = x - math.sin(turn) * 6, y + math.cos(turn) * 6
        Drops.put(can, cx, cy, Spots.under(cx, cy, z) or z - 0.9)
    end
    return true
end

-- What points are multiplied by now.
function Drops.points_times(): number
    return if is_on("can_double") then 2 else 1
end

-- Where the strips above the scorecard end, for whoever wants to put another one there.
function Drops.bars_top(): number
    local top = CARD_TOP - 14
    for _, can in cans :: { Can } do
        if can.lasts ~= nil and is_on(can.key) then
            top -= 50
        end
    end
    return top
end

function Drops.count(): number
    return #lying
end

-- `without` names the cans that would do nothing in this mode, by key.
function Drops.open(without: { [string]: boolean }?)
    Drops.clear()
    useless = without or {}
    open = true
end

function Drops.clear()
    open = false
    for i = #lying, 1, -1 do
        Pickups.remove(lying[i].pickup)
    end
    table.clear(lying)
    table.clear(bag)
    table.clear(on_until)
    table.clear(shown)
end

local function place_pictures()
    table.clear(shown)
    if kit == nil or #lying == 0 then
        return
    end
    local px, py, pz = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if px == nil then
        return
    end
    local width = kit.draw.width()
    local nearest, nearest_away = nil, NAMED_FROM
    for i, l in lying do
        local p, left = l.pickup, l.goes_at - Game.now
        local away = Game.distance(px, py, pz, p.x, p.y, p.z)
        if away > SEEN_FROM or (left < BLINKS and left * 4 % 2 < 0.7) then
            continue
        end
        local z = p.z + HOVERS + math.sin(Game.now * 2.5 + i) * 0.07
        local sx, sy = Game.on_screen(p.x, p.y, z)
        local _, above = Game.on_screen(p.x, p.y, z + 0.5)
        if sx ~= nil and above ~= 0 then
            local size = math.clamp(math.abs(sy - above) * 2 * 1080 * TALL, SMALLEST, LARGEST)
            local picture = { x = sx * width, y = sy * 1080, size = size, color = l.can.color, name = nil }
            table.insert(shown, picture)
            if away < nearest_away then
                nearest, nearest_away = picture :: any, away
                nearest.name = l.can.name
            end
        end
    end
    for _, picture in shown do
        if picture ~= nearest then
            picture.name = nil
        end
    end
end

Events.on("tick", function()
    for _, l in table.clone(lying) do
        if Game.now >= l.goes_at then
            forget(l)
            Pickups.remove(l.pickup)
        end
    end
    place_pictures()
end)

Events.on("hit", function(z)
    if is_on("can_glass") and not Game.dead(z.ped) then
        Hits.bonus(z, if z.boss then BOSS_HARM else SURE, Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    end
end)
Events.on("ended", Drops.clear)
Events.on("unload", Drops.clear)

if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        local picture = if #shown > 0 then kit.draw.picture("@/assets/can.png") else nil
        for _, s in shown do
            if picture ~= nil then
                kit.draw.image(picture, s.x - s.size / 2, s.y - s.size / 2, s.size, s.size, { s.color[1], s.color[2], s.color[3], 1 })
            end
            if s.name ~= nil then
                kit.draw.text(string.upper(s.name), s.x, s.y - s.size / 2 - 30, { size = 24, face = "heavy", color = s.color, align = "center" })
            end
        end
        local top = CARD_TOP - 14
        for _, can in cans :: { Can } do
            if can.lasts ~= nil and is_on(can.key) then
                local words = string.format("%s  %d", string.upper(can.name), math.ceil(on_until[can.key] - Game.now))
                local wide = kit.draw.measure(words, 26, "heavy") + 28
                local x = kit.draw.width() - 24 - wide
                top -= 50
                kit.draw.rect(x, top, wide, 44, Look.INK)
                kit.draw.rect(x, top + 38, wide * math.clamp((on_until[can.key] - Game.now) / cfg[can.lasts], 0, 1), 6, can.color)
                kit.draw.text(words, x + 14, top + 5, { size = 26, face = "heavy", color = can.color })
            end
        end
    end)
end

return Drops

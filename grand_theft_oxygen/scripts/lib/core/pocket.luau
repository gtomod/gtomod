-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What you buy from Bob for a bad moment stays in your pocket until you want it, and what is at work shows above the
-- scorecard with the time it has left.

local Drops = require("@/core/drops")
local Events = require("@/core/events")
local Fit = require("@/ui/fit")
local Game = require("@/core/game")
local Gear = require("@/core/gear")
local Host = require("@/host")
local Look = require("@/ui/look")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")
local Shop = require("@/ui/shop")
local Sounds = require("@/ui/sounds")
local Stage = require("@/ui/stage")
local UseKey = require("@/core/use_key")

local KEEPS = { adrenaline = true, fan = true, breath = true } -- what is worth waiting with
local MOST = 3 -- of a kind
local WIDEST = 420 -- as wide as the scorecard

Settings.switch({ tab = "Rounds", key = "keep_bought", label = "Keep adrenaline for later", help = "The fan and Big Breath too. Use them with the \"Do it\" key. Off: they work when you buy them.", default = true })

local cfg = Settings.values
local kit = Host.screens

local Pocket = {}

local held: { { item: any, count: number } } = {}

function Pocket.count(does: string): number
    for _, h in held do
        if h.item.does == does then
            return h.count
        end
    end
    return 0
end

function Pocket.clear()
    table.clear(held)
end

-- Hands over something Bob sells, into your pocket if it is for later. The same answers as Gear.give.
function Pocket.give(item: any, player: string): (boolean, string)
    if not KEEPS[item.does] or not cfg.keep_bought then
        return Gear.give(item, player)
    end
    local mine: any = nil
    for _, h in held do
        if h.item.does == item.does then
            mine = h
        end
    end
    if mine == nil then
        mine = { item = item, count = 0 }
        table.insert(held, mine)
    elseif mine.count >= MOST then
        return false, "Your pockets are full of those"
    end
    mine.count += 1
    return true, string.format("In your pocket. %s or D-pad left to use it", UseKey.name())
end

-- One that would be wasted stays in your pocket.
local function use(h: any): string
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Game.dead(player) then
        return ""
    end
    local worked, words = Gear.give(h.item, player)
    Host.log(string.format("used: %s, %s", h.item.name, if worked then "worked" else "not now: " .. words))
    if worked then
        h.count -= 1
        if h.count <= 0 then
            table.remove(held, table.find(held, h))
        end
        Sounds.at("pop.wav", player)
    end
    Notices.say(h.item.name .. ": " .. words)
    return words
end

-- Call every frame while there is something to use it for.
function Pocket.tick()
    if #held == 0 or not UseKey.pressed() then
        return
    elseif #held == 1 or kit == nil then
        use(held[1])
        return
    end
    local items = {}
    for _, h in held do
        table.insert(items, { name = h.item.name, help = h.item.help, held = h })
    end
    Shop.open({
        title = "Your pockets",
        items = items,
        price = function(item)
            return "x" .. item.held.count
        end,
        buy = function(item)
            Shop.close()
            return use(item.held)
        end,
    })
end

local function words(): string
    local list = {}
    for _, h in held do
        table.insert(list, if h.count > 1 then string.format("%s x%d", h.item.name, h.count) else h.item.name)
    end
    return UseKey.name() .. ":  " .. table.concat(list, ", ")
end

if kit ~= nil then
    Stage.hud(function()
        if kit.busy() then
            return
        end
        local top = Drops.bars_top()
        local right = kit.draw.width() - 24
        local left, whole = Gear.rush()
        if left > 0 then
            local text = string.format("ADRENALINE  %d", math.ceil(left))
            local wide = kit.draw.measure(text, 26, "heavy") + 28
            top -= 50
            kit.draw.rect(right - wide, top, wide, 44, Look.INK)
            kit.draw.rect(right - wide, top + 38, wide * math.clamp(left / whole, 0, 1), 6, Look.RED)
            kit.draw.text(text, right - wide + 14, top + 5, { size = 26, face = "heavy", color = Look.CREAM })
        end
        if #held > 0 then
            local text = words()
            local size, wide = Fit.size(text, 24, "bold", WIDEST - 28)
            top -= 50
            kit.draw.rect(right - wide - 28, top, wide + 28, 44, Look.INK)
            kit.draw.text(text, right - wide - 14, top + 22 - size * 0.6, { size = size, face = "bold", color = Look.YELLOW })
        end
    end)
end

Events.on("unload", Pocket.clear)

return Pocket

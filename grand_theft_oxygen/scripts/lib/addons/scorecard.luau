-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the scorecards at the bottom right. A small one while you play, and a big one when it is over.
-- What is on them comes from the mode: see `card` and `result` in modes.luau.

local Daily = require("@/core/daily")
local Events = require("@/core/events")
local Fit = require("@/core/joined_screens")("ui/fit")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Makers = require("@/makers")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/settings")
local Stage = require("@/ui/stage")

local EDGE = 24 -- from the right and the bottom of the screen
local STAYS = 15.0 -- seconds the big one stays up
local SLIDE = 0.35
local GAIN_FOR = 2.0 -- seconds a "+200" shows
local SMALL_W, SMALL_H = 420, 236
local BIG_W, BIG_H = 640, 680
local BIG = 0.9 -- how large it is drawn
local SMALL_ROOM, BIG_ROOM = 254, 408 -- how wide the words at the top may be, before they run into the can
local COLUMN = 180 -- how wide one of the four numbers on the small one may be

Settings.switch({ tab = "Display", key = "show_hud", label = "Scorecard while you play", help = "The small one at the bottom right.", default = true })
Settings.switch({ tab = "Display", key = "show_result", label = "Scorecard at the end", help = "The big one with all your numbers.", default = true })

local cfg = Settings.values
local kit = Host.screens
local result: any = nil
local result_at = 0.0
local gain = ""
local gain_at = -100.0

Events.on("started", function()
    result = nil
    gain_at = -100.0
end)
Events.on("gain", function(words)
    gain = words
    gain_at = Game.now
end)
local function show(new)
    result = new
    result_at = Game.now
end
Events.on("result", show)
Events.on("show_card", show)

local function words(text: string, x: number, y: number, size: number, color: { number }, align: string?, face: string?)
    kit.draw.text(text, x, y, { size = size, face = face or "heavy", color = color, align = align })
end

-- The same, made smaller when it is wider than the room there is.
local function fitted(text: string, x: number, y: number, size: number, room: number, face: string?, color: { number }?, align: string?): number
    local fits, wide = Fit.size(text, size, face or "heavy", room)
    words(text, x, y + (size - fits) / 2, fits, color or Look.INK, align, face)
    return wide
end

local function backing(name: string, x: number, y: number, w: number, h: number, band: number)
    local picture = kit.draw.picture("@/assets/" .. name .. ".png")
    if picture ~= nil then
        kit.draw.image(picture, x, y, w, h)
        return
    end
    kit.draw.rect(x + 3, y + 43, w - 14, h - 58, Look.INK)
    kit.draw.rect(x + 9, y + 49, w - 26, h - 70, Look.CREAM)
    kit.draw.rect(x + 9, y + 49, w - 26, band, Look.YELLOW)
end

-- A few words on a strip above a card, from this edge on.
local function tag(text: string, x: number, y: number, color: { number }, from_right: boolean)
    local w = kit.draw.measure(text, 28, "heavy") + 32
    local left = if from_right then x - w else x
    kit.draw.rect(left, y, w, 48, Look.INK)
    kit.draw.rect(left + 5, y + 5, w - 10, 38, color)
    words(text, left + 16, y + 7, 28, Look.CREAM)
end

-- Up to four numbers, two by two.
local function draw_small(card: any)
    local x, y = kit.draw.width() - SMALL_W - EDGE, 1080 - SMALL_H - EDGE
    if Game.now - gain_at < GAIN_FOR then
        tag(gain, x + 6, y - 14, Look.TEAL, false)
    elseif Daily.playing ~= nil then
        tag("DAILY", x + 6, y - 14, Look.RED, false)
    end
    backing("score_small", x, y, SMALL_W, SMALL_H, 58)
    fitted(card.title, x + 26, y + 56, 32, SMALL_ROOM)
    for i, stat in card.stats do
        local left = x + (if i % 2 == 1 then 26 else 216)
        local top = y + (if i <= 2 then 107 else 158)
        fitted(stat[1], left, top, 19, COLUMN, "bold")
        fitted(tostring(stat[2]), left, top + 16, 28, COLUMN, nil, stat[3] or if i == 1 then Look.RED else Look.INK)
    end
end

-- Up to eight rows and a line for the best score. Drawn at nine tenths, so that it starts below the place where
-- the game itself says what you pick up.
local function draw_big(shown: any, age: number)
    local out = 1 - math.clamp(math.min(age, (shown.stays or STAYS) - age) / SLIDE, 0, 1)
    local wide, high = BIG_W * BIG, BIG_H * BIG
    local x, y = kit.draw.width() - wide - EDGE + out * out * (wide + EDGE), 1080 - high - EDGE
    -- From here on everything is measured on the full size card.
    local function at(right: number, down: number): (number, number)
        return x + right * BIG, y + down * BIG
    end
    local function put(text: string, right: number, down: number, size: number, room: number, face: string?, color: { number }?, align: string?): number
        local left, top = at(right, down)
        return fitted(text, left, top, size * BIG, room * BIG, face, color, align) / BIG
    end
    local function bar(right: number, down: number, w: number, h: number, color: { number })
        local left, top = at(right, down)
        kit.draw.rect(left, top, w * BIG, h * BIG, color)
    end
    if shown.unlocked ~= nil then
        tag(shown.unlocked, x + wide - 8, if shown.tag ~= nil then y - 66 else y - 14, Look.TEAL, true)
    end
    if shown.tag ~= nil then
        tag(shown.tag, x + wide - 8, y - 14, Look.RED, true)
    end
    backing("score_big", x, y, wide, high, 122 * BIG)
    put(shown.title, 32, 56, 46, BIG_ROOM)
    put(shown.line, 34, 111, 24, BIG_ROOM, "bold")
    put("(by " .. Makers .. ")", 34, 143, 16, BIG_ROOM, "bold")
    for i, stat in shown.stats do
        local top = 186 + (i - 1) * 49
        local value = put(tostring(stat[2]), BIG_W - 46, top - 2, 32, 340, nil, stat[3] or if i == 1 then Look.RED else Look.INK, "right")
        put(stat[1], 34, top, 28, BIG_W - 100 - value, "bold")
        bar(34, top + 41, BIG_W - 80, 2, Look.SAND)
    end
    local by_level = if shown.best_label == nil then shown.level else nil -- the daily card has a label of its own
    local best, middle, room = BIG_H - 84, BIG_W / 2 - 6, BIG_W - 90
    if shown.uncounted then
        put(if shown.practice then "Only a test" elseif shown.why_uncounted ~= nil then shown.why_uncounted else "A goofy helper was on, so no best score", middle, best + 3, 25, room, nil, Look.BLUE, "center")
    elseif shown.new_best then
        bar(26, best - 6, BIG_W - 64, 50, Look.INK)
        bar(31, best - 1, BIG_W - 74, 40, Look.TEAL)
        put((if by_level ~= nil then "BEST ON " .. string.upper(by_level) .. "!  " else "NEW BEST!  ") .. shown.best, middle, best + 1, 30, room, nil, Look.CREAM, "center")
    else
        put((shown.best_label or if by_level ~= nil then "Best on " .. by_level .. ": " else "Best: ") .. shown.best, middle, best + 1, 30, room, nil, Look.BLUE, "center")
    end
end

-- Without the drawing kit the numbers still show, as plain text.
Events.on("draw", function()
    if kit ~= nil or not cfg.show_hud or Outbreak.phase ~= "active" then
        return
    end
    local card = (Outbreak.mode :: any).card()
    Host.box(20, 118, 306, 36 + #card.stats * 20, Look.CREAM, 8)
    Host.text(34, 127, card.title, Look.RED)
    for i, stat in card.stats do
        Host.text(34, 127 + i * 20, string.format("%s: %s", stat[1], tostring(stat[2])), Look.INK)
    end
end)

if kit ~= nil then
    local last = 0.0
    Stage.hud(function()
        local since = Game.now - last
        last = Game.now
        if kit.busy() then
            return
        end
        if Outbreak.phase == "active" then
            if cfg.show_hud and Outbreak.mode ~= nil and not Host.phone_is_out() then -- the phone's keys are named there
                draw_small(Outbreak.mode.card())
            end
            return
        end
        if Host.phone_is_out() then -- the card waits until it is put away
            result_at += since
            return
        end
        local age = Game.now - result_at
        if result ~= nil and (cfg.show_result or result.again) and age < (result.stays or STAYS) then
            draw_big(result, age)
        end
    end)
end

return true

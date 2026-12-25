-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A list to pick from, drawn on the left like the settings panel: Bob's shop, and the ways to end an escort.
-- Zombies do not wait while it is open.
--
-- Items with a `group` are spread over pages of that name; left and right go from one to the next.

local Fit = require("@/ui/fit")
local Host = require("@/host")
local Look = require("@/ui/look")

local UI = Host.screens

local X, Y, W = 60, 70, 760
local ROW_H = 56
local TABS_H = 52
local LEFT, RIGHT = X + 34, X + W - 34

export type Offer = {
    title: string,
    items: { any },
    fresh: boolean?, -- always opens on the first line
    points: (() -> number)?, -- leave it out where nothing costs points
    price: (any) -> number | string,
    buy: (any) -> string, -- returns what is said about it
}

local Shop = {}

local offer: Offer? = nil
local selected = 1
local groups: { string } = {} -- empty when there is only one page
local group = 1
local items: { any } = {} -- the ones on this page
local title = "" -- of the last list; the same one opens where you left it
local said = ""
local screen: any = { is_open = false }

local function to_group(wanted: number)
    group, items = wanted, {}
    if offer == nil then
        return
    end
    for _, item in offer.items do
        if #groups == 0 or item.group == groups[group] then
            table.insert(items, item)
        end
    end
end

function screen:update(_: number): boolean
    local input = UI.input
    if offer == nil or input.pressed("back") then
        return false
    elseif input.pressed("up") then
        selected = (selected - 2) % #items + 1
        said = ""
    elseif input.pressed("down") then
        selected = selected % #items + 1
        said = ""
    elseif #groups > 1 and (input.pressed("left") or input.pressed("tab_left")) then
        to_group((group - 2) % #groups + 1)
        selected, said = 1, ""
    elseif #groups > 1 and (input.pressed("right") or input.pressed("tab_right")) then
        to_group(group % #groups + 1)
        selected, said = 1, ""
    elseif input.pressed("accept") then
        said = offer.buy(items[selected])
    end
    return true
end

local function words(text: string, x: number, y: number, size: number, color: { number }, more: any?)
    local options = more or {}
    options.size, options.face, options.color = size, options.face or "heavy", color
    UI.draw.text(text, x, y, options)
end

function screen:draw(on_top: boolean)
    if offer == nil then
        return
    end
    local draw = UI.draw
    local rows = Y + (if #groups > 1 then 118 + TABS_H else 118)
    local bottom = rows + #items * ROW_H
    draw.rect(X, Y, W, bottom - Y + 176, Look.INK)
    draw.rect(X + 8, Y + 8, W - 16, 96, Look.RAINCOAT)
    draw.rect(X + 8, Y + 110, W - 16, bottom - Y + 58, Look.CREAM)
    words(offer.title, LEFT, Y + 32, 44, Look.INK)
    local points = if offer.points ~= nil then offer.points() else math.huge
    if offer.points ~= nil then
        words(string.format("%d points", points), RIGHT, Y + 38, 32, Look.INK, { align = "right" })
    end
    if #groups > 1 then
        local wide = (RIGHT - LEFT) / #groups
        for i, name in groups do
            local x = LEFT + (i - 1) * wide
            if i == group then
                draw.rect(x, Y + 118, wide, TABS_H - 10, Look.INK)
            end
            words(name, x + wide / 2, Y + 125, 26, if i == group then Look.YELLOW else Look.INK, { align = "center" })
        end
    end
    for i, item in items do
        local y = rows + (i - 1) * ROW_H
        if i == selected then
            draw.rect(LEFT - 14, y, RIGHT - LEFT + 28, ROW_H, Look.INK)
            draw.rect(LEFT - 10, y + 4, RIGHT - LEFT + 20, ROW_H - 8, Look.YELLOW)
        end
        local mid = y + ROW_H / 2 - 17
        local price = offer.price(item)
        local room = RIGHT - LEFT - 36 - draw.measure(tostring(price), 28, "heavy")
        local size = Fit.size(item.name, 28, "bold", room)
        words(item.name, LEFT + 4, mid + 17 * (1 - size / 28), size, Look.INK, { face = "bold" })
        words(tostring(price), RIGHT - 8, mid, 28, if type(price) == "string" or points >= price then Look.INK else Look.RED, { align = "right" })
    end
    words(if said ~= "" then said else items[selected].help, LEFT, bottom + 14, 25, if said ~= "" then Look.BLUE else Look.INK, { face = "plain", wrap = RIGHT - LEFT })
    if on_top then
        words(UI.input.name("accept") .. (if offer.points ~= nil then "  buy" else "  pick"), LEFT, bottom + 128, 22, Look.CREAM)
        words(UI.input.name("back") .. "  close", RIGHT, bottom + 128, 22, Look.CREAM, { align = "right" })
    end
end

function screen:_opened()
    self.is_open = true
end

function screen:_closed()
    self.is_open = false
end

-- False when this VISE cannot show it.
function Shop.open(new_offer: Offer): boolean
    if UI == nil then
        return false
    end
    if new_offer.title ~= title or new_offer.fresh then
        title, selected, group = new_offer.title, 1, 1
    end
    offer = new_offer
    said = ""
    table.clear(groups)
    for _, item in new_offer.items do
        if item.group ~= nil and table.find(groups, item.group) == nil then
            table.insert(groups, item.group)
        end
    end
    to_group(math.clamp(group, 1, math.max(#groups, 1)))
    selected = math.clamp(selected, 1, math.max(#items, 1))
    if not screen.is_open then
        UI.focus(screen)
    end
    return true
end

function Shop.is_open(): boolean
    return screen.is_open
end

-- Closes it on the next frame.
function Shop.close()
    offer = nil
end

return Shop

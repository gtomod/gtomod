-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Lines a prop of the game up with someone's body. For the zombies' silly hats and for what you wear yourself.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")

-- `bottom` is how far above the middle of the body its underside goes, in metres. For the back it is the
-- height of its middle. `lie` lays a thing that stands on its edge down flat, such as a ring, so that it goes round
-- a neck or a waist.
-- `top` goes before `bottom`: how far up its upper end goes. For a tall thing, whose stand is hidden in the body.
-- `biggest` and `highest` are for one that may be larger, or stick out further above the head, than the others.
export type Thing = { model: string, closer: number?, bottom: number, top: number?, lie: boolean?, biggest: number?, highest: number? }

local BEHIND = 0.16 -- metres from the middle of the body to the back
local FLAT = 0.5 -- a thing on the back that is less than this part as high as it is deep lies flat, so it is stood up
local BIGGEST = 1.4 -- metres; anything larger would hide whoever wears it
local HIGHEST = 1.45 -- metres above the middle of the body; whatever would stick out further on a head sits lower
local MISFIT = 12.0 -- centimetres

-- What a prop reports every time, which would fill the log. The bone comes with its last line, "in place".
local EVERYDAY = { "^bone %d", "^model ", "^off %(", "^place kept", "^the game reads" }
local bones: { [string]: string } = {}
local fitted: { [string]: boolean } = {}

local Wear = {}

-- By place and model: the ones that ended up too far off, which should come off again.
Wear.misfits = {} :: { [string]: boolean }

-- The places on your own body that are taken by something you picked: "head", "body" or "back".
Wear.yours = {} :: { [string]: boolean }

-- How far above the middle of its body the thing on somebody's head ends, by body.
Wear.tops = {} :: { [string]: number }

local fits: { [string]: any } = {}
local refused: { [string]: boolean } = {}

function Wear.in_game(thing: Thing): boolean
    if refused[thing.model] then
        return false
    end
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(thing.model)) == true then
        return true
    end
    refused[thing.model] = true
    Host.log("no prop called " .. thing.model .. " in this game")
    return false
end

-- Whether it turned out that the game does not make this one.
function Wear.is_refused(model: string): boolean
    return refused[model] == true
end

-- What Host.new_worn_prop needs for it, from the model's own size, or nil until it has loaded.
function Wear.fit(thing: Thing, place: string): any?
    local key = place .. ":" .. thing.model .. (if thing.lie then ":flat" else "")
    if refused[thing.model] then
        return nil
    elseif fits[key] ~= nil then
        return fits[key]
    end
    local hash = Host.model_hash(thing.model)
    if Game.call("STREAMING::HAS_MODEL_LOADED", "u64->b", hash) ~= true then
        return nil
    end
    local low, high = buffer.create(16), buffer.create(16)
    Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", hash, low, high)
    local least, most = {}, {}
    local size = 0.0
    for axis = 1, 3 do
        least[axis] = buffer.readf32(low, axis * 4 - 4)
        most[axis] = buffer.readf32(high, axis * 4 - 4)
        size = math.max(size, most[axis] - least[axis])
    end
    if not (size > 0.05 and size <= (thing.biggest or BIGGEST)) then
        refused[thing.model] = true
        Host.log(string.format("%s is %.2f m, so it is not used", thing.model, size))
        return nil
    end
    local on_back = place == "back"
    local wide, high_up = most[2] - least[2], most[3] - least[3]
    local stood_up = on_back and high_up < wide * FLAT -- a keyboard, say: flat against the back, its top facing out
    local tipped = stood_up or thing.lie == true -- both turn it a quarter, so that what was deep is high
    local thick = if stood_up then high_up else wide
    local tall = if tipped then wide else high_up
    local bottom = if on_back then thing.bottom elseif thing.top ~= nil then thing.top - tall else math.min(thing.bottom, (thing.highest or HIGHEST) - tall)
    fits[key] = {
        models = { thing.model },
        side = -(least[1] + most[1]) / 2,
        forward = (if tipped then 0 else -(least[2] + most[2]) / 2) - (if on_back then BEHIND + thick / 2 - (thing.closer or 0) else 0),
        height = bottom + (if on_back then 0 elseif tipped then wide / 2 else high_up / 2) - (if tipped then (least[2] + most[2]) / 2 else 0),
        pitch = if tipped then -90 else 0,
        key = key,
        top = bottom + tall,
        lift = (least[3] + most[3]) / 2,
        looks = 1, -- they do not stand still for long
        place_key = "gto_place:" .. key,
        log = function(text: string)
            local bone = string.match(text, "^bone (%d+ %(.*)")
            if bone ~= nil then
                bones[thing.model] = bone
            end
            for _, plain in EVERYDAY do
                if string.find(text, plain) ~= nil then
                    return
                end
            end
            if string.find(text, "giving up", 1, true) ~= nil and not refused[thing.model] then
                refused[thing.model] = true -- the game never makes some of them; another one is tried instead
                Wear.misfits[key] = true
            end
            local off = tonumber(string.match(text, "the pin is ([%d%.]+) cm"))
            if off ~= nil and off > MISFIT then
                Wear.misfits[key] = true
            elseif off ~= nil then
                if fitted[key] then
                    return -- once for each prop is enough
                end
                fitted[key] = true
            end
            Host.log(thing.model .. ": " .. text .. (if bones[thing.model] ~= nil then "; bone " .. bones[thing.model] else ""))
        end,
    }
    return fits[key]
end

local asked: { [string]: boolean } = {}

-- The first of these that this game has and that fits. Asks for its model, and is nil until that has loaded.
function Wear.first_fit(things: { Thing }, place: string): any?
    for _, thing in things do
        if Wear.in_game(thing) then
            if not asked[thing.model] then
                asked[thing.model] = true
                Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(thing.model))
            end
            local spec = Wear.fit(thing, place)
            if spec ~= nil or not refused[thing.model] then
                return spec
            end
        end
    end
    return nil
end

Events.on("unload", function()
    for model in asked do
        Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(model))
    end
    table.clear(asked)
end)

return Wear

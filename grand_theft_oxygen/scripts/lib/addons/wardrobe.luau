-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: what you have unlocked to wear, on you. It is put on while you stand still, because it can only be
-- lined up then, and it is out of the way in vehicles and cutscenes.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Settings = require("@/core/settings")
local Unlocks = require("@/core/joined")("unlocks")
local Wear = require("@/core/joined")("wear")

local PLACES = { "head", "body", "back" } -- where something counts as belonging, first one first
local NOTHING = "Nothing"
local LOOKS = 3 -- how often it measures before it settles; you can stand still longer than a zombie
local TRIES = 3 -- at lining it up
local TIDY = 4.0 -- seconds spent making sure it is gone
local LOOK_EVERY = 0.5

local LABELS = { head = "On your head", body = "Around your middle", back = "On your back" }
for _, place in PLACES do
    Settings.choice({ tab = "Unlocks", key = "wear_" .. place, label = LABELS[place], help = "Stand still for a few seconds and it goes on.", default = NOTHING, options = { NOTHING } })
end

type Worn = { prop: any, place: string, name: string, key: string, tries: number, off_at: number? }

local cfg = Settings.values
local by_name: { [string]: Unlocks.Unlock } = {}
local worn: { [string]: Worn } = {} -- by place
local leaving: { Worn } = {}
local gave_up: { [string]: string } = {} -- by place: what would not fit
local hidden = false
local next_look = 0.0

-- The place it is picked under. "Patient Zero's Can" goes around you, and what is on top comes with it.
local function main_place(unlock: Unlocks.Unlock): string?
    local wears = unlock.wears :: any
    if wears.body ~= nil then
        return "body"
    end
    return if wears.head ~= nil then "head" elseif wears.back ~= nil then "back" else nil
end

Unlocks.each(function(unlock, open)
    if unlock.wears == nil then
        return
    end
    local place = main_place(unlock)
    if place ~= nil then
        by_name[unlock.name] = unlock
        Settings.allow("wear_" .. place, unlock.name, open)
    end
end)

-- What goes on this place: what you picked for it, or else a part of something you picked for another.
local function wanted(place: string): Unlocks.Unlock?
    local own = by_name[cfg["wear_" .. place]]
    if own ~= nil then
        return own
    end
    for _, other in PLACES do
        local unlock = by_name[cfg["wear_" .. other]]
        if unlock ~= nil and (unlock.wears :: any)[place] ~= nil then
            return unlock
        end
    end
    return nil
end

local function take_off(place: string)
    local w = worn[place]
    if w ~= nil then
        worn[place] = nil
        w.off_at = Game.now
        table.insert(leaving, w)
    end
end

local function put_on(place: string, unlock: Unlocks.Unlock, tries: number)
    local fitted = Wear.first_fit((unlock.wears :: any)[place], place)
    if fitted == nil then
        return
    end
    local spec = table.clone(fitted)
    local key = place .. ":" .. spec.models[1]
    spec.looks = LOOKS
    spec.place_key = string.format("gto_yours:%s:%d", key, tries) -- a new try measures again
    Wear.misfits[key] = nil
    local made, prop = pcall(Host.new_worn_prop, spec)
    if not made then
        Host.problem("nothing for you to wear: " .. tostring(prop))
        gave_up[place] = unlock.name
        return
    end
    worn[place] = { prop = prop, place = place, name = unlock.name, key = key, tries = tries }
end

local function look()
    for _, place in PLACES do
        local unlock = wanted(place)
        local w = worn[place]
        Wear.yours[place] = unlock ~= nil
        if unlock == nil or gave_up[place] ~= unlock.name then
            gave_up[place] = nil :: any
        end
        if w ~= nil and (unlock == nil or unlock.name ~= w.name) then
            take_off(place)
        elseif w ~= nil and Wear.misfits[w.key] then
            take_off(place)
            if w.tries < TRIES then
                put_on(place, unlock :: Unlocks.Unlock, w.tries + 1)
            else
                gave_up[place] = w.name
                Host.log(w.name .. " would not line up, so it is off. Pick it again to try once more")
            end
        elseif w == nil and unlock ~= nil and gave_up[place] == nil then
            put_on(place, unlock, 1)
        end
    end
end

Events.on("tick", function(dt)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local here = Game.exists(player)
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
        if next(worn) ~= nil then
            hidden = not here or Game.in_vehicle(player) or Game.call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") == true
        end
    end
    for _, w in worn do
        local fine, problem = Host.update_worn_prop(w.prop, dt, here and not hidden, if here then player else Game.NOBODY)
        if not fine then
            Host.problem(w.name .. " broke, so it is off: " .. tostring(problem))
            gave_up[w.place] = w.name
            worn[w.place] = nil
        end
    end
    for i = #leaving, 1, -1 do
        local w = leaving[i]
        Host.update_worn_prop(w.prop, dt, false, Game.NOBODY)
        if Game.now >= w.off_at :: number + TIDY then
            table.remove(leaving, i)
        end
    end
end)

Events.on("unload", function()
    for _, w in worn do
        w.prop:remove("unload")
    end
    for _, w in leaving do
        w.prop:remove("unload")
    end
    table.clear(worn)
    table.clear(leaving)
end)

return true

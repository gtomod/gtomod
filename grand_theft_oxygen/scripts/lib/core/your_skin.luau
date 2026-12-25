-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Real dead skin for you, when you are the zombie. The characters setup makes two people on the player's own PC who have
-- Lucia's and Jason's head, rotten. This puts their face, arms, legs and eyes on you. Your clothes and hair stay.
--
-- What you wore is copied and loaded first, and stays loaded until all of it is back on. That happens when the mode ends,
-- when you get up after dying, when you switch it off, and when the mod unloads. If the game refuses, it is tried again
-- later. What you wore is also written down, and the note stays: after a crash, or should a save ever have kept the skin,
-- you are found wearing it while you are not the zombie, and it comes off.
--
-- One step a frame at most.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Skins = require("@/core/skins")
local Zombies = require("@/core/zombies")

type Who = { name: string, model: string, copy: string }
type Own = {
    ped: string,
    who: Who,
    ids: { string }, -- what you wore
    skin: { [string]: boolean }, -- the things that are ours
    coll: number, -- the copy of what you wore
    look: string?,
    stage: string, -- "loading yours", "loading skin", "putting on", "on", "take off" or "taking off"
    at: number, -- when that began, or when to look
    tries: number,
    waits: number?, -- since when the copy of what you wore is not there
    new: number?, -- the copy with the dead skin, while that loads
    new_look: string?,
}

local WHO: { Who } = {
    { name = "Lucia", model = "player_story000_00", copy = "gto_skin_rot_bright_lucia" },
    { name = "Jason", model = "player_story000_01", copy = "gto_skin_rot_bright_jason" },
}
local FACE = "face"
local PLACES = { FACE, "hands", "legs", "eyes" }
local KEPT = "your_skin_" -- and the name: what you wore, while the skin is on
local LOADS = 15.0 -- seconds
local LOOK_AFTER = 1.5 -- seconds from a change to the look at what came of it
local TRIES = 3
local EVERY = 0.5
local LEFT_AFTER = 5.0 -- seconds in the game before a skin that was left on is looked for
local LEFT_EVERY = 5.0
local REFUSED_WAIT = 30.0 -- seconds, and longer each time the game refuses to take it off
local REFUSED_LOGGED = 5
local STILL_EVERY = 3.0 -- seconds between looks whether it is still on
local ENOUGH = 0.9 -- of what you wore before has to be back on you first
local AGAIN = 10 -- times a game that it goes on again when the game has taken it off

Settings.switch({ tab = "Your zombie", key = "you_real_skin", label = "Real dead skin", help = "Lucia and Jason look like a Gruesome runner. Needs the characters setup. It comes off when you stop.", default = true })

local cfg = Rules.values
local own: Own? = nil
local rests: { [string]: number } = {} -- by name: the copy you last got back. Things may stay on only while it is loaded
local given_up = false -- until the next game
local agains = 0 -- in this game
local wore, before = 0, "" -- how many things you wore the last time, and what you wore at the last look
local next_try = 0.0
local next_left = LEFT_AFTER
local refused = 0 -- times in a row that it would not come off

local YourSkin = {}

-- Whether you have it on, so that you need no mist.
function YourSkin.on(): boolean
    return own ~= nil and own.stage == "on"
end

local function who_is(ped: string): Who?
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    for _, who in WHO do
        if model ~= nil and model == Host.model_hash(who.model) then
            return who
        end
    end
    return nil
end

local function ids_of(items: { any }): { string }
    local out = {}
    for _, item in items do
        table.insert(out, item.id)
    end
    return out
end

local function without(ids: { string }, others: { string }): { string }
    local out = {}
    for _, id in ids do
        if table.find(others, id) == nil then
            table.insert(out, id)
        end
    end
    return out
end

local function load(collection: number): boolean
    return Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) == true
end

local function look_of(collection: number, look: string?): (string?, boolean)
    if not Game.valid(look) then
        look = Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", collection)
    end
    return look, Game.valid(look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", look) == true
end

local function put_on(ped: string, look: string?)
    Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, look, false)
end

local function wanted(o: Own?): boolean
    local you = Zombies.you
    if not cfg.you_real_skin or you == nil or not Game.exists(you.ped) or Game.dead(you.ped) then
        return false
    end
    return o == nil or o.ped == you.ped
end

-- You have your own look back. The note stays, for a save that kept the skin.
local function settle(name: string)
    local kept = Host.load(KEPT .. name)
    if type(kept) == "table" and not kept.done then
        kept = table.clone(kept)
        kept.done = true
        Host.save(KEPT .. name, kept)
    end
end

-- For when nothing was changed on you.
local function forget(why: string)
    local o = own :: Own
    if o.new ~= nil then
        Skins.release(o.new)
    end
    Skins.release(o.coll)
    settle(o.who.name)
    own = nil
    given_up = true
    Host.log("your skin: not on, because " .. why)
end

local function begin(ped: string)
    local who = who_is(ped)
    if who == nil then
        given_up = true
        Host.log("your skin: you are not Lucia or Jason, so you get the mist")
        return
    end
    local state, theirs = Skins.someone(who.copy, ped)
    if state == "none" then
        given_up = true
        Host.log(string.format("your skin: there is no %s, so you get the mist", who.copy))
    end
    if state ~= "ready" or Game.in_vehicle(ped) then
        return
    end
    local yours = Skins.wears(ped)
    if agains > 0 then -- the game may still be dressing you, and what is written down now is what you get back
        local now = table.concat(ids_of(yours), " ")
        local same = now == before
        before = now
        if not same or #yours < wore * ENOUGH then
            return
        end
    end
    local skin = {}
    for _, place in PLACES do
        for _, item in Skins.at_place(theirs, place) do
            skin[item.id] = true
        end
    end
    local on_already = false
    for _, item in yours do
        on_already = on_already or skin[item.id] == true
    end
    local collection = if not on_already and #Skins.at_place(yours, FACE) > 0 and #Skins.at_place(theirs, FACE) > 0 then Skins.copy_of(ped) else nil
    if collection == nil or not load(collection) then
        if collection ~= nil then
            Skins.release(collection)
        end
        given_up = true
        Host.log("your skin: not on, because " .. (if on_already then "you wear it already" else "what you wear can't be copied"))
        return
    end
    local ids, list, bare = ids_of(yours), {}, {}
    for _, place in PLACES do
        for _, id in if #Skins.at_place(theirs, place) > 0 then ids_of(Skins.at_place(yours, place)) else {} do
            table.insert(bare, id)
        end
    end
    for id in skin do
        table.insert(list, id)
    end
    own = { ped = ped, who = who, ids = ids, skin = skin, coll = collection, look = nil, stage = "loading yours", at = Game.now, tries = 0 }
    if Host.save(KEPT .. who.name, { before = ids, skin = list, bare = bare, face = ids_of(Skins.at_place(theirs, FACE)) }) == false then
        forget("what you wear could not be written down")
    end
end

-- What you wear, with the dead face, arms, legs and eyes in place of yours.
local function mix(o: Own)
    local collection = Skins.copy_of(o.ped)
    if collection == nil then
        forget("what you wear could not be copied")
        return
    end
    local yours = Skins.wears(o.ped)
    local _, theirs = Skins.someone(o.who.copy, o.ped)
    local face, words, gone = false, {}, {}
    for _, place in PLACES do
        local put = 0
        for _, item in Skins.at_place(theirs, place) do
            put += if Skins.insert(collection, item.id) then 1 else 0
        end
        for _, item in if put > 0 then Skins.at_place(yours, place) else {} do
            Skins.take_out(collection, item.id)
            table.insert(gone, item.id)
        end
        face = face or (place == FACE and put > 0)
        table.insert(words, string.format("%s %d", place, put))
    end
    o.new = collection
    -- The game can throw out clothes that do not go with the new arms.
    for _, id in without(without(ids_of(yours), gone), Skins.things_in(collection)) do
        table.insert(words, id .. (if Skins.insert(collection, id) then " put back" else " fell off"))
    end
    Host.log("your skin: " .. table.concat(words, ", "))
    if not face or not load(collection) then
        forget("the game would not take it")
        return
    end
    o.stage, o.at = "loading skin", Game.now
end

local function wears_it(o: Own, ids: { string }): boolean
    for _, id in ids do
        if o.skin[id] then
            return true
        end
    end
    return false
end

local function all_back(o: Own, words: string)
    if rests[o.who.name] ~= nil then
        Skins.release(rests[o.who.name])
    end
    rests[o.who.name] = o.coll
    settle(o.who.name)
    own = nil
    refused = 0
    Host.log("your skin: " .. words)
end

-- It would not come off for now. The note stays as it is, so that look_for_left goes on from here with a fresh copy, also
-- after a restart.
local function later(o: Own, wait: number, words: string)
    Skins.release(o.coll)
    own = nil
    refused += 1
    next_left = Game.now + wait
    if refused <= REFUSED_LOGGED then
        Host.log("your skin: " .. words)
    end
end

-- Whose body to put it back on: yours, or the new one you got.
local function body(o: Own): string?
    if Game.exists(o.ped) then
        return o.ped
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) and who_is(player) == o.who then
        o.ped = player
        return player
    end
    return nil
end

local function take_off(o: Own)
    o.at = Game.now + EVERY
    local ped = body(o)
    if ped == nil or Game.dead(ped) then
        return -- until you are up again
    end
    local ids = ids_of(Skins.wears(ped))
    if #ids == 0 then
        return
    elseif not wears_it(o, ids) and #without(o.ids, ids) == 0 then
        all_back(o, "off, and all " .. #o.ids .. " things are back")
        return
    elseif not wears_it(o, ids) and o.tries == 0 then
        all_back(o, "the game had dressed you anew, so nothing to take off")
        return
    elseif o.tries >= TRIES and wears_it(o, ids) then
        later(o, REFUSED_WAIT * math.min(refused + 1, 10), "it did not come off, trying again later")
        return
    elseif o.tries >= TRIES then
        all_back(o, string.format("%d of %d things did not come back: %s", #without(o.ids, ids), #o.ids, table.concat(without(o.ids, ids), " ")))
        return
    end
    local loaded
    o.look, loaded = look_of(o.coll, o.look)
    if loaded then
        o.tries, o.waits = o.tries + 1, nil
        put_on(ped, o.look)
        o.at = Game.now + LOOK_AFTER
    elseif Game.now - (o.waits or Game.now) > LOADS then
        later(o, EVERY, "the copy of what you wore is gone, so a new one is made") -- loading a save throws it out
    else
        o.waits = o.waits or Game.now
    end
end

local function go_on(o: Own)
    local want = wanted(o)
    if o.stage == "loading yours" then
        local loaded
        o.look, loaded = look_of(o.coll, o.look)
        if not want then
            forget("you stopped before it was ready")
        elseif loaded then
            mix(o)
        elseif Game.now - o.at > LOADS then
            forget("what you wear did not load in time")
        end
    elseif o.stage == "loading skin" then
        local loaded
        o.new_look, loaded = look_of(o.new :: number, o.new_look)
        if not want or Game.in_vehicle(o.ped) then
            forget("you stopped before it was ready")
        elseif loaded then
            put_on(o.ped, o.new_look)
            Skins.release(o.new :: number)
            o.new = nil
            o.stage, o.at = "putting on", Game.now + LOOK_AFTER
        elseif Game.now - o.at > LOADS then
            forget("it did not load in time")
        end
    elseif o.stage == "putting on" and want then
        if Game.now >= o.at then
            local ids, now, lost = ids_of(Skins.wears(o.ped)), 0, 0
            for _, id in ids do
                now += if o.skin[id] then 1 else 0
            end
            lost = #o.ids - (#ids - now)
            o.stage = if now > 0 then "on" else "take off"
            given_up = given_up or now == 0
            Host.log(string.format("your skin: %s, %d of its things, %d of your %d gone for it", if now > 0 then "on" else "it did not go on", now, lost, #o.ids))
        end
    elseif o.stage == "on" or o.stage == "putting on" then
        if not want then
            o.stage, o.at, o.tries = "take off", 0, 0
        elseif o.stage == "on" and Game.now >= o.at then
            o.at = Game.now + STILL_EVERY
            local ids = ids_of(Skins.wears(o.ped))
            if #ids > 0 and not wears_it(o, ids) then
                agains += 1
                wore, before = #o.ids, ""
                given_up = given_up or agains > AGAIN
                all_back(o, "the game had taken it off after a while, so " .. (if given_up then "it stays off" else "it goes on again"))
            end
        end
    elseif Game.now >= o.at then
        take_off(o)
    end
end

-- You are not the zombie now. The mod may have stopped with the skin on you, or a save may have kept it.
local function look_for_left(player: string)
    local who = who_is(player)
    local kept = if who ~= nil then Host.load(KEPT .. who.name) else nil
    if who == nil or type(kept) ~= "table" or type(kept.before) ~= "table" or type(kept.skin) ~= "table" then
        return
    end
    local skin, now, ids = {}, ids_of(Skins.wears(player)), kept.before
    if #now == 0 then
        return
    end
    for _, id in kept.skin do
        skin[id] = true
    end
    if kept.done then
        -- That was some time ago. Your clothes may have changed since, so only the bare parts come from the note.
        if type(kept.bare) ~= "table" or type(kept.face) ~= "table" or #kept.bare == 0 or #without(kept.face, now) == #kept.face then
            return
        end
        ids = table.clone(kept.bare)
        for _, id in without(now, kept.skin) do
            if table.find(ids, id) == nil then
                table.insert(ids, id)
            end
        end
    end
    local o: Own = { ped = player, who = who, ids = ids, skin = skin, coll = 0, look = nil, stage = "take off", at = 0, tries = 0 }
    if not wears_it(o, now) then
        settle(who.name)
        return
    end
    if refused < REFUSED_LOGGED then
        Host.log("your skin: it was left on, so it comes off now")
    end
    local collection = Skins.copy_of(player)
    if collection == nil then
        return
    end
    for _, id in Skins.things_in(collection) do
        if table.find(o.ids, id) == nil then
            Skins.take_out(collection, id)
        end
    end
    for _, id in without(o.ids, Skins.things_in(collection)) do
        Skins.insert(collection, id)
    end
    if load(collection) then
        o.coll = collection
        own = o
    else
        Skins.release(collection)
    end
end

Events.on("tick", function()
    if own ~= nil then
        go_on(own)
    elseif Game.now >= next_try then
        next_try = Game.now + EVERY
        if wanted(nil) then
            if not given_up then
                begin((Zombies.you :: any).ped)
            end
        elseif Game.now >= next_left then
            next_left = Game.now + LEFT_EVERY
            local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
            if Game.exists(player) and not Game.dead(player) then
                look_for_left(player)
            end
        end
    end
end)

Events.on("ended", function()
    given_up, agains = false, 0
end)

Events.on("unload", function()
    local o = own
    own = nil
    if o == nil or o.stage == "loading yours" or o.stage == "loading skin" then
        if o ~= nil then
            settle(o.who.name)
        end
        return
    end
    -- No time to look what came of it, so the note stays: the next start checks. The copy stays loaded for the same reason.
    if Game.exists(o.ped) and not Game.dead(o.ped) and Game.valid(o.look) then
        put_on(o.ped, o.look)
    end
end)

return YourSkin

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Real colored skin for ordinary zombies, and rotten skin for the gruesome ones. The game cannot paint a person, but the characters setup makes people
-- with colored skin on the player's own PC. This takes the face, hands and legs of one of those and puts them on
-- the zombie, which keeps its own clothes and hair. addons/sick_skin.luau makes a glow for whoever this
-- cannot help: players without the setup, and a zombie the game refuses to change.
--
-- One step a frame at most, and one zombie at a time.

local Colors = require("@/core/colors")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Zombies = require("@/core/zombies")

-- What is swapped: the slots of an outfit, in the numbers the game uses. Hands and legs have no name that it knows.
-- "head" would be wrong for the face: the eyes and one more piece answer to that too.
local FACE = "face"
local EYES = "eyes"
local PLACES = { FACE, "hands", "legs", EYES }
local BARE = "other skin" -- in case the numbers for hands and legs get no answer: skin that is no part of a head
local HEADS_OWN = { "head", "eyes", "hair", "teeth" }
local SLOTS: { [string]: number } = { [FACE] = Host.hash("heads"), hands = 0x3817131D, legs = 0x44925BFD, [EYES] = Host.hash("eyes") }
local NO_ITEM = "0x0000000000000000"
local MOST_ITEMS = 64
local ROTTEN = "rot"
local AWAY = { 18.0, 32.0, 50.0 } -- metres from you, where the one to copy waits unseen; further off when you are indoors
local STREET_WITHIN = 90.0
local DRESSES = 2.0 -- seconds before its clothes can be read
local LOOK_AGAIN = 1.0
local SHOW_AFTER = 5.0 -- seconds; the game may not dress someone who cannot be seen
local NOT_COMING = 9.0
local LOADS = 15.0 -- seconds a new look gets to load
local CHECK_AFTER = 1.0
local OWN_LOADS = 2.0 -- seconds its own outfit gets for that at most
local FAR = 60.0 -- metres; nobody sees it from further off
local SEARCH_EVERY = 0.25
local GIVE_UP = 3 -- zombies in a row that would not change
local REFUSED_MOST, REFUSED_WAITS = 3, 4.0 -- how often one is tried, and the seconds in between

Settings.switch({ tab = "Colors", key = "real_skin", label = "Color their skin", help = "Needs the characters setup. Without it they glow in their color. Also for the Gruesome look.", default = true })

Settings.number({ tab = "Testing", key = "outfits_kept", label = "Outfits of the dead kept loaded", help = "For finding out what slows the game down. 60 is as in 92d.", unit = "", default = 12, min = 0, max = 60, step = 1, presets = { 0, 12, 60 } })

Settings.switch({ tab = "Colors", key = "dead_eyes", label = "Gruesome eyes too", help = "Clouded for those who walk, red for runners.", default = true })

Settings.switch({ tab = "Colors", key = "worn_clothes", label = "Gruesome torn clothes", help = "Cops keep their uniform.", default = true })

type Item = { id: string, tags: { [string]: boolean } }
type Source = {
    state: string, -- "coming", "dressing", "ready" or "none"
    ped: string?,
    since: number,
    look_at: number,
    seen: boolean,
    items: { Item },
    spare: { [string]: { string } }, -- its own hair and shoes, by kind
    held: string?, -- what keeps its clothes loaded
}
type Job = { z: any, ped: string, name: string, collection: number, look: string?, since: number, repair: number, must: { string }? }
type Check = { z: any, ped: string, name: string, item: string, at: number, wants: { string }, must: { string }, repair: number }

-- Clothes, by the names of their slots. The game answers to these words.
local KINDS = {
    top = { "tshirts", "shirts", "tanktops", "sweatshirts", "hoodies", "jackets", "basetops", "gilets", "vests", "vest" },
    dress = { "dress", "fullbody" },
    bottom = { "pants", "shorts", "skirts", "basebottoms" },
    shoes = { "shoes", "boots" },
    hair = { "hair" },
}
local SMALL_PIECE = "0x44E21C90" -- ids that start with this can be anything; all others seen so far were clothes

local cfg = Rules.values
local spawner = Host.new_spawner()
local sources: { [string]: Source } = {}
local tags: { [string]: { [string]: boolean } } = {}
local kinds: { [string]: string } = {} -- top, bottom, dress, shoes or hair, for the things that are known
local rags = 0
local done: { [any]: { ped: string, name: string, fine: boolean?, again: number? } } = {} -- `fine` is nil until it was checked
local refused: { [any]: number } = {} -- how often the game would not take a skin's things for this one, which can pass
local holding: { [string]: { request: string?, since: number } } = {} -- by body: what keeps its own outfit loaded
local job: Job? = nil
local check: Check? = nil
local failed = 0 -- in a row
local gave_up = false
local next_search = 0.0
local told_missing = false
local told_no_spot = false

local Skins = {}

function Skins.wanted(z: any): boolean
    return (z.gruesome and not (z.evolved and cfg.sculpted_runners)) or z.color ~= nil
end

-- Outfits -----------------------------------------------------------------------------------------

local function release(collection: number)
    Game.call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", collection)
end

-- The game does not say what an item is for. So it goes in a collection of its own, and whether the game takes it
-- out again as a face tells.
local function answers_to(item: string, tag: string | number): boolean
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection == nil then
        return false
    end
    local taken = Game.call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", collection, item) == true
        and Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", collection, if type(tag) == "string" then Host.hash(tag) else tag) == true
    release(collection)
    return taken
end

local function tags_of(item: string): { [string]: boolean }
    if tags[item] ~= nil then
        return tags[item]
    end
    local out = {}
    for _, place in PLACES do
        out[place] = answers_to(item, SLOTS[place])
    end
    if not (out[FACE] or out.hands or out.legs) and answers_to(item, "skin") then
        out[BARE] = true
        for _, tag in HEADS_OWN do
            out[BARE] = out[BARE] and not answers_to(item, tag)
        end
    end
    tags[item] = out
    return out
end

local function worn_things(collection: number): { string }
    local ids = {}
    for i = 0, MOST_ITEMS - 1 do
        local id = Game.call("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", collection, i)
        if type(id) ~= "string" or id == NO_ITEM then
            break
        end
        table.insert(ids, id)
    end
    return ids
end

local function is_woman(ped: string): boolean
    return Game.call("PED::IS_PED_MALE", "h->b", ped) ~= true
end

local function worn_ids(ped: string): { string }
    local ids = {}
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection == nil then
        return ids
    end
    if Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) == true then
        ids = worn_things(collection)
    end
    release(collection)
    return ids
end

local function wears(ped: string): { Item }
    local items = {}
    for _, id in worn_ids(ped) do
        table.insert(items, { id = id, tags = tags_of(id) })
    end
    return items
end

-- Finds out which things in a collection are clothes, and empties it of those.
local function sort_out(collection: number, ids: { string })
    local left = ids
    for kind, words in KINDS do
        for _, word in words do
            if Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", collection, Host.hash(word)) == true then
                local now = worn_things(collection)
                for _, id in left do
                    if table.find(now, id) == nil then
                        kinds[id] = kind
                    end
                end
                left = now
            end
        end
    end
end

local function learn_clothes(ped: string): { string }
    local ids = {}
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection ~= nil then
        if Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) == true then
            ids = worn_things(collection)
            sort_out(collection, ids)
        end
        release(collection)
    end
    return ids
end

local function of_kind(ids: { string }, kind: string): { string }
    local out = {}
    for _, id in ids do
        if kinds[id] == kind then
            table.insert(out, id)
        end
    end
    return out
end

-- Whether anyone would see that this is missing.
local function is_clothing(id: string): boolean
    return kinds[id] ~= nil or string.sub(id, 1, #SMALL_PIECE) ~= SMALL_PIECE
end

local function insert(collection: number, id: string): boolean
    return Game.call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "i32,u64->b", collection, id) == true
end

local function take_out(collection: number, id: string)
    Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEM", "i32,u32->b", collection, tonumber(string.sub(id, 11), 16))
end

local function at_place(items: { Item }, place: string): { Item }
    local out = {}
    for _, item in items do
        if item.tags[place] then
            table.insert(out, item)
        end
    end
    return out
end

-- Takes out the clothes that answer to none of these words, and says what they were. Small pieces that answer to none stay,
-- and it says how many: nobody knows what they are, and without them a person doesn't get dressed any more.
local function keep_only(collection: number, words: { string | number }): ({ string }, number)
    local others = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if others == nil then
        return {}, 0
    end
    for _, id in worn_things(collection) do
        insert(others, id)
    end
    for _, word in words do
        Game.call("MISC::_REMOVE_OUTFIT_COLLECTION_ITEMS_WITH_TAG", "i32,u32->b", others, if type(word) == "string" then Host.hash(word) else word)
    end
    local out, stay = {}, 0
    for _, id in worn_things(others) do
        if string.sub(id, 1, #SMALL_PIECE) == SMALL_PIECE then
            stay += 1
        else
            table.insert(out, id)
            take_out(collection, id)
        end
    end
    release(others)
    return out, stay
end

local function copy_of(ped: string): number?
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection ~= nil and Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) ~= true then
        release(collection)
        return nil
    end
    return collection
end

-- The people to copy ------------------------------------------------------------------------------

local function name_for(z: any, ped: string): string
    local rotten = z.gruesome
    -- Rotten skin comes in two kinds under these names: pale and dry for those who walk, and bloody for runners.
    local strength = if rotten then (if z.evolved then "bright" else "subtle") elseif Colors.is_bright() then "bright" else "subtle"
    local sex = if is_woman(ped) then "woman" else "man"
    return string.format("gto_skin_%s_%s_%s", if rotten then ROTTEN else string.lower(z.color.name), strength, sex)
end

-- The torn clothes this one should wear, if any: "a" and "b" for those who walk, "c" for runners.
-- Officers keep their uniform. By now they are zombies to the game, so only `z.officer` still tells.
local function rags_for(z: any, ped: string): string?
    if not z.gruesome or not cfg.worn_clothes or z.officer then
        return nil
    end
    local sex = if is_woman(ped) then "woman" else "man"
    if z.evolved then
        return "gto_skin_worn_c_" .. sex
    end
    if z.rags == nil then
        rags += 1
        z.rags = if rags % 2 == 1 then "a" else "b"
    end
    return "gto_skin_worn_" .. z.rags .. "_" .. sex
end

local function is_rags(name: string): boolean
    return string.find(name, "_worn_", 1, true) ~= nil
end

local function no_use(name: string, s: Source, why: string)
    s.state = "none"
    if s.ped ~= nil then
        Game.delete_ped(s.ped)
        s.ped = nil
    end
    Host.log(string.format("skin: no %s, because %s. They do without", name, why))
end

local function fetch(name: string, player: string)
    local s: Source = { state = "coming", ped = nil, since = Game.now, look_at = 0, seen = false, items = {}, spare = {}, held = nil }
    sources[name] = s
    if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(name)) ~= true then
        s.state = "none"
        if is_rags(name) then
            Host.log(string.format("skin: the game has no %s. They keep their own clothes", name))
        elseif not told_missing then
            told_missing = true
            Host.log(string.format("skin: the game has no %s, so the characters setup with the skin colors is missing or older. They do without", name))
        end
        return
    end
    local x, y, z = nil, 0.0, 0.0
    for _, away in AWAY do
        if x == nil then
            x, y, z = Spots.near(player, away, true)
        end
    end
    if x == nil then
        local px, py, pz = Game.position(player)
        if px ~= nil then
            x, y, z = Spots.street(px, py, pz, STREET_WITHIN)
        end
    end
    if x == nil then
        sources[name] = nil -- nowhere to put it now
        if not told_no_spot then
            told_no_spot = true
            Host.log("skin: no place nearby for the one to copy, so they do without for now")
        end
        return
    end
    Host.log("skin: getting " .. name)
    spawner:spawn_async({ model = name, x = x, y = y, z = z, behavior = "none", timeout_ms = 10000 }, function(ped: string?, problem: string?)
        if ped == nil then
            no_use(name, s, "it did not come: " .. tostring(problem))
            return
        end
        spawner:untrack(ped)
        if sources[name] ~= s then -- the game was over before it came
            Game.delete_ped(ped)
            return
        end
        Game.make_nobody(ped) -- zombies leave it alone
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
        Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
        s.ped, s.state, s.since, s.look_at = ped, "dressing", Game.now, Game.now + DRESSES
    end)
end

-- Reads its clothes once it has them, keeps them loaded, and sends it away.
local function learn(name: string, s: Source)
    local ped = s.ped :: string
    if not Game.exists(ped) then
        s.ped = nil
        no_use(name, s, "it was gone too soon")
        return
    end
    s.look_at = Game.now + LOOK_AGAIN
    local ready, late = false, Game.now - s.since > NOT_COMING
    local what = ""
    if is_rags(name) then
        local ids = learn_clothes(ped)
        s.items = {}
        for _, kind in { "top", "bottom" } do
            for _, id in of_kind(ids, kind) do
                table.insert(s.items, { id = id, tags = {} })
            end
        end
        ready = #of_kind(ids, "top") > 0 and #of_kind(ids, "bottom") > 0
        what = string.format("%d of its %d things are for others", #s.items, #ids)
        if late and not ready then
            no_use(name, s, "its clothes are not known")
            return
        end
    else
        s.items = wears(ped)
    end
    local face, bare = #at_place(s.items, FACE) > 0, #at_place(s.items, BARE)
    local all = face and ((#at_place(s.items, "hands") > 0 and #at_place(s.items, "legs") > 0) or bare > 1)
    if ready then
        -- clothes need no more than that
    elseif not all and not (face and late) then
        if late then
            no_use(name, s, string.format("none of the %d things it wears is a face", #s.items))
        elseif Game.now - s.since > SHOW_AFTER and not s.seen then
            s.seen = true
            Game.call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
        end
        return
    end
    if not is_rags(name) then
        local ids = learn_clothes(ped)
        s.spare = { hair = of_kind(ids, "hair"), shoes = of_kind(ids, "shoes") }
    end
    local outfit = Game.call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", ped)
    local held = if outfit ~= nil then Game.call("VISE::_REQUEST_MODEL_OUTFIT", "u64,u32->h", Host.model_hash(name), outfit) else nil
    s.state = "ready"
    if Game.valid(held) then
        s.held = held -- it can go once that has loaded, see send_away. Until then its skin would be unloaded
    end
    if not ready then
        what = string.format("%d things (%d face, %d hands, %d legs, %d other skin)", #s.items, #at_place(s.items, FACE), #at_place(s.items, "hands"), #at_place(s.items, "legs"), bare)
    end
    Host.log(string.format("skin: %s is ready, %s", name, what))
end

-- For core/your_skin.luau: the things of somebody of this name, fetched unseen and kept loaded. The word says how far it is:
-- "ready", "none" (there is no such person), or "wait". Only one at a time is fetched, so ask again later.
function Skins.someone(name: string, player: string): (string, { Item })
    local s = sources[name]
    if s == nil then
        for _, other in sources do
            if other.state == "coming" or other.state == "dressing" then
                return "wait", {}
            end
        end
        fetch(name, player)
        return "wait", {}
    end
    return if s.state == "ready" or s.state == "none" then s.state else "wait", s.items
end

Skins.wears, Skins.at_place, Skins.copy_of, Skins.release = wears, at_place, copy_of, release
Skins.keep_only, Skins.worn_things, Skins.worn_ids = keep_only, worn_things, worn_ids
Skins.insert, Skins.take_out, Skins.things_in = insert, take_out, worn_things

local function send_away(s: Source)
    if s.state == "ready" and s.ped ~= nil and s.held ~= nil and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", s.held) == true then
        Game.delete_ped(s.ped)
        s.ped = nil
    end
end

-- Loading a save throws out what we keep loaded, and then none of it can be put on anybody.
local function thrown_out(s: Source): boolean
    return s.state == "ready" and s.ped == nil and s.held ~= nil and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", s.held) ~= true
end

-- The change --------------------------------------------------------------------------------------

local function missed(z: any, ped: string, name: string, why: string)
    done[z] = { ped = ped, name = name, fine = false }
    failed += 1
    Host.log(string.format("skin: could not give one %s: %s. It does without", name, why))
    if failed >= GIVE_UP and not gave_up then
        gave_up = true
        Host.log(string.format("skin: that was %d in a row, so no more tries until the next game", failed))
    end
end

-- Puts a face, hands and so on in a collection, in place of the ones that are there. False if there was nothing to put.
local function swap(collection: number, old: { Item }, new: { Item }): boolean
    local put = {}
    for _, item in new do
        if insert(collection, item.id) then
            put[item.id] = true
        end
    end
    if next(put) == nil then -- never take a face off without another to put on
        return false
    end
    for _, item in old do
        if not put[item.id] then
            take_out(collection, item.id)
        end
    end
    return true
end

-- What somebody wears is thrown out of memory once nobody wears it, and then it cannot go on again. So each keeps the
-- outfit it came with loaded for as long as it is a zombie.
local function hold(ped: string)
    if holding[ped] ~= nil then
        return
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    local outfit = Game.call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", ped)
    local request = if model ~= nil and outfit ~= nil then Game.call("VISE::_REQUEST_MODEL_OUTFIT", "u64,u32->h", model, outfit) else nil
    holding[ped] = { request = if Game.valid(request) then request else nil, since = Game.now }
end

local function is_loaded(ped: string): boolean
    local own = holding[ped]
    return own ~= nil and own.request ~= nil and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", own.request) == true
end

-- Outfits of those who are zombies no longer. Their bodies may lie about for a long time and still wear them, and
-- whether a body is still there can't be asked safely. So the last ones stay: the game keeps those outfits in memory.
local WAITS = 10.0 -- seconds before a change that was broken off is thrown out
local kept: { string } = {}
local broken_off: { { collection: number, at: number } } = {}

local function keep(ped: string)
    local own = holding[ped]
    if own ~= nil and own.request ~= nil then
        table.insert(kept, own.request)
    end
    holding[ped] = nil
end

-- One a frame at most.
local function throw_out()
    if #kept > cfg.outfits_kept then
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", table.remove(kept, 1))
    elseif broken_off[1] ~= nil and Game.now - broken_off[1].at >= WAITS then
        release((table.remove(broken_off, 1) :: any).collection)
    end
end

-- For addons/strain.luau. Returns how many there were.
function Skins.let_go_of_kept(): number
    local many = #kept
    for _, request in kept do
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", request)
    end
    table.clear(kept)
    return many
end

local function let_go(ped: string)
    local own = holding[ped]
    if own ~= nil and own.request ~= nil then
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", own.request)
    end
    holding[ped] = nil
end

local function start(z: any, ped: string, name: string, source: Source, torn: Source?)
    local before = wears(ped)
    local own = learn_clothes(ped)
    local collection = Game.call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if collection == nil then
        missed(z, ped, name, "no room for a new look")
        return
    end
    if Game.call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, collection) ~= true then
        release(collection)
        missed(z, ped, name, "what it wears could not be copied")
        return
    end
    local swapped, face = {}, false
    local places = { FACE, "hands", "legs", BARE }
    if z.gruesome and cfg.dead_eyes then
        table.insert(places, EYES)
    end
    for _, place in places do
        local old, new = at_place(before, place), at_place(source.items, place)
        local put = #old > 0 and (place ~= BARE or #old == #new) and swap(collection, old, new)
        face = face or (put and place == FACE)
        table.insert(swapped, string.format("%s %d of %d for %d", place, if put then #new else 0, #new, #old))
    end
    local tops, bottoms, dresses = of_kind(own, "top"), of_kind(own, "bottom"), of_kind(own, "dress")
    table.insert(swapped, string.format("wears top %d, bottom %d, dress %d, shoes %d, hair %d", #tops, #bottoms, #dresses, #of_kind(own, "shoes"), #of_kind(own, "hair")))
    if torn ~= nil and ((#tops > 0 and #bottoms > 0) or #dresses > 0) then
        local old = {}
        for _, list in { tops, bottoms, dresses } do
            for _, id in list do
                table.insert(old, { id = id, tags = {} })
            end
        end
        table.insert(swapped, if swap(collection, old, torn.items) then "torn clothes" else "no torn clothes")
    else
        -- The game can throw out a shirt that does not go with the new arms.
        local out = worn_things(collection)
        for _, item in before do
            local ours = false
            for _, place in places do
                ours = ours or item.tags[place]
            end
            if not ours and table.find(out, item.id) == nil then
                table.insert(swapped, string.format("%s fell off%s", item.id, if insert(collection, item.id) then " and is put back" else ""))
            end
        end
    end
    local words = table.concat(swapped, ", ")
    if not face then
        release(collection)
        refused[z] = (refused[z] or 0) + 1
        if refused[z] < REFUSED_MOST then
            done[z] = { ped = ped, name = name, fine = false, again = Game.now + REFUSED_WAITS }
            Host.log(string.format("skin: the game would not take %s yet: %s. Once more in %.0f s", name, words, REFUSED_WAITS))
            -- Now and then somebody comes without any clothes, and then nobody sees the body. The game puts its outfit on anew.
            if #tops + #bottoms + #dresses == 0 then
                local outfit = Game.call("PED::_GET_EQUIPPED_OUTFIT_FOR_PED", "h->u32", ped)
                if type(outfit) == "number" and outfit ~= 0 then
                    local taken = Game.call("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, outfit)
                    Host.log(string.format("skin: that one wears nothing, so its own outfit 0x%X is put on anew: %s", outfit, tostring(taken)))
                end
            end
            return
        end
        missed(z, ped, name, words)
        return
    end
    Host.log(string.format("skin: giving one %s: %s, own outfit %s", name, words, if is_loaded(ped) then "loaded" elseif holding[ped] ~= nil and holding[ped].request ~= nil then "not loaded" else "unknown"))
    if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) ~= true then
        release(collection)
        missed(z, ped, name, "the game would not load it")
        return
    end
    job = { z = z, ped = ped, name = name, collection = collection, look = nil, since = Game.now, repair = 0 }
end

local function drop_job()
    if job ~= nil then
        release(job.collection)
        job = nil
    end
end

local function can_change(z: any): boolean
    return Skins.wanted(z) and not z.headless and not z.own_body and not z.hidden and not Zombies.is_lying(z) and Game.exists(z.ped) and not Game.dead(z.ped)
end

local function go_on(j: Job)
    -- One who lost clothes gets them back even while down.
    local fine = if j.z.headless then false elseif j.repair > 0 then Game.exists(j.ped) and not Game.dead(j.ped) else can_change(j.z)
    if not fine or j.z.ped ~= j.ped then
        drop_job()
        return
    end
    j.look = j.look or Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", j.collection)
    if Game.valid(j.look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", j.look) == true then
        local wants = worn_things(j.collection)
        Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", j.ped, j.look, false)
        local must = j.must
        if must == nil then
            must = {}
            local skin = {}
            for _, item in sources[j.name].items do
                skin[item.id] = true
            end
            for _, id in wants do
                if not skin[id] and is_clothing(id) then
                    table.insert(must, id)
                end
            end
        end
        drop_job()
        done[j.z] = { ped = j.ped, name = j.name, fine = nil }
        check = { z = j.z, ped = j.ped, name = j.name, item = at_place(sources[j.name].items, FACE)[1].id, at = Game.now + CHECK_AFTER, wants = wants, must = must, repair = j.repair }
    elseif Game.now - j.since > LOADS then
        drop_job()
        missed(j.z, j.ped, j.name, "it did not load in time")
    end
end

-- Someone lost clothes when the skin went on. First those go on once more, on top of what is there. Hair and shoes that
-- are still missing then come from whoever the skin is from, whose things are loaded for sure. That is all: only ever add.
-- In the real game taking the skin off again, or putting a whole look back, cost people all their clothes and the head.
local ONCE_MORE, THEIRS = 1, 2

local function repair(c: Check, lost: { string }): boolean
    for step = c.repair + 1, THEIRS do
        local more = {}
        for _, id in lost do
            for _, one in if step == ONCE_MORE then { id } else sources[c.name].spare[kinds[id]] or {} do
                if table.find(more, one) == nil then
                    table.insert(more, one)
                end
            end
        end
        local collection = if #more > 0 then copy_of(c.ped) else nil
        if collection == nil then
            continue
        end
        for _, id in more do
            insert(collection, id)
        end
        if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) == true then
            Host.log("skin: " .. (if step == ONCE_MORE then "putting that on once more" else "hair or shoes that go with the new skin instead"))
            job = { z = c.z, ped = c.ped, name = c.name, collection = collection, look = nil, since = Game.now, repair = step, must = c.must }
            check = nil
            return true
        end
        release(collection)
    end
    return false
end

local function look_at(c: Check)
    if done[c.z] == nil or c.z.headless or c.z.ped ~= c.ped or not Game.exists(c.ped) then
        check = nil
        return
    end
    local on = worn_ids(c.ped)
    local lost, small = {}, 0
    -- What it had to begin with counts, not what was asked for last: the game can refuse a thing without a word.
    for _, id in c.must do
        local there = table.find(on, id) ~= nil
        for _, one in if c.repair == THEIRS then sources[c.name].spare[kinds[id]] or {} else {} do
            there = there or table.find(on, one) ~= nil
        end
        if not there then
            table.insert(lost, id)
        end
    end
    for _, id in c.wants do
        if not is_clothing(id) and table.find(on, id) == nil then
            small += 1
        end
    end
    local words = {}
    for _, id in lost do
        table.insert(words, string.format("%s (%s)", id, kinds[id] or "clothes"))
    end
    if #lost + small > 0 then
        Host.log(string.format("skin: a %s did not keep on: %s and %d small pieces", if is_woman(c.ped) then "woman" else "man", if #lost > 0 then table.concat(words, " ") else "no clothes", small))
        if #lost > 0 and repair(c, lost) then
            return
        end
    end
    check = nil
    if table.find(on, c.item) == nil then
        missed(c.z, c.ped, c.name, "it did not put it on")
        return
    end
    failed = 0
    done[c.z].fine = true
    Host.log("skin: one is now " .. c.name .. (if #lost > 0 then ", without " .. table.concat(words, " ") else ""))
end

-- The closest one that has the wrong skin for its color, and the skin it needs.
local function next_one(player: string): (any, string?, Source?)
    local px, py, pz = Game.position(player)
    if px == nil then
        return nil, nil, nil
    end
    local fetching = false -- one at a time
    for _, s in sources do
        fetching = fetching or s.state == "coming" or s.state == "dressing"
    end
    -- Before anyone evolves, so that a runner has its blood when it screams.
    if not fetching and Zombies.list[1] ~= nil and not cfg.sculpted_runners then
        for _, z in Zombies.list do
            if z.gruesome and not z.evolved and Game.exists(z.ped) then
                local name = string.gsub(name_for(z, z.ped), "subtle", "bright")
                if sources[name] ~= nil and rags_for(z, z.ped) ~= nil then
                    name = if is_woman(z.ped) then "gto_skin_worn_c_woman" else "gto_skin_worn_c_man"
                end
                if sources[name] == nil and done[z] ~= nil then
                    fetching = true
                    fetch(name, player)
                    break
                end
            end
        end
    end
    local best, best_name, best_torn, best_away = nil, nil, nil, FAR
    for _, z in Zombies.list do
        if not Skins.wanted(z) or z.own_body or Zombies.is_lying(z) or not Game.exists(z.ped) then
            continue
        end
        local x, y, height = Game.position(z.ped)
        local away = if x ~= nil then Game.distance(x, y, height, px, py, pz) else FAR
        if away >= best_away then
            continue
        end
        local name = name_for(z, z.ped)
        local had = done[z]
        if had ~= nil and had.ped == z.ped and had.name == name and (had.again == nil or Game.now < had.again) then
            continue
        end
        local source = sources[name]
        if source == nil then -- also for a hidden one, so that it is there when it shows itself
            if not fetching then
                fetching = true
                fetch(name, player)
            end
        elseif source.state == "ready" and can_change(z) then
            local torn_name = rags_for(z, z.ped)
            local torn = if torn_name ~= nil then sources[torn_name] else nil
            if torn_name == nil or (torn ~= nil and (torn.state == "ready" or torn.state == "none")) then
                best, best_name, best_away = z, name, away
                best_torn = if torn ~= nil and torn.state == "ready" then torn else nil
            elseif torn == nil and not fetching then
                fetching = true
                fetch(torn_name, player)
            end
        end
    end
    return best, best_name, best_torn
end

-- Whether this one has the skin of its color, so that it needs no glow.
function Skins.has(z: any): boolean
    local d = done[z]
    return cfg.real_skin and d ~= nil and d.ped == z.ped and d.fine == true
end

Events.on("tick", function(step)
    spawner:tick(step)
    throw_out()
    for name, s in sources do
        if s.state == "dressing" and Game.now >= s.look_at then
            learn(name, s)
            return
        end
        send_away(s)
        if thrown_out(s) then
            Host.log(string.format("skin: the game let go of %s, so it is fetched again when it is needed", name))
            if job ~= nil and job.name == name then
                drop_job()
            end
            if check ~= nil and check.name == name then
                check = nil
            end
            Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", s.held)
            sources[name] = nil
        end
    end
    if not cfg.real_skin or gave_up then
        drop_job()
        return
    end
    if job ~= nil then
        go_on(job)
    elseif check ~= nil then
        if Game.now >= check.at then
            look_at(check)
        end
    elseif #Zombies.list > 0 and Game.now >= next_search then
        next_search = Game.now + SEARCH_EVERY
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            local z, name, torn = next_one(player)
            if z ~= nil then
                hold(z.ped)
                local own = holding[z.ped]
                if own.request == nil or is_loaded(z.ped) or Game.now - own.since > OWN_LOADS then
                    start(z, z.ped, name :: string, sources[name :: string], torn)
                end
            end
        end
    end
end)

Events.on("body_gone", function(z)
    done[z], refused[z] = nil, nil
    if table.find(Zombies.list, z) == nil then
        keep(z.ped)
    end
end)

Events.on("ended", function()
    if job ~= nil then
        table.insert(broken_off, { collection = job.collection, at = Game.now })
        job = nil
    end
    check = nil
    failed, gave_up, told_missing, told_no_spot = 0, false, false, false
    table.clear(done)
    table.clear(refused)
    for ped in holding do
        keep(ped)
    end
    spawner:cleanup("delete")
    for name, s in sources do
        if s.ped ~= nil then
            Game.delete_ped(s.ped)
        end
        if s.held == nil then
            sources[name] = nil
        end
    end
end)

Events.on("unload", function()
    drop_job()
    check = nil
    for ped in holding do
        let_go(ped)
    end
    for _, request in kept do
        Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", request)
    end
    for _, waiting in broken_off do
        release(waiting.collection)
    end
    for _, s in sources do
        if s.ped ~= nil then
            Game.delete_ped(s.ped)
        end
        if s.held ~= nil then
            Game.call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", s.held)
        end
    end
    table.clear(sources)
    spawner:cleanup("delete")
end)

return Skins

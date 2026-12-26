-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: whoever turns gets something stuck on their head, and some get something on their back too, so
-- you can spot them in a crowd. All of it is already in the game. It is put on while they stand frozen,
-- because it can only be lined up on someone standing still.
--
-- One that evolves changes into its kind's costume, `wears` in kinds.luau, unless it gets a body of its own.
--
-- To add a prop, give it a line in PROPS. The first list goes with the Cartoony look, the second with
-- Base. For the head, `bottom` is how far above the middle of the body its underside goes, in metres:
-- the top of a head is at about 0.8, and lower than that covers the face. For the back it is the height of
-- its middle. A prop this game does not have, or one that is too big, is skipped and named in vise.log.

local Colors = require("@/core/colors")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Heads = require("@/core/heads")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Objects = require("@/core/joined_2")("core/objects")
local Settings = require("@/core/settings")
local Wear = require("@/core/joined_2")("core/wear")
local Zombies = require("@/core/zombies")

type Thing = Wear.Thing
type Outfit = { head: { Thing }, back: { Thing } }

local PROPS: { cartoony: Outfit, realistic: Outfit } = {
    cartoony = {
        head = {
            { model = "prop_am_light_table_club_shade_01a", bottom = 0.58, top = 1.08 },
            { model = "prop_am_light_table_club_shade_04a", bottom = 0.58, top = 1.08 },
            { model = "prop_am_garden_ornament_flamingo_01a", bottom = 0.77, highest = 2.2 },
            { model = "prop_am_food_box_pizza_01a", bottom = 0.79 },
            { model = "prop_am_beachball_01a", bottom = 0.76 },
            { model = "prop_am_garden_ornament_mushroom_01a", bottom = 0.74 },
            { model = "prop_am_inflatable_turtle_01a", bottom = 0.74 },
            { model = "prop_am_gnome_01a", bottom = 0.77 },
            { model = "prop_am_gnome_02a", bottom = 0.77 },
            { model = "prop_am_pineapple_01a", bottom = 0.77 },
            { model = "prop_am_roadcone_01a", bottom = 0.72, highest = 2.0 },
            { model = "prop_am_rubber_duck_01b", bottom = 0.78 },
            { model = "prop_am_food_bucket_chicken_01b", bottom = 0.76 },
            { model = "prop_am_toiletroll_01a", bottom = 0.73 },
            { model = "prop_am_beach_bucket_01a", bottom = 0.7 },
            { model = "prop_am_plate_cake_01a", bottom = 0.79 },
            { model = "prop_am_lobstertrap_01a", bottom = 0.72 },
            { model = "prop_am_garden_ornament_flamingo_02a", bottom = 0.77, highest = 2.2 },
            { model = "prop_am_birdbath_01a", bottom = 0.74, highest = 1.6 },
            { model = "prop_am_orn_crystal_ball_01a", bottom = 0.78 },
        },
        back = {
            { model = "prop_am_tank_scuba_01a", bottom = 0.25, closer = 0.09 },
            { model = "prop_am_boogie_board_01a", bottom = 0.25 },
            { model = "prop_am_bird_taxidermy_06a", bottom = 0.3 },
        },
    },
    realistic = {
        head = {
            { model = "prop_am_hat_sport_01a", bottom = 0.68 },
            { model = "prop_am_hardhat_01a", bottom = 0.67 },
            { model = "prop_am_football_helmet_01a", bottom = 0.52 },
            { model = "prop_am_helmet_welding_01a", bottom = 0.5 },
            { model = "prop_am_bucket_02a", bottom = 0.6 },
            { model = "prop_am_shopping_basket_01a", bottom = 0.66 },
        },
        back = {
            { model = "prop_am_backpack_01a", bottom = 0.25 },
            { model = "prop_am_backpack_01b", bottom = 0.25 },
            { model = "prop_am_tank_scuba_01b", bottom = 0.25, closer = 0.09 },
            { model = "prop_am_fishing_net_01a", bottom = 0.25 },
        },
    },
}
local HEADS_LOADED = 10 -- different ones per outbreak, to go easy on memory
local BACKS_LOADED = 3
local BACK_PERCENT = 35 -- how many get something on their back as well
local UPRIGHT = { 0.97, 0.93 } -- how much of the way from hips to head goes up, for a place to be measured
local UPRIGHT_FOR = { 2.0, 3.5 } -- seconds each of these is waited for; after that it is as it is
local WAIT_FOR_FIT = 5.0 -- the longest a new zombie stays frozen for its prop
local LINGER = 15.0 -- seconds it stays on a dead zombie
local TIDY = 4.0 -- seconds spent making sure it is gone
local LATE = 120.0 -- seconds it is looked for after that, when the game had not made it yet
local STRAY = 1.5 -- metres from where it was asked for
local LOOK_EVERY = 0.25 -- one of them at a time

Settings.switch({ tab = "Your zombie", key = "you_props", label = "Silly things on you", help = "A hat when you turn, and a costume when you evolve.", default = false })
Settings.switch({ tab = "Display", key = "silly_heads", label = "Things on their heads", help = "Whoever turns gets one, so you can spot them.", default = true })
Settings.switch({ tab = "Display", key = "costumes", label = "Costumes when they evolve", help = "Only for kinds whose own character is not installed.", default = true })
Settings.switch({ tab = "Display", key = "silly_backs", label = "Things on their backs", help = "Some of them get one of these too.", default = true })

type Worn = { prop: any, key: string, place: string, ped: string, zombie: Zombies.Zombie?, costume: boolean, wears: any?, prop_model: string, since: number, off_at: number? }

local cfg = Settings.values
local worn: { Worn } = {}
local loaded: Outfit = { head = {}, back = {} }
local last_pick = { head = 0, back = 0 }

local function some_of(list: { Thing }, most: number): { Thing }
    local left = table.clone(list)
    local picked = {}
    while #left > 0 and #picked < most do
        local thing = table.remove(left, math.random(#left)) :: Thing
        if Wear.in_game(thing) then
            table.insert(picked, thing)
        end
    end
    return picked
end

local function let_go_of_models()
    for _, list in { loaded.head, loaded.back } do
        for _, thing in list do
            Game.call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Host.model_hash(thing.model))
        end
    end
    loaded = { head = {}, back = {} }
end

local function ask_for_models()
    let_go_of_models()
    local outfit = if Kinds.realistic() then PROPS.realistic else PROPS.cartoony
    if Kinds.mixed_looks() then
        outfit = { head = {}, back = {} }
        for _, look in { PROPS.cartoony, PROPS.realistic } do
            table.move(look.head, 1, #look.head, #outfit.head + 1, outfit.head)
            table.move(look.back, 1, #look.back, #outfit.back + 1, outfit.back)
        end
    end
    loaded = {
        head = if cfg.silly_heads and Colors.props() and not Kinds.gruesome() then some_of(outfit.head, HEADS_LOADED) else {},
        back = if cfg.silly_backs and Colors.props() and not Kinds.gruesome() then some_of(outfit.back, BACKS_LOADED) else {},
    }
    for _, list in { loaded.head, loaded.back } do
        for _, thing in list do
            Game.call("STREAMING::REQUEST_MODEL", "u64->", Host.model_hash(thing.model))
        end
    end
end

-- The next one that has loaded, so a small pack does not all wear the same thing.
local function pick(place: string): any?
    local list: { Thing } = (loaded :: any)[place]
    for _ = 1, #list do
        last_pick[place] = last_pick[place] % #list + 1
        local spec = Wear.fit(list[last_pick[place]], place)
        if spec ~= nil then
            return spec
        end
    end
    return nil
end

local function put_on(z: Zombies.Zombie, place: string, costume: any?): boolean
    local spec = if costume ~= nil then Wear.first_fit(costume[place], place) else pick(place)
    if spec == nil then
        return false
    end
    if z == Zombies.you then -- you do stand still, so it is measured better, and not with a place from a zombie that leaned
        spec = table.clone(spec)
        spec.looks, spec.place_key = 6, "gto_you:" .. spec.key
    end
    if place == "head" then
        spec = table.clone(spec)
        spec.head = Heads.bone(z.ped)
        spec.is_straight = function(): boolean
            return Heads.straight(z.ped, UPRIGHT[1]) == true
        end
    end
    local made, prop = pcall(Host.new_worn_prop, spec)
    if not made then
        Host.problem("nothing to wear: " .. tostring(prop))
        loaded = { head = {}, back = {} }
        return false
    end
    Wear.misfits[spec.key] = nil
    if place == "head" then
        Wear.tops[z.ped] = spec.top
    end
    table.insert(worn, { prop = prop, key = spec.key, place = place, ped = z.ped, zombie = z, costume = costume ~= nil, wears = costume, prop_model = spec.models[1], since = Game.now })
    return true
end

-- The game can make a prop long after it was asked for, and then nobody wears it: it hangs in the air. So the places of
-- those that had not come when their owner was done with them are looked at for a while.
local late: { { object: Objects.Object, until_when: number } } = {}
local look_at, looked = 0.0, 0

local function watch_for(w: Worn)
    for _, one in w.prop.asked or {} do
        if type(one.at) == "table" then
            table.insert(late, { object = { model = one.model or w.prop_model, x = one.at[1], y = one.at[2], z = one.at[3], handle = nil, since = Game.now }, until_when = Game.now + LATE })
        end
    end
end

-- Whether somebody else is still waiting for one like it.
local function is_expected(model: string): boolean
    for _, w in worn do
        if w.off_at == nil and w.prop_model == model and not w.prop:is_worn() then
            return true
        end
    end
    return false
end

local function clear_stray(object: Objects.Object)
    if is_expected(object.model) then
        return
    end
    local handle = Objects.find(object, STRAY)
    if handle ~= nil and Game.call("ENTITY::IS_ENTITY_ATTACHED", "h->b", handle) == false then
        Host.log(object.model .. " came when nobody wanted it any more, so it is taken away")
        object.handle = handle
        Objects.remove(object)
        object.handle = nil
    end
end

local function look_for_strays()
    if #late == 0 or Game.now < look_at then
        return
    end
    look_at = Game.now + LOOK_EVERY
    looked = looked % #late + 1
    if Game.now >= late[looked].until_when then
        table.remove(late, looked)
        return
    end
    clear_stray(late[looked].object)
end

type Waiting = { until_when: number, places: { string }, costume: any?, walks: boolean? }
local waiting: { [Zombies.Zombie]: Waiting } = {}

Events.on("started", ask_for_models)

-- Gruesome ones and our own characters never wear any of this. A prop can still be waiting for its model when the zombie
-- gets a body of its own, so this is asked every frame and not only when somebody turns.
local function goes_without(z: Zombies.Zombie): boolean
    return z.gruesome or z.own_body or (z == Zombies.you and not cfg.you_props)
end

local function dress_up(z: Zombies.Zombie)
    if goes_without(z) or Kinds.is_ours(z.ped) then
        return
    elseif z.hidden then
        return -- a gray one, which nothing may give away
    end
    local places = {}
    local yours = if z == Zombies.you then Wear.yours else {}
    if #loaded.head > 0 and not yours.head then
        table.insert(places, "head")
    end
    if #loaded.back > 0 and not yours.back and math.random() * 100 < BACK_PERCENT then
        table.insert(places, "back")
    end
    if #places > 0 then
        waiting[z] = { until_when = Game.now + WAIT_FOR_FIT, places = places }
    end
end
Events.on("turned", dress_up)
Events.on("became", dress_up)

Events.on("no_body", function(z: Zombies.Zombie)
    if Kinds.mini_bosses() then
        return -- it stays rotten until its own body comes
    end
    local costume = if z.kind ~= nil then z.kind.wears else nil
    if costume == nil or not cfg.costumes or goes_without(z) then
        return
    end
    for _, w in worn do
        if w.zombie == z then
            w.zombie = nil
            w.off_at = Game.now
        end
    end
    Wear.tops[z.ped] = nil
    local yours = if z == Zombies.you then Wear.yours else {}
    local places = {}
    for _, place in { "head", "body", "back" } do
        if costume[place] ~= nil and not yours[place] then
            table.insert(places, place)
        end
    end
    waiting[z] = { until_when = Game.now + WAIT_FOR_FIT, places = places, costume = costume }
end)

Events.on("died", function(z)
    waiting[z] = nil
end)
Events.on("removed", function(z)
    waiting[z] = nil
end)

Events.on("ended", function()
    table.clear(waiting)
    table.clear(Wear.tops)
    let_go_of_models()
end)

-- A prop is lined up with the body as if it stood straight. On one that coughs or sways just then it would end up beside
-- the head or off the back, and stay there.
local function leans(w: Worn): boolean
    local waited = Game.now - w.since
    local least = if waited < UPRIGHT_FOR[1] then UPRIGHT[1] elseif waited < UPRIGHT_FOR[2] then UPRIGHT[2] else nil
    if least == nil or w.prop:is_worn() then
        return false
    end
    return Heads.straight(w.ped, least) == false
end

local function has_prop(z: Zombies.Zombie, place: string): Worn?
    for _, w in worn do
        if w.zombie == z and w.place == place then
            return w
        end
    end
    return nil
end

-- You wear nothing of this in a car. A prop is made right where you are and is solid at first, so it made the car spin.
-- What you had on comes back once you are out.
local function take_off_in_cars(): boolean
    local you = Zombies.you
    if you == nil or not Game.exists(you.ped) or not Game.in_vehicle(you.ped) then
        return false
    end
    for _, w in worn do
        if w.zombie == you then
            w.zombie = nil
            w.off_at = Game.now
            local wait: Waiting = waiting[you] or { until_when = 0, places = {}, costume = if w.costume then w.wears else nil, walks = true }
            if table.find(wait.places, w.place) == nil then
                table.insert(wait.places, w.place)
            end
            waiting[you] = wait
        end
    end
    if waiting[you] ~= nil then
        waiting[you].until_when = Game.now + WAIT_FOR_FIT
    end
    return true
end

Events.on("tick", function(dt)
    local driving = take_off_in_cars()
    for z, wait in waiting do
        if goes_without(z) then
            waiting[z] = nil
            continue
        elseif driving and z == Zombies.you then
            continue
        end
        local all_on = true
        for _, place in wait.places do
            local w = has_prop(z, place)
            if w == nil and Game.exists(z.ped) then
                put_on(z, place, wait.costume)
            end
            all_on = all_on and w ~= nil and w.prop:is_worn()
        end
        if all_on or Game.now >= wait.until_when or not Game.exists(z.ped) then
            waiting[z] = nil
        elseif not wait.walks and z ~= Zombies.you and z.still_until - Game.now < 0.5 then
            Zombies.hold(z, math.min(1.0, wait.until_when - Game.now))
        end
    end
    for i = #worn, 1, -1 do
        local w = worn[i]
        local z = w.zombie
        local wanted = if w.costume then cfg.costumes elseif not Colors.props() then false elseif w.place == "head" then cfg.silly_heads else cfg.silly_backs
        wanted = wanted and not (z ~= nil and goes_without(z))
        if not wanted or Wear.misfits[w.key] or not Game.exists(w.ped) then
            if wanted and w.off_at == nil and z ~= nil and Wear.is_refused(w.prop_model) and Game.exists(w.ped) and waiting[z] == nil then
                w.zombie = nil -- something else in its place, while it walks on
                waiting[z] = { until_when = Game.now + WAIT_FOR_FIT, places = { w.place }, costume = w.wears, walks = true }
            end
            w.off_at = math.min(w.off_at or Game.now, Game.now)
        elseif w.off_at == nil then
            if z ~= nil and z.ped ~= w.ped then
                w.off_at = Game.now -- it evolved into a character of its own
            elseif z == nil or (z ~= Zombies.you and table.find(Zombies.list, z) == nil) then
                w.zombie = nil
                w.off_at = Game.now + LINGER
            end
        end
        local off = w.off_at ~= nil and Game.now >= w.off_at :: number
        if not off and Game.exists(w.ped) and w.prop.stage == "zero" and leans(w) then
            continue
        end
        local fine, problem = Host.update_worn_prop(w.prop, dt, not off, if Game.exists(w.ped) then w.ped else Game.NOBODY)
        if not fine then
            Host.problem(w.key .. " broke, so it is left alone: " .. tostring(problem))
            table.remove(worn, i)
            if z ~= nil and waiting[z] ~= nil then
                waiting[z] = nil -- or it would get a new one every frame
            end
        elseif off and Game.now >= w.off_at :: number + TIDY then
            table.remove(worn, i)
            watch_for(w)
        end
    end
    look_for_strays()
end)

Events.on("unload", function()
    for _, w in worn do
        w.prop:remove("unload")
    end
    for _, one in late do
        clear_stray(one.object)
    end
    table.clear(late)
    table.clear(worn)
    let_go_of_models()
end)

return true

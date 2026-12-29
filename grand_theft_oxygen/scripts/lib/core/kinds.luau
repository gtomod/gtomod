-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Reads the list of zombie kinds in kinds.luau and picks from it.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local cfg = Settings.values

export type Kind = {
    name: string,
    model: string, -- the Cartoony one
    realistic: string,
    power: string?,
    gruesome: boolean, -- one of the runners
    mouths: { cartoony: number, base: number }, -- metres above the middle of the body
    woman: boolean, -- which runner the testing mode shows for it
    chance: number,
    speed: number,
    health: number,
    bite: number,
    extra_air: number,
    wears: { [string]: { any } }?,
}

local Kinds = {}

Kinds.ANY = "Any kind"

-- Base was called Realistic up to version 23, which is why its characters are still named " Real".
local CARTOONY, BASE, GRUESOME, MIXED = "Cartoony", "Base", "Gruesome", "Mixed"
local MINI = "Gruesome + Mini-bosses" -- everyone is gruesome, and some evolve into a Base character instead of a runner
local GRUESOME_PART = 1 / 3 -- of the zombies, with mixed looks
local MOUTHS = { cartoony = 0.05, base = 0.6 }
local coin = false -- with mixed looks: which one this game has where there can be only one, such as the fan on the van

-- VicePeds names a character's model after the name it was saved under: "Overtime Otis" becomes
-- csw_overtime_otis_10.
function Kinds.model_for(name: string): string
    local id = string.gsub(string.lower(name), "[^a-z0-9]+", "_")
    id = string.gsub(string.gsub(id, "^_+", ""), "_+$", "")
    return "csw_" .. id .. "_10"
end

local function text(value: any, default: string): string
    return if type(value) == "string" and value ~= "" then value else default
end

-- Fills in what an entry in kinds.luau or patient_zero.luau leaves out.
function Kinds.make(entry: any): Kind
    local function number(key: string, default: number, least: number): number
        local value = entry[key]
        return if type(value) == "number" and value >= least then value else default
    end
    return {
        name = entry.name,
        model = text(entry.model, Kinds.model_for(entry.name)),
        realistic = text(entry.realistic, Kinds.model_for(entry.name .. " Real")),
        gruesome = false,
        woman = entry.woman == true,
        mouths = if type(entry.mouths) == "table" then { cartoony = entry.mouths.cartoony or MOUTHS.cartoony, base = entry.mouths.base or MOUTHS.base } else MOUTHS,
        power = if type(entry.power) == "string" then entry.power else nil,
        chance = number("chance", 1, 0),
        speed = number("speed", 1, 0.1),
        health = number("health", 1, 0.1),
        bite = number("bite", 1, 0),
        extra_air = number("extra_air", 0, -math.huge),
        wears = if type(entry.wears) == "table" then entry.wears else nil,
    }
end

local function load_kinds(): { Kind }
    local ok, list = pcall(require, "@/kinds")
    if not ok or type(list) ~= "table" then
        Host.problem("kinds.luau is missing or broken, so evolved zombies have no kinds: " .. tostring(list))
        return {}
    end
    local kinds: { Kind } = {}
    local seen: { [string]: boolean } = { [Kinds.ANY] = true }
    for i, entry in ipairs(list :: any) do
        local name = if type(entry) == "table" then entry.name else nil
        if type(name) ~= "string" or name == "" or seen[name] then
            Host.log(string.format("skipped kind %d in kinds.luau: it needs a name of its own", i))
            continue
        end
        seen[name] = true
        table.insert(kinds, Kinds.make(entry))
    end
    return kinds
end

Kinds.list = load_kinds()

-- What the Gruesome look evolves into, a man first and then a woman.
Kinds.runners = {} :: { Kind }
do
    local ok, list = pcall(require, "@/runners")
    if not ok or type(list) ~= "table" then
        Host.problem("runners.luau is missing or broken, so gruesome zombies stay what they are: " .. tostring(list))
        list = {}
    end
    for _, woman in { false, true } do
        for _, entry in ipairs(list :: any) do
            if type(entry) == "table" and type(entry.name) == "string" and entry.woman == woman then
                local kind = Kinds.make(entry)
                kind.realistic, kind.gruesome = kind.model, true
                table.insert(Kinds.runners, kind)
                break
            end
        end
    end
end

function Kinds.runner(woman: boolean): Kind?
    return Kinds.runners[if woman then 2 else 1] or Kinds.runners[1]
end

-- Kinds that are only about when their function says so, such as one that has to be unlocked.
Kinds.guests = {} :: { { kind: Kind, about: () -> boolean } }

-- For a setting that picks one.
function Kinds.names(): { string }
    local names = { Kinds.ANY }
    for _, kind in Kinds.list do
        table.insert(names, kind.name)
    end
    return names
end

Settings.choice({
    tab = "Zombies",
    key = "next_kind",
    label = "Evolves into",
    help = "Pick one to see it every time. Gruesome ones turn into runners.",
    default = Kinds.ANY,
    options = Kinds.names(),
})

Settings.choice({
    tab = "Play",
    key = "look",
    label = "Look",
    help = "Silly, down-to-earth, rotten, mini-bosses, or a mix.",
    default = CARTOONY,
    options = { CARTOONY, BASE, GRUESOME, MINI, MIXED },
    renamed = { Realistic = BASE, Both = MIXED },
})
Settings.info({
    tab = "Play",
    key = "look_has",
    label = "Characters for it",
    help = "If some are missing, get the All-In-One download. It adds them.",
    has_help = true,
    text = function(): string
        return Kinds.missing() or "all in the game"
    end,
})
Settings.number({ tab = "Zombies", key = "shamble_speed", label = "Gruesome ones walk at", help = "Only the Gruesome look. 100% is as fast as the game lets them walk.", unit = "%", default = 90, min = 50, max = 200, step = 5, presets = { 70, 90, 110, 150 } })
Settings.number({ tab = "Zombies", key = "runner_speed", label = "Runners run at", help = "What gruesome ones evolve into. 100% is as fast as the game lets them run.", unit = "%", default = 115, min = 50, max = 200, step = 5, presets = { 90, 115, 135, 160 } })

Settings.number({ tab = "Zombies", key = "mini_share", label = "Mini-bosses", help = "Only the look with mini-bosses: how many of those that evolve become one. The rest are runners.", unit = "%", default = 33, min = 0, max = 100, step = 1, presets = { 10, 33, 50, 100 } })
Settings.switch({ tab = "Zombies", key = "mini_unique", label = "One of each mini-boss", help = "The same one only comes back after it has died.", default = true })

Settings.switch({ tab = "Zombies", key = "sculpted_runners", label = "Sculpted runners", help = "Off: ordinary people with bloody skin.", default = false })

-- Whether this kind changes only the skin and the way someone moves, and not the body.
function Kinds.keeps_body(kind: Kind): boolean
    return kind.gruesome and not cfg.sculpted_runners
end

-- Whether to use the Base characters and things. Gruesome has none of its own for Bob, Patient Zero and the like.
function Kinds.realistic(): boolean
    return cfg.look == BASE or Kinds.gruesome() or (cfg.look == MIXED and coin)
end

-- Whether everyone who turns is a gruesome one.
function Kinds.gruesome(): boolean
    return cfg.look == GRUESOME or cfg.look == MINI
end

-- Whether the next one to turn is a gruesome one.
function Kinds.turns_gruesome(): boolean
    return Kinds.gruesome() or (cfg.look == MIXED and math.random() < GRUESOME_PART)
end

function Kinds.mixed_looks(): boolean
    return cfg.look == MIXED
end

Events.on("starting", function()
    coin = math.random() < 0.5
end)

-- With mixed looks: the same kind, with one of its two characters at random as the first choice.
function Kinds.in_a_look(kind: Kind): Kind
    if cfg.look ~= MIXED or kind.model == kind.realistic or math.random() < 0.5 then
        return kind
    end
    local other = table.clone(kind)
    other.model, other.realistic = kind.realistic, kind.model
    return other
end

-- The models a kind can use, best first: the look that was picked, then the other one. Gruesome has nothing cartoony.
function Kinds.models(kind: Kind): { string }
    if Kinds.gruesome() then
        return { kind.realistic }
    end
    return if Kinds.realistic() then { kind.realistic, kind.model } else { kind.model, kind.realistic }
end

local own_cast = table.clone(Kinds.list) -- without what add-ons bring
local ours: { [string]: boolean } = {} -- the models of our own characters

local function is_model_of_ours(model: string)
    ours[string.upper(tostring(Host.model_hash(model)))] = true
end
for _, kind in Kinds.list do
    is_model_of_ours(kind.model)
    is_model_of_ours(kind.realistic)
end

-- For a kind that is in none of the lists.
function Kinds.own(kind: Kind)
    is_model_of_ours(kind.model)
    is_model_of_ours(kind.realistic)
end

-- Whether this body is one of our own characters, whoever it is now: once a mode is over, the scientist or Bob are
-- people like any other.
function Kinds.is_ours(ped: string): boolean
    return ours[string.upper(tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", ped)))] == true
end

local function count_missing(models: { string }): number
    local n = 0
    for _, model in models do
        n += if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then 0 else 1
    end
    return n
end

local GRUESOME_SKINS = { "gto_skin_rot_subtle_man", "gto_skin_rot_subtle_woman", "gto_skin_rot_bright_man", "gto_skin_rot_bright_woman" }
local TORN_CLOTHES = {}
for _, set in { "a", "b", "c" } do
    table.insert(TORN_CLOTHES, "gto_skin_worn_" .. set .. "_man")
    table.insert(TORN_CLOTHES, "gto_skin_worn_" .. set .. "_woman")
end

-- What the picked look needs and this game does not have, in a few words, or nil. The mod alone comes without any of it:
-- the characters setup, which is part of the All-In-One download, adds it.
function Kinds.missing(): string?
    if Kinds.gruesome() or cfg.look == MIXED then
        if count_missing(GRUESOME_SKINS) > 0 then
            return "Gruesome skins missing"
        elseif count_missing(TORN_CLOTHES) > 0 then
            return "torn clothes missing"
        elseif cfg.look == GRUESOME then
            return nil
        end
    end
    local models = {}
    for _, kind in own_cast do
        if cfg.look ~= BASE and cfg.look ~= MINI then
            table.insert(models, kind.model)
        end
        if cfg.look ~= CARTOONY then
            table.insert(models, kind.realistic)
        end
    end
    local n = count_missing(models)
    return if n == 0 then nil elseif n == #models then "not in the game" else string.format("%d of %d missing", n, #models)
end

-- The best of them that this game has, or nil when neither character is installed.
function Kinds.installed(kind: Kind): string?
    for _, model in Kinds.models(kind) do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return nil
end

-- The model of a character with this name: the look that was picked, then the other one, then the first
-- stand-in the game has.
function Kinds.character(name: string, stand_ins: { string }): string?
    local cartoony, realistic = Kinds.model_for(name), Kinds.model_for(name .. " Real")
    local wanted = if Kinds.realistic() then { realistic, cartoony } else { cartoony, realistic }
    is_model_of_ours(cartoony)
    is_model_of_ours(realistic)
    for _, model in stand_ins do
        table.insert(wanted, model)
    end
    for _, model in wanted do
        if Game.call("STREAMING::IS_MODEL_VALID", "u64->b", Host.model_hash(model)) == true then
            return model
        end
    end
    return nil
end

-- Every kind there is right now, guests included.
local function about(): { Kind }
    local list = table.clone(Kinds.list)
    for _, guest in Kinds.guests do
        if guest.about() then
            table.insert(list, guest.kind)
        end
    end
    return list
end

-- The kind with this name, when it is about.
function Kinds.called(name: string): Kind?
    for _, kind in about() do
        if kind.name == name then
            return kind
        end
    end
    return nil
end

local function one_of(list: { Kind }): Kind?
    local total = 0.0
    for _, kind in list do
        total += kind.chance
    end
    local roll = math.random() * total
    for _, kind in list do
        roll -= kind.chance
        if roll < 0 then
            return kind
        end
    end
    return nil
end

-- The kind picked in the settings, or a random one.
function Kinds.pick(): Kind?
    return Kinds.called(Rules.values.next_kind) or one_of(about())
end

-- Whether this is the look in which some gruesome ones evolve into a Base character.
function Kinds.mini_bosses(): boolean
    return cfg.look == MINI
end

-- What a gruesome one evolves into in place of a runner, or nil for a runner. `alive` has the names of those that are
-- there already. Only characters that the game has: one of our people in a costume would not fit in.
function Kinds.mini_boss(alive: { [string]: boolean }): Kind?
    if cfg.look ~= MINI or math.random() * 100 >= cfg.mini_share then
        return nil
    end
    local picked = Kinds.called(Rules.values.next_kind)
    local free = {}
    for _, kind in if picked ~= nil then { picked } else about() do
        if not (cfg.mini_unique and alive[kind.name]) and Kinds.installed(kind) == kind.realistic then
            table.insert(free, kind)
        end
    end
    return one_of(free)
end

return Kinds

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Gives whoever turns one of the colors in colors.luau, with traits of its own, until it evolves. The setting "How
-- they stand out" picks between things on their heads, colors, or both.

local Events = require("@/core/events")
local Host = require("@/host")
local Kinds = require("@/core/kinds")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local PROPS, SKIN, BOTH = "Props", "Skin colors", "Both"
local FOLLOW, SUBTLE, BRIGHT = "By the Look", "Subtle", "Bright"
local TAB = "Colors"
local PALLID = { 150, 148, 150 } -- what a subtle color is mixed with, and how much of it
local WASHED_OUT = 0.5
local SUBTLE_LIGHT = 0.45 -- times as strong as a bright one
local LOOK_EVERY = 0.2
local WEAKEST = 0.3 -- no trait goes below this, whatever the setting says

export type Color = {
    name: string,
    title: string,
    tip: string,
    share: number,
    skin: { number },
    pale: { number },
    deep: { number },
    traits: { [string]: number }?,
    worth: number?,
    trick: any?,
}

local Colors = {}

Colors.list = {} :: { Color }

Settings.choice({ tab = "Play", key = "marks", label = "How they stand out", help = "Things on their heads, skin colors, or both. Gruesome ones always have rotten skin instead.", default = PROPS, options = { PROPS, SKIN, BOTH } })
Settings.number({ tab = TAB, key = "color_power", label = "How different they are", help = "0 makes the colors only a look. Colors are switched on under Looks, How they stand out.", unit = "%", default = 100, min = 0, max = 200, step = 25, presets = { 0, 50, 100, 150, 200 } })

Settings.choice({ tab = TAB, key = "color_look", label = "How strong they look", help = "Bright like a comic, or subtle like a bruise. By the Look: Cartoony is bright, Base is subtle.", default = FOLLOW, options = { FOLLOW, SUBTLE, BRIGHT } })

local cfg = Rules.values
local subtle: { [any]: { { number } } } = {}

local function key_of(color: Color): string
    return "color_" .. string.lower(color.name)
end

local ok, listed = pcall(require, "@/colors")
if not ok or type(listed) ~= "table" then
    Host.problem("colors.luau is broken, so there are no colors: " .. tostring(listed))
    listed = {}
end
for i, entry in ipairs(listed :: any) do
    if type(entry) ~= "table" or type(entry.name) ~= "string" or type(entry.skin) ~= "table" then
        Host.problem(string.format("skipped color %d in colors.luau: it needs a name and a skin", i))
        continue
    end
    local color = table.clone(entry)
    color.pale, color.deep = color.pale or color.skin, color.deep or color.skin
    if color.load ~= nil then
        local loaded, trick = pcall(color.load)
        if loaded and type(trick) == "table" then
            color.trick = trick
        else
            Host.problem(string.format("the trick of '%s' did not load: %s", color.name, tostring(trick)))
        end
    end
    table.insert(Colors.list, color)
    Settings.number({ tab = TAB, key = key_of(color), label = color.title or color.name, help = (color.help or "") .. " 0 is none.", default = color.share or 10, min = 0, max = 100, step = 5, presets = { 0, 5, 10, 25, 50, 100 } })
end

-- For the rotten skin of gruesome ones, which is always the strong one unless subtle was picked.
function Colors.is_subtle(): boolean
    return cfg.color_look == SUBTLE
end

function Colors.is_bright(): boolean
    return cfg.color_look == BRIGHT or (cfg.color_look == FOLLOW and not Kinds.realistic())
end

-- The color as it is shown now: the light on the skin, how strong that is, and the breath, fresh and nearly spent.
-- Subtle is washed out, like a bruise.
function Colors.shown(color: Color): ({ number }, number, { number }, { number })
    if Colors.is_bright() then
        return color.skin, 1, color.pale, color.deep
    end
    if subtle[color] == nil then
        local all = {}
        for i, one in { color.skin, color.pale, color.deep } do
            all[i] = {}
            for c = 1, 3 do
                all[i][c] = math.floor(one[c] + (PALLID[c] - one[c]) * WASHED_OUT)
            end
        end
        subtle[color] = all
    end
    return subtle[color][1], SUBTLE_LIGHT, subtle[color][2], subtle[color][3]
end

-- Whether zombies get things on their heads and backs.
function Colors.props(): boolean
    return cfg.marks ~= SKIN
end

function Colors.on(): boolean
    return cfg.marks ~= PROPS
end

local function run(z: Zombies.Zombie, what: string)
    local color = z.color :: Color
    local fn = if color.trick ~= nil then color.trick[what] else nil
    if fn == nil or cfg.color_power <= 0 then
        return
    end
    local fine, problem = pcall(fn, z)
    if not fine then
        Host.problem(string.format("the trick of '%s' failed: %s", color.name, tostring(problem)))
        color.trick[what] = nil
    end
end

function Colors.give(z: Zombies.Zombie, color: Color)
    local power = cfg.color_power / 100
    local traits: Zombies.Traits = { speed = 1, health = 1, bite = 1, spread = 1, lasts = 1 }
    for name, times in color.traits or {} do
        (traits :: any)[name] = math.max(WEAKEST, 1 + (times - 1) * power)
    end
    z.hidden, z.flees = false, false
    Zombies.set_traits(z, traits)
    z.color = color
    z.worth = if power > 0 then color.worth or 0 else 0
    run(z, "start")
end

local function pick(): Color?
    local all = 0
    for _, color in Colors.list do
        all += cfg[key_of(color)]
    end
    local at = math.random() * all
    for _, color in Colors.list do
        at -= cfg[key_of(color)]
        if at < 0 then
            return color
        end
    end
    return nil
end

local told: { [string]: boolean } = {}
local tell: { Color } = {}
local next_tell = 0.0
local next_look = 0.0
local TELL_EVERY = 8.0 -- seconds between tips, so that each can be read

Events.on("turned", function(z)
    if not Colors.on() or z.gruesome or z == Zombies.you or z.evolved or z.boss then
        return
    end
    local color = pick()
    if color == nil then
        return
    end
    Colors.give(z, color)
    if not told[color.name] and color.tip ~= nil and cfg.color_power > 0 then
        told[color.name] = true
        table.insert(tell, color)
    end
end)

Events.on("hit", function(z)
    if z.color ~= nil then
        run(z, "hit")
    end
end)

Events.on("tick", function(step)
    next_look -= step
    if next_look > 0 or #Zombies.list == 0 then
        return
    end
    next_look = LOOK_EVERY
    next_tell -= LOOK_EVERY
    if #tell > 0 and next_tell <= 0 then
        next_tell = TELL_EVERY
        Notices.say((table.remove(tell, 1) :: Color).tip)
    end
    for _, z in Zombies.list do
        if z.color ~= nil and not Zombies.is_lying(z) then
            run(z, "frame")
        end
    end
end)

Events.on("ended", function()
    for _, color in tell do
        told[color.name] = nil -- next time, then
    end
    table.clear(tell)
    next_tell = 6.0 -- after the first words of the mode
end)
next_tell = 6.0

return Colors

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the criminal profile of Jason and Lucia. The game makes it worse for a zombie as it does for a person. The
-- plugin of the mod (plugins/gto-profile.asi, source in native/) stops that before the game counts it, for the zombies
-- it hears about here; so nothing shows either. Going for real people still counts. Where the plugin cannot work, and
-- for whatever gets past it, a score that moves is put back in the next frame.

local Conduct = require("@/core/joined")("core/conduct")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")
local Zombies = require("@/core/zombies")

local OWN_FAULT_FOR = 5.0 -- seconds after going for a person in which a worse profile is your own doing
local NOTICED = 0.01 -- the score goes from 10 down to -100
local SAME = 0.005
local ANSWERS_WITHIN = 5.0
local LINES = { skipped = 6, counted = 20 } -- in the log, for each game
local MOST_OWED = 12
local GET, SET = "PLAYER::_GET_STORY_CHARACTER_TEMPERAMENT_VALUE", "PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_VALUE"
local HELD = "profile_quiet_on" -- saved by versions 46 to 48, which used a switch of the game that can stay on in a save
local HOLD_BACK = "PLAYER::_SET_STORY_CHARACTER_TEMPERAMENT_SUPPRESSED"
local OWED = "profile_owed" -- scores that were put back. A save made just before that has the worse one
local TELL, SAYS = "gto.profile", "gto.profile.says"

Settings.switch({ tab = "Police", key = "profile_kept", label = "Profile stays as it is", help = "Fighting zombies never counts for your criminal profile. Going for real people still does.", default = true })

type Character = { name: string, key: number, score: number?, put_back: number }

local cfg = Rules.values
local characters: { Character } = {}
for _, name in { "jason", "lucia" } do
    table.insert(characters, { name = name, key = Host.hash(name), score = nil, put_back = 0 })
end
local checked = false
local owed: { [string]: { kept: number, low: { number } } } = {}

local function score_of(c: Character): number?
    local score = Game.call(GET, "i32->f32", c.key)
    return if type(score) == "number" and score == score and score >= -200 and score <= 200 then score else nil
end

-- The plugin ------------------------------------------------------------------------------------------

local asked_at: number? = nil
local ready: number? = nil -- how many of the two functions it stands in front of
local told: { [string]: boolean } = {} -- the last thing it heard about "on" and "all on"
local skipped, counted = 0, 0
local lines = { skipped = 0, counted = 0 }

Settings.info({
    tab = "Police",
    key = "profile_state",
    label = "Profile protection",
    help = "Works: no purple face for a zombie. Partly: the face can show, but your score comes back.",
    has_help = true,
    text = function()
        return if ready == 2 then "Works" elseif asked_at == nil then "Load a save first" else "Partly"
    end,
})

local function switch(what: string, on: boolean)
    if ready ~= nil and told[what] ~= on then
        told[what] = on
        Host.tell_plugin(TELL, what .. (if on then "on" else "off"))
    end
end

local function in_hex(ped: string): string
    return (string.gsub(ped, ".", function(c)
        return string.format("%02x", string.byte(c))
    end))
end

local heard_of: { [string]: boolean } = {} -- in this game

local function is_zombie(z)
    if #z.ped == 16 and not heard_of[z.ped] then
        heard_of[z.ped] = true
        Host.tell_plugin(TELL, "add " .. in_hex(z.ped))
    end
end

Events.on("lies", is_zombie) -- a victim that gets up later
Events.on("turned", is_zombie)
Events.on("body_ready", is_zombie)
Events.on("grabbed", function(_, target)
    if target ~= Game.call("PLAYER::PLAYER_PED_ID", "->h") then -- a bullet for the zombie easily hits who it holds
        is_zombie({ ped = target })
    end
end)

Host.on_plugin(SAYS, function(text: string)
    local what, rest, times = string.match(text, "^(%a+) (%w+) ?(%d*)$")
    if what == "ready" then
        ready = tonumber(rest) or 0
        table.clear(told)
        Host.log(if ready == 2 then "profile: the plugin is there, zombies are not counted" else string.format("profile: the plugin is there, but only %d of 2 parts fit this game. Changes are put back", ready :: number))
    elseif what == "skipped" or what == "counted" then
        local n = tonumber(times) or 1
        if what == "skipped" then
            skipped += n
        elseif Conduct.watching() then
            counted += n
        else
            return -- not about us
        end
        lines[what] += 1
        if lines[what] <= LINES[what] then
            Host.log(string.format("profile: event %s %s %d times", rest, if what == "skipped" then "was for a zombie, not counted," else "was for no zombie of ours, counted,", n))
        end
    end
end)

local function ask()
    if asked_at == nil then
        asked_at = Game.now
        Host.tell_plugin(TELL, "hello")
    elseif ready == nil and asked_at ~= math.huge and Game.now - (asked_at :: number) > ANSWERS_WITHIN then
        asked_at = math.huge
        Host.log("profile: the plugin does not answer. Changes are put back instead")
    end
end

-- Putting back ----------------------------------------------------------------------------------------

-- A save can be made in the moment between the change and putting it back, and the game closed after that. So what was
-- put back is remembered, and a save that comes up with just that worse score gets the right one.
local function remember(c: Character, kept: number, low: number)
    local mine = owed[c.name]
    if mine == nil or math.abs(mine.kept - kept) > SAME then
        mine = { kept = kept, low = {} }
        owed[c.name] = mine
    end
    for _, one in mine.low do
        if math.abs(one - low) < SAME then
            return
        end
    end
    if #mine.low < MOST_OWED then
        table.insert(mine.low, low)
        Host.save(OWED, owed)
    end
end

local function repair()
    if Host.load(HELD) then
        for _, c in characters do
            Game.call(HOLD_BACK, "u32,b->", c.key, false)
        end
    end
    local before = Host.load(OWED)
    if type(before) ~= "table" then
        return
    end
    for _, c in characters do
        local mine, score = before[c.name], score_of(c)
        if type(mine) == "table" and type(mine.kept) == "number" and type(mine.low) == "table" and score ~= nil then
            for _, low in mine.low do
                if type(low) == "number" and math.abs(low - score) < SAME then
                    Game.call(SET, "u32,f32->", c.key, mine.kept)
                    Host.log(string.format("profile: this save had %.2f for %s from the middle of a game, now %.2f again", low, c.name, mine.kept))
                    break
                end
            end
        end
    end
    Host.save(OWED, {})
end

local function look(c: Character, own_fault: boolean)
    local score = score_of(c)
    if score == nil then
        return
    end
    local kept = c.score
    if kept == nil or score > kept or own_fault then
        c.score = score
    elseif kept - score > NOTICED then
        Game.call(SET, "u32,f32->", c.key, kept)
        c.put_back += 1
        remember(c, kept, score)
        if c.put_back <= 3 then -- the total comes at the end
            Host.log(string.format("profile: %s went from %.2f to %.2f over a zombie, put back", c.name, kept, score))
        end
    end
end

local function let_go()
    for _, c in characters do
        if c.score ~= nil then
            Host.log(string.format("profile: %s put back %d times, now %.2f", c.name, c.put_back, score_of(c) or 0))
        end
        c.score, c.put_back = nil, 0
    end
    if ready ~= nil then
        Host.log(string.format("profile: %d events were for zombies and not counted, %d were not", skipped, counted))
    end
    skipped, counted = 0, 0
    lines.skipped, lines.counted = 0, 0
end

Events.on("tick", function()
    if not checked then
        if not Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then -- in the start menu there is no save yet
            return
        end
        checked = true
        repair()
    end
    ask()
    switch("", cfg.profile_kept) -- also between games: a body can lie there for long
    switch("all ", cfg.profile_kept and Zombies.you ~= nil)
    if cfg.profile_kept and Conduct.watching() then
        local own_fault = Zombies.you == nil and Conduct.a_crime() and Conduct.since() < OWN_FAULT_FOR
        for _, c in characters do
            look(c, own_fault)
        end
    elseif characters[1].score ~= nil or characters[2].score ~= nil then
        let_go()
    end
end)

-- A new game starts from what the profile is now, also when another save was loaded since.
Events.on("started", function()
    table.clear(heard_of)
    for _, c in characters do
        c.score = nil
    end
end)

Events.on("unload", function()
    let_go()
    switch("", false)
    switch("all ", false)
end)

return { repair = repair }

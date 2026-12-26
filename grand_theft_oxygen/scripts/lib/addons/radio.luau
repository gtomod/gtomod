-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: police radio chatter about the outbreak, as text on screen and in a voice of our own.
--
-- To add a line, put it in LINES under the moment it belongs to and run art/make_radio.py, which records
-- it. A line without a recording still shows as text.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/settings")
local Survivors = require("@/core/joined_2")("core/survivor_lines")
local Stage = require("@/ui/stage")

local REST = 14.0 -- seconds between lines at least
local QUIET = 45.0 -- with nothing new for this long, somebody fills the silence
local STAYS = 6.0 -- seconds a line stays up
local SIZE = 20
local TOP = 202 -- unless a question card is in the way
local WAITS = 10.0 -- a line nobody got round to saying by then is old news

-- Each one is a file name in assets/radio and the words.
local LINES = {
    call = {
        { "call_1", "Report of a man biting people. Caller says he looks unwell." },
        { "call_2", "Caller reports a biting. No, not a dog. Yes, I asked." },
        { "call_3", "Disturbance in progress. Suspect is purple and will not talk." },
    },
    units = {
        { "units_1", "Two units on the way. Bring gloves." },
    },
    more = {
        { "more_1", "Sending more officers. Please stop feeding them officers." },
    },
    turned = {
        { "turned_1", "The victim on that last call is now the suspect on this one." },
        { "turned_2", "Do not try to reason with them. We tried. He was bitten." },
        { "turned_3", "Suspects are slow, purple, and very interested in necks." },
    },
    evolved = {
        { "evolved_1", "One of them has changed into something. Do not ask me what." },
        { "evolved_2", "We have a big one. I repeat, a big one. Dress accordingly." },
    },
    officer = {
        { "officer_1", "Officer down. Correction. Officer up. Officer is biting." },
        { "officer_2", "That officer is no longer on our side. Or any side." },
    },
    quiet = {
        { "quiet_1", "Reminder. Vice Breeze canned air is not safe. Stop opening it." },
        { "quiet_2", "Be advised, they last longer indoors. Get some fresh air." },
        { "quiet_3", "To the caller asking if he can keep one. No." },
    },
    over = {
        { "over_1", "Suspects have all fallen over. Cause of death, air." },
        { "over_2", "Scene is clear. The report will say gas leak." },
    },
    fading = Survivors.fading,
    late = Survivors.late,
    come = {}, -- that one goes by the place
}
-- When two things happen at once, the later one here is the one worth saying.
local ORDER = { "quiet", "turned", "units", "more", "evolved", "officer", "call", "over", "fading", "late", "come" }
local FADES_FROM = 0.3 -- of a city that falls; until then the quiet moments are as ever
local CUT_IN = 3.0 -- seconds after a line in which the call to survivors may follow

Settings.switch({ tab = "Police", key = "radio_text", label = "Police radio", help = "Radio lines about the outbreak on screen.", default = true })
Settings.switch({ tab = "Police", key = "radio_voice", label = "Radio voice", help = "Says the lines out loud. Needs the police radio on.", default = true })
Settings.number({ tab = "Police", key = "radio_volume", label = "Radio volume", help = "Of the voice.", unit = "%", default = 60, min = 10, max = 200, step = 10, presets = { 30, 60, 100, 150 } })

local OFTEN: { [string]: number } = { ["Rarely"] = 4.0, ["Now and then"] = 2.0, ["Normal"] = 1.0, ["Often"] = 0.6 } -- times REST and QUIET
Settings.choice({ tab = "Police", key = "radio_often", label = "How often the radio talks", help = "In every mode. When a city falls in Free Roam, it talks less and less by itself.", default = "Normal", options = { "Rarely", "Now and then", "Normal", "Often" } })

local cfg = Settings.values
local called = false -- the police know nothing until somebody has died
local waiting: { [string]: number } = {}
local used: { [string]: { [string]: boolean } } = {}
local words = ""
local emergency = false
local until_at = 0.0
local free_at = 0.0
local spoke_at = 0.0
local no_sound = false
local fallen, slowest = 0.0, 0.0 -- how far the city has fallen, and the seconds between two lines when all of it has
local survivors = false -- nobody but them is left to talk to
local place = ""

-- Longer and longer, the more of the city is gone.
local function pause(seconds: number): number
    local usual = seconds * (OFTEN[cfg.radio_often] or 1)
    return usual + math.max(0, slowest - usual) * fallen
end

local function wants(moment: string)
    if called and not survivors then
        waiting[moment] = Game.now
    end
end

-- Any line for the moment, and none twice until all have had a turn.
local function pick(moment: string): { string }
    local said = used[moment] or {}
    used[moment] = said
    local left = {}
    for _, line in LINES[moment] do
        if not said[line[1]] then
            table.insert(left, line)
        end
    end
    if #left == 0 then
        table.clear(said)
        left = LINES[moment]
    end
    local line = left[math.random(#left)]
    said[line[1]] = true
    return line
end

local function say(moment: string)
    local line = if moment == "come" then Survivors.come[place] else pick(moment)
    if line == nil then
        return
    end
    emergency = moment == "come" or moment == "late"
    words = line[2]
    until_at = Game.now + STAYS
    free_at = Game.now + pause(REST)
    spoke_at = Game.now
    if cfg.radio_voice and not Host.play_sound("@/assets/radio/" .. line[1] .. ".wav", cfg.radio_volume / 100) and not no_sound then
        no_sound = true
        Host.log("the radio voice could not play, so it is text only")
    end
end

Events.on("started", function()
    called = false
    table.clear(waiting)
end)
Events.on("bitten", function()
    if not called then
        called = true
        wants("call")
    end
end)
Events.on("police_sent", function(first)
    wants(if first then "units" else "more")
end)
Events.on("turned", function(z)
    wants(if z.officer then "officer" else "turned")
end)
Events.on("evolved", function()
    wants("evolved")
end)
Events.on("ended", function()
    table.clear(waiting)
    wants("over")
    called = false
    free_at = math.min(free_at, Game.now + 3.0)
end)

-- From Free Roam, about once a second.
Events.on("city", function(level, gap, no_police)
    if no_police and not survivors then -- whatever the police still had to say
        local call = waiting.come
        table.clear(waiting)
        waiting.come = call
    end
    fallen, slowest, survivors = level, gap, no_police
end)
Events.on("survivors", function(name)
    place = name
    waiting.come = Game.now
    free_at = math.min(free_at, math.max(Game.now, until_at + CUT_IN))
end)

Events.on("tick", function()
    if not cfg.radio_text then
        table.clear(waiting)
        until_at = 0.0
        return
    end
    if (called or until_at > Game.now or next(waiting) ~= nil) and Game.screen_hidden() then
        table.clear(waiting)
        until_at = 0.0
        return
    end
    if Game.now < free_at then
        return
    end
    if Game.now - spoke_at > pause(QUIET) then
        if survivors then
            waiting.late = Game.now
        elseif called then
            wants(if fallen >= FADES_FROM then "fading" else "quiet")
        end
    end
    local best = nil
    for _, moment in ORDER do
        local at = waiting[moment]
        if at ~= nil and Game.now - at > WAITS and moment ~= "come" then
            waiting[moment] = nil
        elseif at ~= nil then
            best = moment
        end
    end
    if best ~= nil then
        waiting[best] = nil
        say(best)
    end
end)

Events.on("draw", function()
    if Game.now >= until_at then
        return
    end
    local title = if emergency then "EMERGENCY RADIO" else "POLICE RADIO"
    local wide = math.max(Host.text_width(words, SIZE), Host.text_width(title, SIZE)) + 28
    local top = math.max(TOP, Stage.card_ends + 12)
    Host.box(24, top, wide + 6, 76, Look.INK, 10)
    Host.box(27, top + 3, wide, 70, Look.TEAL, 8)
    Host.text(41, top + 9, title, Look.INK, SIZE)
    Host.text(41, top + 37, words, Look.CREAM, SIZE)
end)

return true

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Runs whichever mode is picked, from start to finish. What a mode does is up to its file in lib/modes.

local Host = require("@/host")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Notices = require("@/ui/notices")
local Rules = require("@/core/rules")
local Settings = require("@/core/settings")

local THINK_EVERY = 0.25
local SCAN_EVERY = 1.0
local NOTE_EVERY = 30.0 -- seconds between the lines in the log that say how it is going

export type Mode = {
    name: string,
    rules: { [string]: any }?,
    start: (string) -> (),
    scanned: ((string) -> ())?,
    thought: ((string) -> ())?,
    stop: (() -> ())?,
    status: () -> string,
    card: () -> any,
    result: (() -> any)?,
    finder: boolean?, -- the arrow to the nearest zombie, see addons/finder.luau
}

local Outbreak = {}

Outbreak.phase = "off" -- "off", "searching" (nobody has turned yet) or "active"
Outbreak.mode = nil :: Mode?
local REACH = 50.0 -- how far from you the first ones can be, about as far as the game lists people

-- How far from where it starts people can turn, and that place once it is running and the mode keeps one.
function Outbreak.zone(): (number, number?, number, number)
    local zone = if Outbreak.mode ~= nil then (Outbreak.mode :: any).zone else nil
    if zone == nil then
        return REACH, nil, 0, 0
    end
    return zone()
end

local modes: { [string]: Mode } = {}
local names: { string } = {}
local ok, listed = pcall(require, "@/modes")
if not ok or type(listed) ~= "table" then
    Host.problem("modes.luau is broken: " .. tostring(listed))
    listed = {}
end
for _, entry in listed :: any do
    table.insert(names, entry.name)
end

Outbreak.modes = listed :: { any } -- the lines in modes.luau

local want_toggle = false
local want_mode: string? = nil
local started_at = 0.0
local next_note = 0.0
local save: number? = nil -- the story save this game was started in

-- Starts the picked mode, or ends the one that is running, on the next frame.
function Outbreak.toggle()
    want_toggle = true
end

-- Starts this mode on the next frame, whichever one is picked in the settings. Another one that is running ends.
function Outbreak.play(name: string)
    want_mode = name
end

function Outbreak.status(): string
    return if Outbreak.mode == nil or Outbreak.phase == "off" then "Nothing going on" else Outbreak.mode.status()
end

-- These come before the settings that zombies.luau adds, so their tab is the first one.
Settings.choice({ tab = "Play", key = "mode", label = "Mode", help = "What starts when you press the button. Switching takes effect the next time you start.", default = names[1], options = names })
Settings.action({
    tab = "Play",
    key = "toggle",
    label = function()
        return if Outbreak.phase == "off" then "Start" else "End it"
    end,
    help = "The start key does the same. Ending drops every zombie.",
    run = Outbreak.toggle,
    closes = true,
})
Settings.info({ tab = "Play", key = "status", label = "Right now", text = Outbreak.status })

require("@/core/presets") -- its choice comes here on the Play page
local Zombies = require("@/core/zombies")

Settings.action({ tab = "Zombies", key = "evolve_now", label = "Evolve one now", help = "For trying out a kind without the wait. Needs zombies about.", run = Zombies.evolve_one, closes = true })

-- F5, F6, F8 and F10 belong to VODKA. No key here is also offered for the panel.
Settings.choice({ tab = "Keys", key = "start_key", label = "Start or end", help = "The key that starts the picked mode, and ends it.", default = "HOME", options = { "HOME", "PAGEUP", "DELETE", "NUMPAD7", "NUMPAD8", "F11" } })

local next_think = 0.0
local next_scan = 0.0
local CALM = { 5, 20 } -- seconds after an ending at which the log says that the game is still running
local calm = #CALM + 1
local ended_at = 0.0

-- Loads the modes. Call once, after the engine's own settings are in.
function Outbreak.load_modes()
    for _, entry in listed :: any do
        local loaded, mode = pcall(entry.load)
        if loaded then
            mode.name = entry.name
            modes[entry.name] = mode
        else
            Host.problem(string.format("mode '%s' did not load: %s", tostring(entry.name), tostring(mode)))
        end
    end
end

-- The mode with this name in modes.luau, or nil when it did not load.
function Outbreak.called(name: string): any
    return modes[name]
end

-- Writes the final counts to vise.log, with every cause of death, add-ons' own included.
local function log_result()
    local stats = Zombies.stats
    local causes = {}
    for cause, count in stats.deaths do
        table.insert(causes, string.format("%s %d", cause, count))
    end
    table.sort(causes)
    Host.log(string.format("result: %d turned, %d evolved, %d people killed; zombies lost to: %s", stats.turned, stats.evolved, stats.killed, if #causes > 0 then table.concat(causes, ", ") else "nothing"))
    Host.log(Zombies.settled_report())
end

-- Ends whatever is running. Every zombie drops. Called off means that it doesn't count: no scorecard and no best score.
function Outbreak.finish(reason: string, called_off: boolean?)
    if Outbreak.phase == "off" then
        return
    end
    local mode = Outbreak.mode
    Host.log(string.format("%s ended after %.0f s: %s", if mode ~= nil then mode.name else "it", Game.now - started_at, reason))
    log_result()
    local result = nil
    if mode ~= nil and mode.result ~= nil and Outbreak.phase == "active" and not called_off then
        local worked, answer = pcall(mode.result)
        result = if worked then answer else nil
        if not worked then
            Host.problem("a mode has no result: " .. tostring(answer))
        end
    end
    Outbreak.phase = "off"
    calm, ended_at = 1, Game.now
    Zombies.clear()
    if mode ~= nil and mode.stop ~= nil then
        local stopped, problem = pcall(mode.stop)
        if not stopped then
            Host.problem("a mode failed to stop: " .. tostring(problem))
        end
    end
    Rules.use({})
    Notices.say(reason)
    Events.fire("ended")
    if result ~= nil then
        Events.fire("result", result)
    end
end

-- Runs one of the mode's functions. One that breaks ends the mode, not the mod.
local function run(name: string, ...: any)
    local mode = Outbreak.mode :: any
    if Outbreak.phase == "off" or mode[name] == nil then
        return
    end
    local ran, problem = pcall(mode[name], ...)
    if not ran then
        Host.problem(string.format("mode '%s' failed in %s: %s", mode.name, name, tostring(problem)))
        Outbreak.finish("Something went wrong. See vise.log")
    end
end

local function start(player: string, name: string?)
    local mode = modes[name or Settings.values.mode]
    if mode == nil then
        Notices.say("That mode did not load. See vise.log")
        return
    end
    Outbreak.mode = mode
    Outbreak.phase = "active"
    next_scan = Game.now
    Rules.use(mode.rules or {})
    Zombies.prepare(player)
    Zombies.reset_stats()
    started_at = Game.now
    next_note = Game.now + NOTE_EVERY
    save = Host.save_number()
    Host.log(string.format("started: %s, version %d", mode.name, require("@/version").number))
    Host.log(Settings.summary())
    Events.fire("starting")
    run("start", player)
    if Outbreak.phase ~= "off" then
        Events.fire("started")
    end
end

-- After VISE has stopped the mod in the middle of a frame. Nobody knows how far it got, so whatever was running ends.
function Outbreak.stopped()
    Events.stopped()
    want_toggle, want_mode = false, nil
    Outbreak.finish("Something went wrong. See vise.log")
end

function Outbreak.tick(step: number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if want_toggle then
        want_toggle = false
        if Outbreak.phase ~= "off" then
            Outbreak.finish("The outbreak is over")
        elseif Game.valid(player) then
            start(player)
        end
    end
    if want_mode ~= nil then
        local name = want_mode
        want_mode = nil
        if Outbreak.phase ~= "off" then
            Outbreak.finish("On to " .. name)
        end
        if Game.valid(player) then
            start(player, name)
        end
    end
    Zombies.tick(step)
    Events.fire("tick", step)
    if calm <= #CALM and Game.now - ended_at >= CALM[calm] then
        Host.log(string.format("ending: %d s later the game still runs", CALM[calm]))
        calm += 1
    end
    if Outbreak.phase == "off" or not Game.valid(player) then
        return
    end
    if Game.now >= next_think or Game.now >= next_scan then
        local number = Host.save_number()
        if save ~= nil and number ~= nil and number ~= save then
            -- The zombies are gone with the old save, and a mode would take that for a win.
            Outbreak.finish("You loaded a save, so this game is called off", true)
            return
        end
        save = number or save -- VISE may not know it right away
    end
    if Game.now >= next_note then
        next_note = Game.now + NOTE_EVERY
        local stats = Zombies.stats
        Host.log(string.format("%.0f s in: %d zombies, %d turned, %d evolved, %d people killed", Game.now - started_at, #Zombies.list, stats.turned, stats.evolved, stats.killed))
    end
    if Game.now >= next_scan then
        next_scan = Game.now + SCAN_EVERY
        Zombies.scan(player)
        run("scanned", player)
    end
    if Outbreak.phase ~= "off" and Game.now >= next_think then
        next_think = Game.now + THINK_EVERY
        Zombies.think(player)
        run("thought", player)
    end
end

return Outbreak

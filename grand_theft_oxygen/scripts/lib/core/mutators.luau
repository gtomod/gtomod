-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Runs the mutators listed in mutators.luau: a switch in the panel for each, and only while a mode is on.

local Events = require("@/core/events")
local Host = require("@/host")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/rules")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")

export type Mutator = {
    key: string,
    name: string,
    set: string,
    help: string,
    easy: boolean?,
    daily_in: { string }?,
    not_with: string?,
    options: (() -> { string })?,
    picks: string?, -- with options: the setting that the pick stands in for
    rules: { [string]: (any) -> any }?,
    load: (() -> any)?,
    does: any?, -- what its file returned
}

local Mutators = {}

Mutators.list = {} :: { Mutator }

local PREFIX = "mut_"
local on: { [Mutator]: boolean } = {}

function Mutators.setting(m: Mutator): string
    return PREFIX .. m.key
end

local function first_option(m: Mutator): string
    return (m.options :: () -> { string })()[1]
end

-- Whether it is switched on, for the next game or this one.
function Mutators.wanted(m: Mutator): boolean
    local value = Settings.values[Mutators.setting(m)]
    return if m.options ~= nil then value ~= first_option(m) else value == true
end

-- "Big heads", or "Everyone is Gator Gus".
function Mutators.title(m: Mutator): string
    return if m.options ~= nil then m.name .. " " .. Settings.values[Mutators.setting(m)] else m.name
end

-- What is on right now, or picked for the next game.
function Mutators.titles(): { string }
    local names = {}
    for _, m in Mutators.list do
        if Mutators.wanted(m) then
            table.insert(names, Mutators.title(m))
        end
    end
    return names
end

local function run(m: Mutator, what: string, ...: any)
    local fn = if m.does ~= nil then m.does[what] else nil
    if fn ~= nil then
        local ran, problem = pcall(fn, ...)
        if not ran then
            Host.problem(string.format("the mutator '%s' failed: %s", m.name, tostring(problem)))
            if what == "tick" then
                m.does.tick = nil
            end
        end
    end
end

-- Brings what is on in line with the switches. All of it is off when no mode is running.
local function sync(running: boolean)
    local twists = {}
    for _, m in Mutators.list do
        local want = running and Mutators.wanted(m)
        if want ~= (on[m] == true) then
            on[m] = want
            Host.log(string.format("mutator: %s %s", Mutators.title(m), if want then "on" else "off"))
            run(m, if want then "start" else "stop")
        end
        if want then
            if m.easy then
                Score.easy = true
            end
            if m.rules ~= nil then
                table.insert(twists, m.rules)
            end
            if m.picks ~= nil then
                local pick = Settings.values[Mutators.setting(m)]
                table.insert(twists, {
                    [m.picks] = function()
                        return pick
                    end,
                })
            end
        end
    end
    Rules.twist(twists)
end

local ok, listed = pcall(require, "@/mutators")
if not ok or type(listed) ~= "table" then
    Host.problem("mutators.luau is broken, so there are none: " .. tostring(listed))
    listed = {}
end
for _, entry in listed :: any do
    local m = table.clone(entry) :: Mutator
    if m.load ~= nil then
        local loaded, does = pcall(m.load)
        if not loaded or type(does) ~= "table" then
            Host.problem(string.format("the mutator '%s' did not load: %s", m.name, tostring(does)))
            continue
        end
        m.does = does
    end
    local spec = { tab = m.set .. " twists", key = Mutators.setting(m), label = m.name, help = m.help } :: any
    if m.options ~= nil then
        spec.options = m.options()
        spec.default = spec.options[1]
        Settings.choice(spec)
    else
        spec.default = false
        Settings.switch(spec)
    end
    table.insert(Mutators.list, m)
    Settings.on_change(spec.key, function()
        if Outbreak.phase ~= "off" then
            sync(true)
        end
    end)
end

Events.on("starting", function()
    sync(true)
end)
Events.on("ended", function()
    sync(false)
end)
Events.on("unload", function()
    sync(false)
end)
Events.on("tick", function(step)
    if Outbreak.phase == "off" then
        return
    end
    for _, m in Mutators.list do
        if on[m] then
            run(m, "tick", step)
        end
    end
end)
Events.on("result", function(result)
    if Score.easy or Score.practice then
        result.uncounted = true
        result.new_best = false
    end
end)

return Mutators

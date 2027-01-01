-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The line to Grand Theft Oxygen, which is a mod of its own. Each of the two says things as a list whose first entry is a word.
-- Neither does anything while the other one speaks: what is heard waits for the next frame.
--
-- From us:    here <number> <letter> <run>    once a second. <run> changes when we start anew
--             pages <list> <last>             our settings, which show up in its panel. In a few parts
--             looks <by key>                  labels and live lines, as they are now
--             is <state> <slot>               as in link.luau
--             fire <what> ...                 as Link.on has it
--             bodies <options>                how it shows friends
--             say, warn <text>                on the screen
--             type <key> <text> <longest> <title>  let the player type something
--             bots <how many> <what they do>, bot <which> <what it hears>
--             door <name> <how many more>     somebody waits to be let in; "" for nobody
--             ask <about> <words>             something to read first: title, help, yes and no
--             go                              take the player to a friend
--             bye
-- From them:  gto <number> <letter>           the answer to `here`
--             pages                           please send them
--             set <key> <value>, press <key>  what the player does on our pages
--             typed <key> <text>              what the player typed; without a text there is nothing to type with
--             answer <about> <yes>            to ask
--             share, tell, leave, bot         as in link.luau

local Host = require("@/host")
local Version = require("@/version")

local UP, DOWN = "gto.multi.up", "gto.multi.down"
local EVERY = 1.0
local ALONE = 20.0 -- seconds without an answer, and it is written to the log

local Gto = {}
Gto.fits = false -- it is there, and the same version

local handlers: { [string]: (...any) -> () } = {}
local heard: { any } = {}
local run = 0
local next_here, waited, told = 0.0, 0.0, ""

function Gto.on(what: string, fn: (...any) -> ())
    handlers[what] = fn
end

function Gto.say(...: any)
    Host.tell(UP, { ... })
end

handlers.gto = function(number: any, letter: any)
    local other = tostring(number) .. tostring(letter)
    local fits = number == Version.number and letter == Version.letter
    if told ~= other then
        told = other
        if fits then
            Host.log("Grand Theft Oxygen is here, version " .. other)
        else
            Host.problem(string.format("Grand Theft Oxygen is version %s, this is for %d%s. Take both from the same download", other, Version.number, Version.letter))
        end
    end
    Gto.fits = fits
end

Host.hear(DOWN, function(message: any)
    if type(message) == "table" and type(message[1]) == "string" and #heard < 2000 then
        table.insert(heard, message)
    end
end)

function Gto.tick(step: number)
    if #heard > 0 then
        local now = heard
        heard = {}
        for _, message in now do
            local fn = handlers[message[1]]
            if fn ~= nil and (Gto.fits or message[1] == "gto") then
                local ok, problem = pcall(fn, message[2], message[3], message[4])
                if not ok then
                    Host.problem(string.format("'%s' failed: %s", message[1], tostring(problem)))
                end
            end
        end
    end
    if told == "" and waited < ALONE then
        waited += step
        if waited >= ALONE then
            Host.log(string.format("Grand Theft Oxygen does not answer. This needs its version %d%s, switched on", Version.number, Version.letter))
        end
    end
    next_here -= step
    if next_here <= 0 then
        next_here = EVERY
        if run == 0 then
            local ok, now = pcall(function(): number
                return vise.time.clock()
            end)
            run = 1 + (if ok and type(now) == "number" then math.floor(now * 1000) % 1000000000 else math.random(1, 1000000000))
        end
        Gto.say("here", Version.number, Version.letter, run)
    end
end

return Gto

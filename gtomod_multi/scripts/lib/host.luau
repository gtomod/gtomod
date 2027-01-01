-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What we take from VISE.

local Host = {}

local LONGEST = 235 -- VISE cuts a line in vise.log off after 256 characters
local SAME = 3
local times: { [string]: number } = {}

function Host.log(text: string)
    vise.log("gto co-op: " .. string.sub(text, 1, LONGEST))
    Host.tell("gto.coop", "log co-op mod: " .. (string.gsub(string.gsub(string.sub(text, 1, 800), '[^ -~]', "'"), '["\\]', "'"))) -- our own log, coop_log.h
end

-- For something that went wrong. The same thing over and over is written a few times only.
function Host.problem(text: string)
    local count = (times[text] or 0) + 1
    times[text] = count
    if count <= SAME then
        Host.log("PROBLEM: " .. text .. if count == SAME then " (again; no more lines about this)" else "")
    end
end

function Host.load(key: string): any
    local ok, value = pcall(vise.storage.get, key)
    return if ok then value else nil
end

function Host.save(key: string, value: any)
    pcall(vise.storage.set, key, value)
end

-- To our plugin (a text) and to Grand Theft Oxygen (a table), over VISE's events. Nobody hears it when there is none.
function Host.tell(name: string, what: any)
    local ok, problem = pcall(vise.events.emit, name, what)
    if not ok then
        Host.problem(string.format("%s could not be told %s: %s", name, if type(what) == "table" then tostring(what[1]) else "something", tostring(problem)))
    end
end

function Host.hear(name: string, fn: (any) -> ())
    local ok, problem = pcall(vise.events.on, name, fn)
    if not ok then
        Host.problem("cannot listen for " .. name .. ": " .. tostring(problem))
    end
end

return Host

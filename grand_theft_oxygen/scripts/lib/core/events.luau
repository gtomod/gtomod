-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What add-ons can listen for. docs/ADDONS.md lists the events.

local Host = require("@/host")

local Events = {}

local handlers: { [string]: { (...any) -> () } } = {}
local from: { [any]: string } = {} -- the file and line each one is in
local strikes: { [any]: number } = {}

local FAILS, RESTS = 4, 5 -- times until it is dropped, and seconds in between
local failed: { [any]: number } = {}
local rests: { [any]: number } = {} -- until when
local clock = 0.0

local running: { name: string, fn: any }? = nil

function Events.on(name: string, fn: (...any) -> ())
    local list = handlers[name] or {}
    handlers[name] = list
    table.insert(list, fn)
    -- VISE has no `debug`, but an error made to look like the caller's starts with its file and line.
    local _, where = pcall(error, "", 3)
    from[fn] = string.match(tostring(where), "lib/(.-%.luau:%d+)") or tostring(where)
end

-- Set by modes/testing.luau, which says it on the screen while the testing tools are on.
function Events.on_trouble() end

local function drop(name: string, fn: any)
    local list = handlers[name]
    local at = table.find(list, fn)
    if at ~= nil then
        table.remove(list, at)
    end
end

-- A handler that fails is logged and rests for a while, so one broken add-on cannot stop the mod. What went wrong is often over
-- then, such as a body whose bones the game had lost. One that fails again and again is dropped.
-- In three parts, 1 to 3, when there is too much of it for one go. `whole` is what the first one gave back.
local PARTS = { 0.0, 0.227, 0.358, 1.0 } -- of the list: the dear ones stand early in it. Measured with 150 zombies
function Events.fire_tick(step: number, part: number, whole: { any }?): { any }
    local list = whole or table.clone(handlers.tick or {})
    local from_here, to_there = math.floor(#list * PARTS[part] + 0.5) + 1, math.floor(#list * PARTS[part + 1] + 0.5)
    Events.run_all("tick", table.move(list, from_here, to_there, 1, {}), if part == 1 then step else 0, step)
    return list
end

function Events.fire(name: string, ...: any)
    local list = handlers[name]
    if list ~= nil then
        Events.run_all(name, table.clone(list), if name == "tick" then (...) or 0 else 0, ...)
    end
end

function Events.run_all(name: string, list: { any }, passed: number, ...: any)
    clock += passed
    for _, fn in list do
        if rests[fn] ~= nil then
            if clock < rests[fn] then
                continue
            end
            rests[fn] = nil
            Host.log(string.format("%s is tried again on '%s'", from[fn] or "an add-on", name))
        end
        local outer = running
        running = { name = name, fn = fn }
        local ok, problem = pcall(fn, ...)
        if not ok then
            -- When it took too many steps, the next line already fails as well, and `running` still says who it was.
            failed[fn] = (failed[fn] or 0) + 1
            local over = failed[fn] >= FAILS
            Host.problem(string.format("%s failed on '%s' and %s: %s", from[fn] or "an add-on", name, if over then "was dropped" else string.format("rests for %d seconds", RESTS), tostring(problem)))
            if over then
                drop(name, fn)
            else
                rests[fn] = clock + RESTS
            end
            Events.on_trouble()
        end
        running = outer
    end
end

-- After VISE has stopped the mod in the middle of a frame: says which add-on was at it. The second time that is
-- the same one, it is dropped.
function Events.stopped()
    if running == nil then
        return
    end
    local name, fn = running.name, running.fn
    running = nil
    strikes[fn] = (strikes[fn] or 0) + 1
    Host.problem(string.format("it was in %s, on '%s'%s", from[fn] or "an add-on", name, if strikes[fn] > 1 then ", which is now dropped" else ""))
    if strikes[fn] > 1 then
        drop(name, fn)
    end
end

return Events

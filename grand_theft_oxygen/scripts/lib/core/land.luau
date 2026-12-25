-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Your horde's land. Every bite while you are the zombie claims a circle around it. What you own is counted on the squares of
-- core/land_map.luau, by district and for all of Leonida, and it is still yours the next time you play. Squares where two
-- circles overlap count once.
--
-- Free roam plays for land too, with a store and numbers of its own: see `Way`.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Map = require("@/core/land_map")
local Notices = require("@/ui/notices")
local Settings = require("@/core/settings")

local TAB = "Your zombie"
local MOST = 600 -- circles that are remembered; that fits in the store many times over
local SAME_PLACE = 0.3 -- of a circle: a bite this close to its middle renews it
local SMALLEST = 60 -- metres; one that has shrunk to this is gone
local STAY_NEAR = 300.0 -- metres from the edge of a circle within which it does not shrink
local LOADS = 6 -- circles a frame when a game starts
local FADES = 6 -- circles a frame when they shrink
local BAND = 100 -- metres; how finely the closest circles are told apart
local LOOKS_EVERY = 3.0 -- seconds between looks at which circles are on the map
local DRAWS = 8 -- how many go on or off the map in a frame
local SAVES_EVERY = 20.0
local STEPS = { 25, 50, 75, 100 } -- percent of a district worth a word
local SURE_FOR = 5.0

Settings.switch({ tab = TAB, key = "land", label = "Own the land", help = "Every bite of yours or your horde's claims the land around it.", default = true })
Settings.number({ tab = TAB, key = "land_radius", label = "A bite claims", help = "In every direction.", unit = " m", default = 200, min = 100, max = 500, step = 50, presets = { 100, 200, 300, 500 } })
Settings.number({ tab = TAB, key = "land_air", label = "Air lasts longer on it", help = "How much slower you run out on your own land.", unit = "%", default = 40, min = 0, max = 90, step = 10, presets = { 0, 20, 40, 60 } })
Settings.number({ tab = TAB, key = "land_fades", label = "Fresh air takes it back", help = "How much the circles shrink every minute while you are far away. 0 is never.", unit = " m", default = 0, min = 0, max = 50, step = 5, presets = { 0, 5, 10, 20 } })
Settings.switch({ tab = TAB, key = "land_keep", label = "Keep it between games", help = "Off starts every game with nothing, and leaves what you had alone.", default = true })
Settings.number({ tab = TAB, key = "land_marks", label = "How many on the map", help = "Circles of your land, the closest ones. 0 is none.", default = 40, min = 0, max = 100, step = 10, presets = { 0, 20, 40, 100 } })

-- How land is played for in this game.
export type Way = {
    key: string, -- where it is saved
    on: boolean,
    keep: boolean,
    radius: () -> number,
    fades: () -> number, -- metres a minute
    marks: () -> number,
    says: (string, number) -> string, -- the district and how much of it, in percent
}

type Circle = { x: number, y: number, r: number, mark: number? }

local cfg = Settings.values
local marks = Host.new_map_marks()
local circles: { Circle } = {}
local covered: { [number]: number } = {} -- how many circles are over a square
local mine: { [string]: number } = {} -- squares of a district that are yours, by its letter
local all_mine, all_squares = 0, 0
local to_load: { Circle } = {}
local running = false
local changed = false
local next_look, next_save, next_fade = 0.0, 0.0, 0.0
local fading = 0 -- the circle to look at next, while they shrink
local clock = 0.0 -- also goes on while the settings are open
local sure_until = -1.0
local practice = false
local YOURS: Way = {
    key = "land",
    on = true,
    keep = true,
    radius = function()
        return cfg.land_radius
    end,
    fades = function()
        return cfg.land_fades
    end,
    marks = function()
        return cfg.land_marks
    end,
    says = function(name, percent)
        return if percent >= 100 then string.format("All of %s belongs to your horde", name) else string.format("Your horde owns %d%% of %s", percent, name)
    end,
}
local way = YOURS

for _, d in Map.districts :: any do
    all_squares += d.cells
end

local Land = {}

local function letter_at(column: number, row: number): string?
    local line = (Map.rows :: any)[row + 1]
    if line == nil or column < 0 or column >= #line then
        return nil
    end
    local letter = string.sub(line, column + 1, column + 1)
    return if letter ~= "." then letter else nil
end

local function square(x: number, y: number): (number, number)
    return math.floor((x - Map.west) / Map.size), math.floor((y - Map.south) / Map.size)
end

-- Counts the squares under a circle in, or out with -1. Returns how many became yours or stopped being so.
local function count(c: Circle, by: number): number
    local n = 0
    local left, low = square(c.x - c.r, c.y - c.r)
    local right, top = square(c.x + c.r, c.y + c.r)
    for row = low, top do
        for column = left, right do
            local dx = Map.west + (column + 0.5) * Map.size - c.x
            local dy = Map.south + (row + 0.5) * Map.size - c.y
            local letter = if dx * dx + dy * dy <= c.r * c.r then letter_at(column, row) else nil
            if letter ~= nil then
                local key = row * 1000 + column
                local before = covered[key] or 0
                local after = math.max(0, before + by)
                covered[key] = if after > 0 then after else nil
                if (before == 0) ~= (after == 0) then
                    n += 1
                    mine[letter] = (mine[letter] or 0) + by
                    all_mine += by
                end
            end
        end
    end
    return n
end

local function unmark(c: Circle)
    if c.mark ~= nil then
        marks:remove_blip(c.mark)
        c.mark = nil
    end
end

local function drop(i: number)
    count(circles[i], -1)
    unmark(circles[i])
    table.remove(circles, i)
end

local function resize(c: Circle, r: number)
    count(c, -1)
    unmark(c)
    c.r = r
    count(c, 1)
end

-- As text: x, y and the size in tens of metres.
local function save()
    if not changed or not way.keep or practice or #to_load > 0 then
        return
    end
    changed = false
    local parts = {}
    for _, c in circles do
        table.insert(parts, string.format("%d,%d,%d", math.round(c.x / 10), math.round(c.y / 10), math.round(c.r / 10)))
    end
    if not Host.save(way.key, table.concat(parts, ";")) then
        Host.log("land: there is no room to save it")
    end
end

local function forget()
    for _, c in circles do
        unmark(c)
    end
    table.clear(circles)
    table.clear(covered)
    table.clear(mine)
    table.clear(to_load)
    all_mine, fading = 0, 0
end

function Land.start(only_a_test: boolean, other: Way?)
    forget()
    YOURS.on, YOURS.keep = cfg.land, cfg.land_keep
    way = other or YOURS
    running, practice, changed = way.on, only_a_test, false
    next_look, next_save, next_fade = 0, Game.now + SAVES_EVERY, Game.now + 60
    local text = if running and way.keep then Host.load(way.key) else nil
    if type(text) == "string" then
        for x, y, r in string.gmatch(text, "(%-?%d+),(%-?%d+),(%d+)") do
            if #to_load < MOST then
                table.insert(to_load, { x = tonumber(x) :: number * 10, y = tonumber(y) :: number * 10, r = tonumber(r) :: number * 10 })
            end
        end
        Host.log(string.format("land: %d circles from before", #to_load))
    end
end

function Land.stop()
    if running then
        save()
        running = false
        Host.log(string.format("land: %d circles, %d of %d squares", #circles, all_mine, all_squares))
    end
    for _, c in circles do
        unmark(c)
    end
end

-- Whether land is played for in this game.
function Land.on(): boolean
    return running
end

-- The district at a place and how much of it is yours, in percent. Nothing out in the wild or at sea.
function Land.district(x: number, y: number): (string?, number)
    local letter = letter_at(square(x, y))
    if letter == nil then
        return nil, 0
    end
    local d = (Map.districts :: any)[letter]
    return d.name, (mine[letter] or 0) / d.cells * 100
end

-- False until everything from earlier games is back.
function Land.ready(): boolean
    return #to_load == 0
end

-- The district to win next: this one, or if that much of it is yours already, or there is none here, the closest one of
-- which it is not. Returns its name, how much of it is yours, its middle and whether you are in it. Nothing when all are won.
function Land.aim(x: number, y: number, goal: number): (string?, number, number, number, boolean)
    local here = letter_at(square(x, y))
    if here ~= nil then
        local d = (Map.districts :: any)[here]
        local percent = (mine[here] or 0) / d.cells * 100
        if percent < goal then
            return d.name, percent, d.x, d.y, true
        end
    end
    local best, closest = nil, math.huge
    for letter, d in Map.districts :: any do
        local away = (d.x - x) ^ 2 + (d.y - y) ^ 2
        if letter ~= here and away < closest and (mine[letter] or 0) / d.cells * 100 < goal then
            best, closest = letter, away
        end
    end
    if best == nil then
        return nil, 100, 0, 0, false
    end
    local d = (Map.districts :: any)[best]
    return d.name, (mine[best] or 0) / d.cells * 100, d.x, d.y, false
end

-- How much of a district is yours, by its name.
function Land.percent(name: string): number
    for letter, d in Map.districts :: any do
        if d.name == name then
            return (mine[letter] or 0) / d.cells * 100
        end
    end
    return 0
end

-- How many districts are won, and how many there are.
function Land.districts(goal: number): (number, number)
    local won, all = 0, 0
    for letter, d in Map.districts :: any do
        all += 1
        won += if (mine[letter] or 0) / d.cells * 100 >= goal then 1 else 0
    end
    return won, all
end

-- How much of Leonida is yours, in percent.
function Land.share(): number
    return all_mine / all_squares * 100
end

-- For a card: whole numbers, but a little is never shown as nothing, nor nearly all as all.
function Land.words(percent: number): string
    if percent > 0 and percent < 1 then
        return string.format("%.1f%%", math.max(0.1, percent))
    end
    return string.format("%d%%", math.floor(percent + 1e-6))
end

function Land.owns(x: number, y: number): boolean
    if not running then
        return false
    end
    local column, row = square(x, y)
    if covered[row * 1000 + column] ~= nil then
        return true
    elseif letter_at(column, row) ~= nil then
        return false
    end
    for _, c in circles do -- out in the wild there are no squares
        if (c.x - x) ^ 2 + (c.y - y) ^ 2 < c.r * c.r then
            return true
        end
    end
    return false
end

-- Somebody was bitten here. Returns how many squares that won.
function Land.claim(x: number, y: number): number
    if not running then
        return 0
    end
    local radius = way.radius()
    local letter = letter_at(square(x, y))
    local before = if letter ~= nil then mine[letter] or 0 else 0
    local new = 0
    local renewed = false
    for _, c in circles do
        if (c.x - x) ^ 2 + (c.y - y) ^ 2 < (radius * SAME_PLACE) ^ 2 then
            renewed = true
            if c.r < radius then
                local had = all_mine
                resize(c, radius)
                new = all_mine - had
                changed = true
            end
            break
        end
    end
    if not renewed then
        local c: Circle = { x = x, y = y, r = radius }
        new = count(c, 1)
        if new == 0 and letter ~= nil then
            count(c, -1) -- all of it is yours already
            return 0
        end
        table.insert(circles, c)
        changed = true
        if #circles > MOST then
            local least = 1
            for i = 2, #circles - 1 do
                if circles[i].r < circles[least].r then
                    least = i
                end
            end
            drop(least)
        end
    end
    next_look = math.min(next_look, Game.now + 0.3)
    if letter ~= nil and new > 0 then
        local d = (Map.districts :: any)[letter]
        local was, now = before / d.cells * 100, (mine[letter] or 0) / d.cells * 100
        for i = #STEPS, 1, -1 do
            if was < STEPS[i] and now >= STEPS[i] then
                Notices.say(way.says(d.name, math.floor(now)))
                Events.fire("land", d.name, STEPS[i])
                break
            end
        end
    end
    return new
end

-- Takes back circles over this place, a few at a time. Returns how many that were; none means that all are gone.
function Land.take_back(x: number, y: number): number
    local n = 0
    for i = #circles, 1, -1 do
        local c = circles[i]
        if (c.x - x) ^ 2 + (c.y - y) ^ 2 < c.r * c.r then
            drop(i)
            n += 1
            if n >= FADES then
                break
            end
        end
    end
    changed = changed or n > 0
    return n
end

function Land.circles(): number
    return #circles + #to_load
end

-- The closest circle: its middle, and how far its edge is, which is below 0 inside it.
function Land.closest(x: number, y: number): (number?, number, number)
    local best, away = nil, math.huge
    for _, c in circles do
        local d = math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) - c.r
        if d < away then
            best, away = c, d
        end
    end
    if best == nil then
        return nil, 0, 0
    end
    return best.x, best.y, away
end

-- One more circle at the edge of a random one, on land and at least so many metres from you. True when there was room.
function Land.grow(px: number, py: number, away: number): boolean
    if not running or #to_load > 0 or #circles == 0 or #circles >= MOST then
        return false
    end
    local c = circles[math.random(#circles)]
    local turn = math.random() * math.pi * 2
    local x, y = c.x + math.cos(turn) * c.r, c.y + math.sin(turn) * c.r
    if letter_at(square(x, y)) == nil or (x - px) ^ 2 + (y - py) ^ 2 < away * away then
        return false
    end
    return Land.claim(x, y) > 0
end

local FULL_AT = 0.95 -- of the circles there can be; from there on they get larger instead
local WIDER, WIDEST = 50.0, 1200.0 -- metres
local LANDS = 500.0 -- metres, of one that comes down far from all others then
local MISSES = 10 -- in a row, and it looks for a square that is left
local FAR = 0.04 -- of the time it turns up somewhere else entirely
local SQUARES_A_LOOK = 200
local misses = 0
local cursor = 0

local function too_close(x: number, y: number, r: number, px: number, py: number, away: number): boolean
    return (x - px) ^ 2 + (y - py) ^ 2 < (away + r) ^ 2
end

-- The next square that nobody holds, a few at a time from where it looked last.
local function free_square(): (number?, number)
    local rows = Map.rows :: any
    local wide = #rows[1]
    if cursor == 0 then
        cursor = math.random(#rows * wide)
    end
    for _ = 1, SQUARES_A_LOOK do
        cursor = cursor % (#rows * wide) + 1
        local row, column = (cursor - 1) // wide, (cursor - 1) % wide
        if covered[row * 1000 + column] == nil and letter_at(column, row) ~= nil then
            return Map.west + (column + 0.5) * Map.size, Map.south + (row + 0.5) * Map.size
        end
    end
    return nil, 0
end

local function widen(c: Circle, r: number, px: number, py: number, away: number): number
    if r <= c.r or r > WIDEST or too_close(c.x, c.y, r, px, py, away) then
        return 0
    end
    local had = all_mine
    resize(c, r)
    changed = true
    return all_mine - had
end

-- A large piece at once, for the test runs.
function Land.flood(x: number, y: number, r: number)
    if running and #to_load == 0 and #circles < MOST then
        local c: Circle = { x = x, y = y, r = r }
        count(c, 1)
        table.insert(circles, c)
        next_look = math.min(next_look, Game.now + 0.3)
    end
end

-- The smallest circle goes, for a large one here. By then most of the small ones lie under others.
local function move_smallest(x: number, y: number): number
    local least = 1
    for i, c in circles do
        if c.r < circles[least].r then
            least = i
        end
    end
    local had = all_mine
    drop(least)
    Land.flood(x, y, LANDS)
    changed = true
    return all_mine - had
end

-- Like `grow`, but it goes on until all of Leonida is taken. Returns how many squares that won.
function Land.overrun(px: number, py: number, away: number): number
    if not running or #to_load > 0 or #circles == 0 then
        return 0
    end
    local full = #circles >= MOST * FULL_AT
    local won = 0
    if misses >= MISSES or math.random() < FAR then
        local x, y = free_square()
        if x ~= nil and not full and not too_close(x, y, 0, px, py, away) then
            won = Land.claim(x, y)
        elseif x ~= nil and full then
            local best, closest = nil, math.huge
            for _, c in circles do
                local d = (c.x - x) ^ 2 + (c.y - y) ^ 2
                if d < closest then
                    best, closest = c, d
                end
            end
            won = widen(best :: any, math.sqrt(closest) + Map.size, px, py, away)
            if won == 0 and not too_close(x, y, LANDS, px, py, away) then -- too far off for that
                won = move_smallest(x, y)
            end
        end
    elseif full then
        local c = circles[math.random(#circles)]
        won = widen(c, c.r + WIDER, px, py, away)
    else
        local had = all_mine
        Land.grow(px, py, away)
        won = all_mine - had
    end
    misses = if won > 0 then math.max(0, misses - 1) else misses + 1
    return won
end

function Land.squares(): number
    return all_squares
end

-- Everything goes, also what was saved.
function Land.lose_all()
    forget()
    changed = false
    if way.keep and not practice then
        Host.save(way.key, "")
    end
end

-- Puts the closest circles on the map. Counted in bands of distance, because sorting hundreds takes too long for a frame.
local function draw(px: number, py: number, pz: number)
    local band: { [Circle]: number } = {}
    local in_band: { [number]: number } = {}
    for _, c in circles do
        local b = math.floor(math.sqrt((c.x - px) ^ 2 + (c.y - py) ^ 2) / BAND)
        band[c] = b
        in_band[b] = (in_band[b] or 0) + 1
    end
    local last, total = -1, 0
    for b = 0, 300 do
        total += in_band[b] or 0
        if total > way.marks() then
            break
        end
        last = b
    end
    local spare = way.marks() - (total - (in_band[last + 1] or 0)) -- for some of the band after that
    local done = 0
    for _, c in circles do
        local shown = band[c] <= last
        if band[c] == last + 1 and spare > 0 then
            spare -= 1
            shown = true
        end
        if shown == (c.mark ~= nil) then
            continue
        elseif done >= DRAWS then
            next_look = Game.now -- the rest in the next frame
            return
        end
        done += 1
        if shown then
            c.mark = marks:add_radius_blip(c.x, c.y, pz, c.r)
        else
            unmark(c)
        end
    end
end

-- A few circles a frame, from the last to the first.
local function fade(px: number, py: number)
    for _ = 1, FADES do
        local c = circles[fading]
        if c == nil then
            fading = 0
            return
        end
        if math.sqrt((c.x - px) ^ 2 + (c.y - py) ^ 2) - c.r > STAY_NEAR then
            changed = true
            if c.r - way.fades() <= SMALLEST then
                drop(fading)
            else
                resize(c, c.r - way.fades())
            end
        end
        fading -= 1
    end
end

-- Every frame while you are the zombie.
function Land.tick(player: string)
    if not running then
        return
    end
    for _ = 1, math.min(LOADS, #to_load) do
        local c = table.remove(to_load) :: Circle
        table.insert(circles, c)
        count(c, 1)
    end
    if #to_load > 0 then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOKS_EVERY
        draw(x, y, z)
    end
    if Game.now >= next_fade then
        next_fade = Game.now + 60
        fading = if way.fades() > 0 then #circles else 0
    end
    if fading > 0 then
        fade(x, y)
    end
    if Game.now >= next_save then
        next_save = Game.now + SAVES_EVERY
        save()
    end
end

Settings.action({
    tab = TAB,
    key = "land_reset",
    label = "Give all land back",
    help = "Your horde starts again with nothing. Press it twice.",
    run = function()
        if clock > sure_until then
            sure_until = clock + SURE_FOR
            Notices.say("Press again to give all your land back")
            return
        end
        sure_until = -1
        if way == YOURS then
            forget()
        end
        Host.save("land", "")
        Notices.say("Your horde owns nothing now")
    end,
})
Settings.on_change("circle_color", function()
    for _, c in circles do
        unmark(c)
    end
    next_look = 0
end)
Events.on("tick", function(step)
    clock += step
    marks:tick()
end)
Events.on("unload", function()
    marks:cleanup()
end)

return Land

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The smaller add-ons in one file, because VISE takes 256 files at most.

local parts: { [string]: () -> any } = {}
local made: { [string]: any } = {}

parts["core/room"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Whether a vehicle has room where it is to be put. It feels along and across the place at the height of a bumper and of a
-- windscreen. When something stands there it takes another spot close by, best one that you don't look at. Only when there is
-- none do parked cars go, and it waits for those that drive past. core/vehicles asks before it makes any vehicle.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Spots = require("@/core/joined_2")("core/spots")

local BESIDE, BEFORE = 0.3, 1.0 -- metres that stay free at the sides and at the ends
local HEIGHTS = { 0.45, 1.1 }
local ACROSS_AT = 0.7 -- how high it feels from side to side
local LONG, BROAD = { 3.5, 14.0 }, { 1.6, 3.2 } -- metres that a vehicle can be
local STEEP = 1.2 -- metres that the ground may differ under an end
local FROM_YOU = 2.5 -- metres between you and it
local UNSEEN_FROM = 90.0 -- metres from which it may appear before your eyes
local LOOK_AWAY = 2.5 -- seconds it waits for you to look somewhere else
local PARKED_AFTER, DRIVEN_AFTER = 1.0, 6.0 -- seconds until those in the way are taken away
local GIVES_UP = 9.0
local ROUND_EVERY = 0.5

export type Wish = { within: number, clear: boolean, must: boolean }

local Room = {}

local function feel(player: string, ax: number, ay: number, az: number, bx: number, by: number, bz: number): (boolean, string?)
    local test = Game.call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, -1, player, 7)
    if type(test) ~= "number" or test == 0 then
        return false, nil
    end
    local hit, at, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
    if Game.call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", test, hit, at, normal, entity, false) ~= 2 or buffer.readi32(hit, 0) == 0 then
        return false, nil
    end
    return true, buffer.readstring(entity, 0, 16)
end

local function is_vehicle(handle: string?): boolean
    return handle ~= nil and Game.exists(handle) and Game.call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", handle) == true
end

local function is_somebody(handle: string?): boolean
    return handle ~= nil and Game.exists(handle) and Game.call("ENTITY::IS_ENTITY_A_PED", "h->b", handle) == true
end

-- What stands there: "free", "solid" for a wall or a slope, "busy" with the vehicles that it found, or "both". `but` is one that does
-- not count.
function Room.look(x: number, y: number, z: number, heading: number, long: number, broad: number, but: string?): (string, { string })
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h") or Game.NOBODY
    local fx, fy = -math.sin(heading), math.cos(heading)
    local ahead, aside = long / 2 + BEFORE, broad / 2 + BESIDE
    local px, py, pz = Game.position(player)
    local found: { string } = {}
    local busy = false
    if px ~= nil and math.abs(pz - z) < 6 and not (but ~= nil and Game.in_vehicle(player)) then
        local dx, dy = px - x, py - y
        if math.abs(dx * fx + dy * fy) < long / 2 + FROM_YOU and math.abs(dx * fy - dy * fx) < broad / 2 + FROM_YOU then
            busy = true
        end
    end
    local front = Spots.under(x + fx * ahead, y + fy * ahead, z + 2) or z
    local back = Spots.under(x - fx * ahead, y - fy * ahead, z + 2) or z
    if math.abs(front - z) > STEEP or math.abs(back - z) > STEEP then
        return "solid", found
    end
    local solid = false
    local function line(ax: number, ay: number, az: number, bx: number, by: number, bz: number)
        local hit, handle = feel(player, ax, ay, az, bx, by, bz)
        if not hit or (but ~= nil and handle == but) then
            return
        end
        if is_vehicle(handle) then
            busy = true
            if table.find(found, handle :: string) == nil then
                table.insert(found, handle :: string)
            end
        elseif is_somebody(handle) then
            busy = true
        else
            solid = true
        end
    end
    local lines = math.ceil(aside * 2 / 0.5)
    for i = 0, lines do
        local off = -aside + i * aside * 2 / lines
        local ox, oy = x + fy * off, y - fx * off
        for _, up in HEIGHTS do
            line(ox - fx * ahead, oy - fy * ahead, back + up, ox + fx * ahead, oy + fy * ahead, front + up)
        end
    end
    local rows = math.ceil(ahead * 2 / 1.4)
    for i = 0, rows do -- one that begins inside of something does not feel it, so from side to side too
        local share = i / rows
        local along = -ahead + share * ahead * 2
        local mx, my, mz = x + fx * along, y + fy * along, back + (front - back) * share + ACROSS_AT
        line(mx - fy * aside, my + fx * aside, mz, mx + fy * aside, my - fx * aside, mz)
    end
    return if solid and busy then "both" elseif solid then "solid" elseif busy then "busy" else "free", found
end

local function unseen(x: number, y: number, z: number, long: number): boolean
    local px, py = Game.position(Game.call("PLAYER::PLAYER_PED_ID", "->h") or Game.NOBODY)
    return px == nil or Game.distance(x, y, 0, px, py, 0) > UNSEEN_FROM or Game.call("CAMERA::IS_SPHERE_VISIBLE", "v3,f32->b", x, y, z + 1, long / 2) ~= true
end

-- How long and how broad a model is, from its two corners.
function Room.size(low: buffer, high: buffer): (number, number)
    return math.clamp(buffer.readf32(high, 4) - buffer.readf32(low, 4), LONG[1], LONG[2]), math.clamp(buffer.readf32(high, 0) - buffer.readf32(low, 0), BROAD[1], BROAD[2])
end

local function on_road(x: number, y: number, z: number): boolean
    return Game.call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z) == true
end

-- The spots to try, the wished one first: further along the same street, then at the side of others close by. The last ones
-- are looked up only when it comes to them.
local function spots_for(o: any, within: number, long: number, floor: number): { any }
    local list: { any } = { { x = o.x, y = o.y, z = floor, heading = o.heading } }
    local fx, fy = -math.sin(o.heading), math.cos(o.heading)
    local road = on_road(o.x, o.y, floor)
    local step = long + 1.5
    for i = 1, math.floor(within / step) do
        for _, way in { 1, -1 } do
            table.insert(list, function(): any
                local x, y = o.x + fx * step * i * way, o.y + fy * step * i * way
                local ground = Spots.under(x, y, floor + 3)
                if (ground ~= nil and math.abs(ground - floor) > 2) or (road and not on_road(x, y, ground or floor)) then
                    return nil
                end
                return { x = x, y = y, z = ground or floor, heading = o.heading }
            end)
        end
    end
    if within >= 15 then
        for i = 0, 3 do
            table.insert(list, function(): any
                local turn = o.heading + i * math.pi / 2
                local x, y, z, heading = Spots.parking(o.x + math.cos(turn) * within * 0.7, o.y + math.sin(turn) * within * 0.7, floor, within * 0.7)
                if x == nil or math.abs(z - floor) > 5 or Game.distance(x, y, 0, o.x, o.y, 0) > within then
                    return nil
                end
                return { x = x, y = y, z = z, heading = heading }
            end)
        end
    end
    return list
end

-- One that nobody needs: not of a mission, not yours, and without a driver when it says so.
local function can_go(vehicle: string, parked: boolean): boolean
    if not Game.exists(vehicle) then
        return true
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h") or Game.NOBODY
    if Game.call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", vehicle) == true or Game.call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h") == vehicle then
        return false
    elseif Game.in_vehicle(player) and Game.call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) == vehicle then
        return false
    end
    return not parked or Game.call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", vehicle, -1) ~= false
end

local function take_away(vehicle: string)
    if not Game.exists(vehicle) then
        return
    end
    Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vehicle, true, true)
    local handle = buffer.create(16)
    buffer.writestring(handle, 0, vehicle, 16)
    Game.gone[vehicle] = true
    Game.call("VEHICLE::DELETE_VEHICLE", "buf->", handle)
end

local function settle(o: any, spot: any): string
    local far = Game.distance(o.x, o.y, 0, spot.x, spot.y, 0)
    if far > 0.5 then
        Host.log(string.format("room: something stood at %.0f %.0f, so the %s goes %.0f m on, to %.0f %.0f", o.x, o.y, o.model, far, spot.x, spot.y))
    end
    o.x, o.y, o.z, o.heading = spot.x, spot.y, spot.z + (o.found :: any).lift, spot.heading
    return "go"
end

-- Asked again and again for one order until it says "go", with the order's place changed when another spot is better, or
-- "no". "wait" in between. One spot each time, so that it never costs much at once.
function Room.ready(o: any, low: buffer, high: buffer): string
    local wish: Wish = o.wish or { within = 0, clear = true, must = true }
    local f = o.found
    if f == nil then
        local long, broad = Room.size(low, high)
        local floor = Spots.under(o.x, o.y, o.z + 1.5)
        if floor == nil or math.abs(floor - o.z) > 2 then
            floor = o.z - 0.5
        end
        f = { since = Game.now, long = long, broad = broad, lift = math.clamp(o.z - floor, 0.3, 1.0), at = 1, next = 0.0, spots = spots_for(o, wish.within, long, floor), seen = nil, taken = nil, busy = false, first = nil }
        o.found = f
    end
    local waited = Game.now - f.since
    if Game.now < f.next then
        return "wait"
    end
    local spot = f.spots[f.at]
    if type(spot) == "function" then
        spot = spot() or false
        f.spots[f.at] = spot
    end
    if spot then
        local what, cars = Room.look(spot.x, spot.y, spot.z, spot.heading, f.long, f.broad)
        f.first = f.first or what
        if what == "free" then
            if waited > LOOK_AWAY or unseen(spot.x, spot.y, spot.z, f.long) then
                return settle(o, spot)
            end
            f.seen = true
        elseif what == "busy" or (what == "both" and f.at == 1) then
            f.busy = true
            local all = #cars > 0
            for _, car in cars do
                all = all and can_go(car, waited < DRIVEN_AFTER)
            end
            if all and f.taken == nil then
                f.taken = { spot = spot, cars = cars }
            end
        end
    end
    f.at += 1
    if f.at <= #f.spots then
        return "wait"
    end
    -- All were looked at, and none is right as it is.
    if not wish.clear then
        return if f.seen then "wait" else "no"
    end
    local first, taken, seen, busy = f.first, f.taken, f.seen, f.busy
    f.at, f.next, f.taken, f.seen, f.busy, f.first = 1, Game.now + ROUND_EVERY, nil, nil, false, nil
    if seen then
        return "wait"
    elseif taken ~= nil and waited > PARKED_AFTER then
        for _, car in taken.cars do
            take_away(car)
        end
        Host.log(string.format("room: %d in the way of the %s at %.0f %.0f, taken away", #taken.cars, o.model, taken.spot.x, taken.spot.y))
        f.next = Game.now + 0.1
        return if waited > GIVES_UP then "no" else "wait"
    elseif not busy and first ~= "free" then
        Host.log(string.format("room: narrow at %.0f %.0f, the %s is put there all the same", o.x, o.y, o.model))
        return "go" -- walls and trees everywhere: they won't go away, and the place was picked with care
    elseif waited > GIVES_UP then
        Host.log(string.format("room: none for the %s at %.0f %.0f", o.model, o.x, o.y))
        return if wish.must then "go" else "no"
    end
    return "wait"
end

return Room
end

parts["ui/keys"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The line that says which button does what: a picture of each key or button with its word beside it, and a soft round box
-- that is as wide as they are. The buttons are drawn here, from circles and lines.

local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Settings = require("@/core/joined_base")("core/settings")

local BY_ITSELF, PLAYSTATION, XBOX = "By itself", "PlayStation", "Xbox"
Settings.choice({ tab = "Keys", key = "pad_look", label = "Buttons shown for", help = "Which controller the button pictures are of. By itself: PlayStation, as in the game, unless yours is known to be an Xbox one.", default = BY_ITSELF, options = { BY_ITSELF, PLAYSTATION, XBOX } })

local SIGNS = { accept = "cross", back = "circle", alt = "square", extra = "triangle" }
local LETTERS = { accept = "A", back = "B", alt = "X", extra = "Y" }
local SHOULDERS = { tab_left = { "L1", "LB" }, tab_right = { "R1", "RB" } }
local GAP, BETWEEN = 0.5, 1.5 -- from a button to its word, and between two pairs, in letter heights
local HIGH = 1.55 -- how high a button is
local AROUND, ABOVE = 1.15, 0.55 -- what stays free in the box beside and above
local BOX = { Look.INK[1], Look.INK[2], Look.INK[3], 0.72 }

local Keys = {}

local function is_playstation(): boolean
    local look = Settings.values.pad_look
    if look ~= BY_ITSELF then
        return look == PLAYSTATION
    end
    -- Most runners pass a controller on without a name, and the game itself shows the signs of a PlayStation.
    return Host.has_playstation_pad() or not Host.has_xbox_pad()
end

local function on_pad(input: any): boolean
    return input.device ~= nil and input.device() == "pad"
end

local function name_of(input: any, action: string): string
    if action == "back" and not on_pad(input) then
        return tostring(Settings.values.panel_key) -- Backspace closes too, but some runners open a window of their own with it
    elseif on_pad(input) and SHOULDERS[action] ~= nil then
        return SHOULDERS[action][if is_playstation() then 1 else 2]
    end
    return input.name(action)
end

-- A box with round corners, or a plain one when this VISE has none.
function Keys.round(draw: any, x: number, y: number, w: number, h: number, r: number, color: any)
    if draw.round_rect ~= nil then
        draw.round_rect(x, y, w, h, r, color)
    else
        draw.rect(x, y, w, h, color)
    end
end

-- Letters in the middle of a height.
local function middle(draw: any, text: string, x: number, mid: number, size: number, face: string, color: any, align: string?)
    if draw.cap_height ~= nil then
        draw.text(text, x, mid - draw.cap_height(size, face) / 2, { size = size, face = face, color = color, align = align, capline = true })
    else
        draw.text(text, x, mid - size * 0.6, { size = size, face = face, color = color, align = align })
    end
end

local function button_width(draw: any, input: any, action: string, size: number): number
    local high = size * HIGH
    if on_pad(input) and SIGNS[action] ~= nil then
        return high
    end
    return math.max(high, draw.measure(name_of(input, action), size * 0.85, "heavy") + size * 0.8)
end

local function draw_button(draw: any, input: any, action: string, x: number, mid: number, size: number, color: any, ground: any, plain: boolean?)
    local high, wide = size * HIGH, button_width(draw, input, action, size)
    local top = mid - high / 2
    if not on_pad(input) or SIGNS[action] == nil then
        if plain and not on_pad(input) then
            ground = color -- only the name of the key
        elseif plain then
            draw.rect(x, top + high * 0.06, wide, high * 0.88, color)
        elseif on_pad(input) then
            Keys.round(draw, x, top + high * 0.1, wide, high * 0.8, high * 0.3, color)
        else
            Keys.round(draw, x, top, wide, high, high * 0.22, color)
        end
        middle(draw, name_of(input, action), x + wide / 2, mid, size * 0.85, "heavy", ground, "center")
        return
    end
    draw.shape("circle", x, top, high, high, color)
    local cx, r, thick = x + high / 2, high * 0.23, math.max(1.6, high * 0.085)
    local sign = SIGNS[action]
    if not is_playstation() or draw.line == nil then
        middle(draw, if is_playstation() then string.upper(string.sub(sign, 1, 1)) else LETTERS[action], cx, mid, size, "heavy", ground, "center")
    elseif sign == "cross" then
        draw.line(cx - r, mid - r, cx + r, mid + r, thick, ground)
        draw.line(cx - r, mid + r, cx + r, mid - r, thick, ground)
    elseif sign == "circle" then
        local out, inner = r * 1.18, r * 1.18 - thick
        draw.shape("circle", cx - out, mid - out, out * 2, out * 2, ground)
        draw.shape("circle", cx - inner, mid - inner, inner * 2, inner * 2, color)
    elseif sign == "square" then
        draw.frame(cx - r, mid - r, r * 2, r * 2, thick, ground)
    else
        local low = mid + r * 0.72
        draw.line(cx, mid - r * 1.15, cx + r * 1.15, low, thick, ground)
        draw.line(cx + r * 1.15, low, cx - r * 1.15, low, thick, ground)
        draw.line(cx - r * 1.15, low, cx, mid - r * 1.15, thick, ground)
    end
end

-- How wide a line of these is. `list` is of { action, word }, or { { action, action }, word } for two buttons with one word.
function Keys.width(draw: any, input: any, list: { any }, size: number): number
    local wide = 0
    for i, pair in list do
        local actions = if type(pair[1]) == "table" then pair[1] else { pair[1] }
        for n, action in actions do
            wide += button_width(draw, input, action, size) + (if n > 1 then size * 0.3 else 0)
        end
        wide += size * GAP + draw.measure(pair[2], size, "bold") + (if i > 1 then size * BETWEEN else 0)
    end
    return wide
end

-- The line itself, from `x` on, or up to it with `align` "right", or around it with "center". `mid` is the middle of its height.
-- `plain` leaves out the round corners, and the picture of a key, for screens that have many letters: the game draws only so much at once.
function Keys.line(draw: any, input: any, list: { any }, x: number, mid: number, size: number, color: any, ground: any, align: string?, plain: boolean?)
    local wide = Keys.width(draw, input, list, size)
    if align == "right" then
        x -= wide
    elseif align == "center" then
        x -= wide / 2
    end
    for i, pair in list do
        if i > 1 then
            x += size * BETWEEN
        end
        local actions = if type(pair[1]) == "table" then pair[1] else { pair[1] }
        for n, action in actions do
            if n > 1 then
                x += size * 0.3
            end
            draw_button(draw, input, action, x, mid, size, color, ground, plain)
            x += button_width(draw, input, action, size)
        end
        x += size * GAP
        middle(draw, pair[2], x, mid, size, "bold", color)
        x += draw.measure(pair[2], size, "bold")
    end
end

-- The same in its box, around `x`.
function Keys.boxed(draw: any, input: any, list: { any }, x: number, mid: number, size: number)
    local wide, high = Keys.width(draw, input, list, size) + size * AROUND * 2, size * (HIGH + ABOVE * 2)
    Keys.round(draw, x - wide / 2, mid - high / 2, wide, high, high / 2, BOX)
    Keys.line(draw, input, list, x, mid, size, Look.CREAM, Look.INK, "center")
end

return Keys
end

parts["addons/about"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Who made this and where to find us, under Options, About. A game can't open a link, so they are short enough to type.

local Makers = require("@/makers")
local Settings = require("@/core/joined_base")("core/settings")

local LINES = {
    { "Made by", Makers },
    { "Discord", "discord.gg/hfgmspRxZB", "Tell us what broke and what you want next. Type it in your browser." },
    { "TikTok", "tiktok.com/@gtomod", "Our clips. Type it in your browser." },
    { "Version", "1.8.2 (build " .. require("@/version").number .. require("@/version").letter .. ")" },
    { "Zombie sounds", "khaosm0nst3r", "The heartbeat, and the growls, screams and bites of their sound set." },
    { "Feeding sound", "Colodical", "ZombieEatingSFX, freesound.org, CC BY 4.0, changed by us. All recordings: licenses/Sounds.txt." },
    { "Rare zombies", "5 Sketchfab artists", "LxNazarov, AspectStudios, K3NMA, Atahan3D, ItsKrish7. CC BY 4.0, changed by us. Titles and links: licenses/Sounds.txt." },
    { "Your own voice", "VIper Community", "They found out how the game plays its lines. None of their code is in here." },
    { "Nights and gunshots", "khaosm0nst3r", "Zombies that are worse after dark, and that come to your shots." },
}

for i, line in LINES do
    Settings.info({
        tab = "About",
        key = "about_" .. i,
        label = line[1],
        help = line[3] or "",
        has_help = true,
        text = function()
            return line[2]
        end,
    })
end
end

parts["addons/coughs"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: you can hear them. Whoever turns coughs, and zombies near you wheeze, more often as the air gets
-- to them. Only one at a time and with a rest in between, so a crowd does not turn into noise.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Sounds = require("@/core/joined_screens")("ui/sounds")
local Zombies = require("@/core/zombies")

local LATE = 2.5 -- seconds; a cough that had to wait for others longer than this is left out
type Amount = { near: number, loud: number, cough_rest: number, rest: number, sooner: number, varies: number }
local OFF, SELDOM, OFTEN = "Off", "Now and then", "Often"
local AMOUNTS: { [string]: Amount } = { -- metres, how loud, and seconds: between coughs, between wheezes, less as the air gets to them
    [SELDOM] = { near = 12, loud = 0.45, cough_rest = 2.0, rest = 30, sooner = 10, varies = 15 },
    [OFTEN] = { near = 25, loud = 1, cough_rest = 1.2, rest = 7, sooner = 4, varies = 2 },
}
local FIRST_COUGH = 0.3 -- seconds after turning, along with the breath

Settings.choice({ tab = "Display", key = "breathing", label = "Coughs and wheezes", help = "What you hear from zombies near you.", default = SELDOM, options = { OFF, SELDOM, OFTEN } })
if Host.load("coughs") == false and Host.load("breathing") == nil then -- the switch it was before
    Settings.set("breathing", OFF)
end

local cfg = Rules.values
local cough_at: { [Zombies.Zombie]: number } = {}
local next_cough = 0.0
local next_wheeze = 0.0

Events.on("started", function()
    next_wheeze = 0
end)

Events.on("turned", function(z)
    cough_at[z] = Game.now + FIRST_COUGH
end)
Events.on("stirs", function(z)
    cough_at[z] = Game.now
end)
Events.on("died", function(z)
    cough_at[z] = nil
end)
Events.on("ended", function()
    table.clear(cough_at)
end)

-- One of those near you, and how spent it is, from 0 to 1.
local function somebody_near(within: number): (Zombies.Zombie?, number)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, 0.0, 0.0
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    if x == nil then
        return nil, 0
    end
    local near = {}
    for _, zombie in Zombies.list do
        if Game.exists(zombie.ped) and not zombie.hidden then
            local zx, zy, zz = Game.position(zombie.ped)
            if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) < within then
                table.insert(near, zombie)
            end
        end
    end
    if #near == 0 then
        return nil, 0
    end
    local one = near[math.random(#near)]
    return one, math.clamp(one.breathed / Zombies.lifespan(one), 0, 1)
end

Events.on("tick", function()
    local amount = AMOUNTS[cfg.breathing]
    if amount == nil then
        return
    end
    for z, at in cough_at do
        if Game.now >= at and Game.now >= next_cough then
            cough_at[z] = nil
            if not z.hidden and Game.now - at < LATE then
                next_cough = Game.now + amount.cough_rest
                Sounds.at("cough", z.ped, amount.loud)
                break
            end
        end
    end
    if #Zombies.list > 0 and Game.now >= next_wheeze then
        local z, spent = somebody_near(amount.near)
        next_wheeze = Game.now + amount.rest - amount.sooner * spent + math.random() * amount.varies
        if z ~= nil then
            Sounds.at(if spent > 0.6 and math.random() < 0.5 then "cough" else "wheeze", z.ped, amount.loud)
        end
    end
end)

return true
end

parts["addons/counts"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: writes every five minutes to vise.log how fast the game runs and what there is of ours, so that a game that gets
-- slower the longer it runs shows what is piling up. While something burns near the player it says every half minute how much.

local Events = require("@/core/joined_base")("core/events")
local Fallen = require("@/core/joined")("core/fallen")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Rules = require("@/core/joined_base")("core/rules")
local Vehicles = require("@/core/joined_rare")("core/vehicles")
local Zombies = require("@/core/zombies")

local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

Settings.switch({ tab = "Options", key = "asks_less", label = "Ask the game less", help = "Less work for the script each frame, looks the same. Turn it off if something seems wrong.", default = true })

local EVERY = 300.0 -- seconds
local HALT = 0.25 -- a frame that took this long, as when a place loads, doesn't count
local FIRES_EVERY, FIRES_WITHIN = 30.0, 100.0 -- seconds and metres
local DEAREST = 4 -- how many scripts are named

local seconds, frames, calls = 0.0, 0, 0
local frames_timed = 0
local since = Host.seconds()
local before: { [string]: { ticks: number, ms: number } } = {}

local function costs(): string
    local all = {}
    for _, one in Host.costs() do
        local was = before[one.name]
        if was == nil or one.ticks < was.ticks then -- it was loaded again
            was = { ticks = 0, ms = 0 }
        end
        before[one.name] = { ticks = one.ticks, ms = one.total_ms }
        table.insert(all, { name = one.name, ms = (one.total_ms - was.ms) / math.max(1, one.ticks - was.ticks), kb = one.memory_kb })
    end
    table.sort(all, function(a, b)
        return a.ms > b.ms
    end)
    local words, rest = {}, 0
    for i, one in all do
        if i <= DEAREST then
            table.insert(words, string.format("%s %.2f ms %.0f KB", one.name, one.ms, one.kb))
        else
            rest += one.ms
        end
    end
    table.insert(words, string.format("%d others %.2f ms", math.max(0, #all - DEAREST), rest))
    return table.concat(words, ", ")
end

local function tell()
    local has, tally = Host.counts(), Game.tally
    local stand_ins = 0
    for _, many in Fallen.count() do
        stand_ins += many
    end
    Host.log(string.format("counts: %.0f min on, %.1f frames a second, %.0f calls into the game a frame", Game.now / 60, frames / math.max(seconds, 0.001), calls / math.max(frames, 1)))
    Host.log(string.format(
        "counts: ours are %d zombies, %d people, %d stand-ins, %d marks; the game has %s people, %s vehicles, %s objects",
        #Zombies.list, has.ours, stand_ins, has.marks, tostring(has.people or "?"), tostring(has.vehicles or "?"), tostring(has.objects or "?")
    ))
    Host.log(string.format(
        "counts: outfits put together %d, let go %d, looks made of them %d; outfits asked for %d, let go %d; objects made %d, deleted %d; vehicles made %d, deleted %d",
        tally["MISC::_REQUEST_OUTFIT_COLLECTION"], tally["MISC::_RELEASE_OUTFIT_COLLECTION"], tally["MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION"],
        tally["VISE::_REQUEST_MODEL_OUTFIT"], tally["MISC::_RELEASE_OUTFIT_REQUEST"], tally["VISE::_CREATE_OBJECT"], tally["OBJECT::DELETE_OBJECT"], tally["VISE::_CREATE_VEHICLE"], tally["VEHICLE::DELETE_VEHICLE"]
    ))
    Host.log("counts: scripts a frame: " .. costs())
    Host.log(string.format("counts: worn on bodies: %d objects asked for, %d deleted by us", Host.worn_asked, Host.worn_deleted))
end

-- With more zombies than usual, or more asked for: every ten seconds how many there are and what they cost.
local CROWD, CROWD_EVERY = 24, 10.0
local crowd_at, crowd_seconds, crowd_frames, crowd_most, crowd_refused = 0.0, 0.0, 0, 0, 0
local crowd_before: { ticks: number, ms: number }? = nil

local function own_cost(): string
    for _, one in Host.costs() do
        if string.find(one.name, "grand_theft_oxygen", 1, true) ~= nil then
            local was = crowd_before
            crowd_before = { ticks = one.ticks, ms = one.total_ms }
            if was ~= nil and one.ticks > was.ticks then
                return string.format("%.2f ms", (one.total_ms - was.ms) / (one.ticks - was.ticks))
            end
        end
    end
    return "? ms"
end

local function watch_crowd(dt: number)
    local many, asked = #Zombies.list, Rules.values.max_zombies
    if many == 0 then
        if crowd_most > CROWD then
            Host.log(string.format("crowd: over. At most %d zombies were there at once, %d asked for, and the game made none %d times", crowd_most, asked, Zombies.refusals - crowd_refused))
        end
        crowd_at, crowd_seconds, crowd_frames, crowd_most, crowd_refused, crowd_before = Game.now + CROWD_EVERY, 0.0, 0, 0, Zombies.refusals, nil
        return
    end
    crowd_most = math.max(crowd_most, many)
    crowd_seconds += dt
    crowd_frames += 1
    if Game.now < crowd_at then
        return
    end
    crowd_at = Game.now + CROWD_EVERY
    if math.max(many, asked) > CROWD then
        Host.log(string.format(
            "crowd: %d zombies there, at most %d so far, %d asked for; the game has %s people and made none %d times; our scripts take %s a frame, %.1f frames a second",
            many, crowd_most, asked, tostring(Host.counts().people or "?"), Zombies.refusals - crowd_refused, own_cost(), crowd_frames / math.max(crowd_seconds, 0.001)
        ))
    end
    crowd_seconds, crowd_frames = 0.0, 0
end

-- The cost, measured: some seconds with the savings and some without, three times over, so that a street that fills up or
-- empties counts for both. Then the same few seconds for the parts by name.
local COST_TURNS, COST_FOR, COST_SETTLES, DEAREST_PARTS = 6, 8.0, 1.0, 12
local cost: { turn: number, since: number, begun: boolean, was: { ms: number }?, sums: { any } }? = nil

local function our_cost(): { ms: number }?
    for _, one in Host.costs() do
        if string.find(one.name, "grand_theft_oxygen", 1, true) ~= nil then
            return { ms = one.total_ms }
        end
    end
    return nil
end

Settings.action({ tab = "Testing", key = "cost_now", label = "Measure what the mod costs", help = "Takes a minute. Stand still and don't open the menu. The numbers go into the log.", run = function()
    cost = { turn = 0, since = 0.0, begun = false, was = nil, sums = { { frames = 0, seconds = 0.0, calls = 0, ms = 0.0, zombies = 0 }, { frames = 0, seconds = 0.0, calls = 0, ms = 0.0, zombies = 0 } } }
    Host.log("cost: it begins")
    Notices.say("Measuring for a minute. Close the menu and stand still")
end })

local function tell_cost(sums: { any })
    for i, with in { "with the savings", "without them" } do
        local s = sums[i]
        local n = math.max(1, s.frames)
        Host.log(string.format("cost: %s %.1f frames a second, our scripts %.2f ms a frame, %.0f calls into the game a frame, %.0f zombies, %d frames", with, s.frames / math.max(s.seconds, 0.001), s.ms / n, s.calls / n, s.zombies / n, s.frames))
    end
end

local function tell_parts(parts: { [string]: any })
    local all, whole = {}, 0.0
    local n = math.max(1, frames_timed)
    for name, one in parts do
        table.insert(all, { name = name, ms = one.seconds * 1000 / n, calls = one.calls / n })
        whole += one.seconds * 1000 / n
    end
    table.sort(all, function(a, b)
        return a.ms > b.ms
    end)
    Host.log(string.format("cost: the parts take %.2f ms a frame in all, the dearest:", whole))
    for i = 1, math.min(DEAREST_PARTS, #all) do
        Host.log(string.format("cost: %.3f ms, %.0f calls: %s", all[i].ms, all[i].calls, all[i].name))
    end
end

local function measure_cost(dt: number)
    local c = cost
    if c == nil then
        Game.saves_work = Settings.values.asks_less
        return
    end
    c.since += dt
    if c.turn >= 1 and c.turn <= COST_TURNS then
        local s = c.sums[(c.turn - 1) % 2 + 1]
        if c.since > COST_SETTLES then
            if not c.begun then
                c.begun, c.was = true, our_cost()
                Game.calls_now = Game.calls
            else
                s.frames += 1
                s.seconds += dt
                s.zombies += #Zombies.list
                s.calls += Game.calls - Game.calls_now
                Game.calls_now = Game.calls
            end
        end
    elseif c.turn > COST_TURNS then
        frames_timed += 1
    end
    if c.turn > 0 and c.since < COST_FOR then
        return
    end
    local now = our_cost()
    if c.was ~= nil and now ~= nil then
        local s = c.sums[(c.turn - 1) % 2 + 1]
        s.ms += now.ms - c.was.ms
    end
    c.turn += 1
    c.since, c.begun, c.was = 0.0, false, nil
    if c.turn <= COST_TURNS then
        Game.saves_work = c.turn % 2 == 1
    elseif c.turn == COST_TURNS + 1 then
        tell_cost(c.sums)
        Game.saves_work = Settings.values.asks_less
        frames_timed, Events.timed = 0, {}
    else
        tell_parts(Events.timed or {})
        Events.timed, cost = nil, nil
        Notices.say("Measured. The numbers are in the log")
    end
end

local fire_at, fire_seconds, fire_frames, burned = 0.0, 0.0, 0, false

local function tell_of_fires(always: boolean)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = nil, nil, nil
    if Game.exists(player) then
        x, y, z = Game.position(player)
    end
    local fires = if x ~= nil then Game.call("FIRE::GET_NUMBER_OF_FIRES_IN_RANGE", "v3,f32->i32", x, y, z, FIRES_WITHIN) else nil
    local burns = type(fires) == "number" and fires > 0
    if burns or burned or always then -- once more when the last one is out
        Host.log(string.format("counts: %s fires within %.0f m, %s wrecks among the vehicles near you, %.1f frames a second", tostring(fires or "?"), FIRES_WITHIN, if x ~= nil then tostring(Vehicles.wrecks(player)) else "?", fire_frames / math.max(fire_seconds, 0.001)))
    end
    burned = burns
end

Events.on("tick", function(dt)
    measure_cost(dt)
    watch_crowd(dt)
    if dt < HALT then
        fire_seconds += dt
        fire_frames += 1
    end
    fire_at += dt
    if fire_at >= FIRES_EVERY then
        tell_of_fires(false)
        fire_at, fire_seconds, fire_frames = 0.0, 0.0, 0
    end
    if dt < HALT then
        seconds += dt
        frames += 1
    end
    if seconds >= EVERY then
        calls = Game.calls
        tell()
        tell_of_fires(true)
        seconds, frames, Game.calls = 0.0, 0, 0
    end
end)

return true
end

parts["addons/finder"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: an arrow toward the nearest zombie while none is in view, so that nobody runs around looking for the last
-- one. Only in modes that say so with `finder = true`: in some of the others, finding them is the game.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")
local Zombies = require("@/core/zombies")

local EVERY = 0.2 -- seconds between two looks around
local IN_VIEW, IN_VIEW_WITHIN = 0.6, 60.0 -- radians to each side of where the camera looks, and metres
local ACROSS, DOWN = 0.42, 330.0 -- how far from the middle the arrow sits: a share of the width, and units
local SIZE = 46.0
local PURPLE = { 150, 70, 200 }

Settings.switch({ tab = "Display", key = "show_finder", label = "Arrow to the nearest zombie", help = "Only when you can't see any. In Outbreak, Rounds and at bus stops.", default = true })

local cfg = Rules.values
local kit = Host.screens
local toward: { angle: number, far: number }? = nil
local next_look = 0.0

local function look(): { angle: number, far: number }?
    local mode = Outbreak.mode :: any
    if not cfg.show_finder or Outbreak.phase ~= "active" or mode == nil or not mode.finder or (mode.quest ~= nil and mode.quest.quiet) then
        return nil
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return nil
    end
    local px, py = Game.position(player)
    local _, _, turn = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2) -- radians in this game
    if turn == nil then
        return nil
    end
    local nearest = nil
    for _, z in Zombies.list do
        if z.hidden or not Game.exists(z.ped) then
            continue
        end
        local x, y = Game.position(z.ped)
        local dx, dy = x - px, y - py
        local far = math.sqrt(dx * dx + dy * dy)
        local ahead = dy * math.cos(turn) - dx * math.sin(turn)
        local right = dx * math.cos(turn) + dy * math.sin(turn)
        local angle = math.atan2(right, ahead)
        if math.abs(angle) < IN_VIEW and far < IN_VIEW_WITHIN then
            return nil
        end
        if nearest == nil or far < nearest.far then
            nearest = { angle = angle, far = far }
        end
    end
    return nearest
end

Events.on("tick", function()
    if Game.now >= next_look or next_look > Game.now + EVERY then
        next_look = Game.now + EVERY
        toward = look()
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if toward == nil or Outbreak.phase ~= "active" or kit.busy() then
            return
        end
        local width = kit.draw.width()
        local right, up = math.sin(toward.angle), math.cos(toward.angle)
        local x, y = width / 2 + right * width * ACROSS, 540 - up * DOWN
        local heading = math.deg(math.atan2(-up, right))
        local back = SIZE + 12
        kit.draw.shape("circle", x - back / 2, y - back / 2, back, back, Look.CREAM)
        kit.draw.shape("arrow", x - SIZE / 2, y - SIZE / 2, SIZE, SIZE, PURPLE, heading)
        kit.draw.text(string.format("%d m", toward.far), x, y + back / 2 + 2, { size = 20, face = "bold", color = Look.CREAM, align = "center" })
    end)
end

return true
end

parts["addons/fog"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: Vice Breeze fog. Now and then it rolls in for some minutes. You see less, and its bad air keeps the oxygen away
-- from the zombies: they last longer, and more of their victims turn, until it clears. There is a twist with it all the time.
--
-- There are two kinds. Subtle fog is the game's own foggy weather with a touch of purple. It hides what is a few hundred
-- metres off, and less at night. Heavy fog has rings of smoke round you on top, so that you hear them before you see them.
-- They don't see you from further off either.
--
-- Tried in the real game and dropped: the game's timecycle has no fog values that VISE can hold (24 names), a gray wall
-- drawn over the picture looks painted on, and the smoke of a plane's engine can't be seen.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Spots = require("@/core/joined_2")("core/spots")
local Stage = require("@/core/joined_base")("ui/stage")

local TAB = "Nights"
local WEATHER = "fog" -- one of the game's
local ROLLS_IN = 20.0 -- seconds, and as long to clear
local GONE_IN = 5.0 -- when the game is over
local HOLD_EVERY = 10.0 -- story scripts may change it
local PURPLE = { 158, 107, 199 }
local OFF, SUBTLE, HEAVY, BOTH = "Off", "Subtle", "Heavy", "Both, by chance"
local HEAVY_ONE_IN = 3 -- with both
local SMOKE_GRENADE = 13 -- an explosion that only smokes, as Viv's: it has the right color by day, by night and in every light
local PLACES = 14 -- round you
local OUTER = 1.8 -- every third one goes up this much further out, behind the gaps
-- From the seat of a car you look one way, and smoke gets into a car that stands in it. So it goes up ahead of the car, further
-- out than on foot: across the street while it stands, beside its way and some far down it while it drives. A cloud needs some
-- seconds to grow, so it goes up well before you are there, and there are twice as many, because they stand further apart.
local SPEED_OVER = 0.3 -- seconds that your speed is measured over
local SLOW = 3.0 -- metres a second. Slower than that a car stands
local CAR_CLOUDS = 2 -- times as many as on foot
local CAR_SIDE, CAR_WIDE = 0.8, 11.0 -- radians to each side of the way that smoke stands in, and metres beside it while driving
local ASIDE = { 0, 0.8, 1.5 } -- radians further to the side, when a house is in the way
local EYES = 0.9 -- metres above the seat that it looks for one
local CAR_LANE = 8.0 -- metres beside the way that stay free while driving
local CAR_GROWS, CAR_FURTHEST = 4.0, 120.0 -- seconds of the way that new smoke is ahead at least, and metres at most
local LIVES, TOO_CLOSE = 30.0, 13.0 -- a cloud of ours, seconds at most; and metres from a car that it goes at
local CLOUD = 8.0 -- metres round the middle of a cloud that are cleared with it; more would take the ones behind it too
local AHEAD, FURTHEST = 2.0, 30.0 -- seconds of your way that the rings are ahead of you, and metres at most
local STEP_EVERY = 0.25 -- seconds between two steps of the weather
local EXPOSURE = "postfx_exposure" -- one of the game's timecycle values. Less of it is a darker picture
local DARKEST = 2.5 -- of it, at 10
local WHERE_EVERY = 1.0 -- seconds between two looks at where you are

Settings.choice({ tab = TAB, key = "fog", label = "Vice Breeze fog", help = "Rolls in now and then, and its bad air protects them. In heavy fog you barely see ahead of you.", default = BOTH, options = { BOTH, SUBTLE, HEAVY, OFF } })
Settings.number({ tab = TAB, key = "fog_every", label = "Fog comes about every", help = "Never at the same time twice.", unit = " min", default = 15, min = 3, max = 60, step = 1, presets = { 5, 10, 15, 30, 60 } })
Settings.number({ tab = TAB, key = "fog_lasts", label = "Fog stays for", help = "Then it clears by itself.", unit = " min", default = 4, min = 1, max = 20, step = 1, presets = { 2, 4, 6, 10, 20 } })
Settings.number({ tab = TAB, key = "fog_life", label = "Lifetime in fog", help = "How long they last in it. 100 is the same as in clean air.", unit = "%", default = 175, min = 100, max = 500, step = 25, presets = { 100, 150, 175, 200, 300 } })
Settings.number({ tab = TAB, key = "fog_spread", label = "Chance to turn in fog", help = "For their victims. 100 is the same as in clean air.", unit = "%", default = 150, min = 100, max = 500, step = 25, presets = { 100, 150, 200, 300 } })
Settings.number({ tab = TAB, key = "fog_haze", label = "Purple in the fog", help = "How much of it there is. 0 leaves only the game's own fog.", unit = "%", default = 3, was = 10, min = 0, max = 30, step = 1, presets = { 0, 3, 6, 10, 20 } })

Settings.number({ tab = TAB, key = "fog_clouds", label = "Smoke in heavy fog", help = "So many clouds go up round you in ten seconds. 0 leaves only the game's own fog.", default = 30, min = 0, max = 40, step = 5, presets = { 0, 10, 20, 30, 40 } })
Settings.number({ tab = TAB, key = "fog_ring", label = "Smoke starts at", help = "How far from you. Closer means that you see less.", unit = " m", default = 10, min = 6, max = 40, step = 2, presets = { 6, 10, 14, 18, 24 } })
Settings.number({ tab = TAB, key = "fog_car", label = "Smoke starts at, in a car", help = "How far ahead of a car. Closer than 16 m it can get inside.", unit = " m", default = 20, min = 14, max = 40, step = 2, presets = { 16, 20, 24, 30 } })
Settings.number({ tab = TAB, key = "fog_road", label = "Smoke on the road ahead", help = "How much of it is on your way while you drive. The rest is beside it.", unit = "%", default = 40, min = 0, max = 100, step = 10, presets = { 0, 20, 40, 60, 100 } })
Settings.number({ tab = TAB, key = "fog_dark", label = "Darker in heavy fog", help = "By day, against the glare of the sun. 0 leaves the light as it is.", default = 0, min = 0, max = 10, step = 1, presets = { 0, 2, 4, 6, 10 } })
Settings.number({ tab = TAB, key = "fog_sight", label = "Their sight in heavy fog", help = "They don't notice anyone further off than this. A shot still draws them.", unit = " m", default = 20, min = 5, max = 80, step = 5, presets = { 10, 20, 30, 45 } })

local cfg = Settings.values
local kit = Host.screens

local always = false -- the twist
local thick = 0.0 -- how far it has rolled in, from 0 to 1
local clears_at: number? = nil -- there is fog until then
local comes_in: number? = nil -- seconds of play until the next one, also over several games
local before: number? = nil -- the weather it came out of; nil while we have not touched it
local arrived = false
local next_step = 0.0
local kind = SUBTLE -- of the fog that is here
local indoors, day = false, false
local darker = 0.0 -- what is taken off the light now
local next_where = 0.0

local next_cloud, place = 0.0, 0
local last_x, last_y, last_at = 0.0, 0.0, 0.0 -- where you were
local clouds: { { x: number, y: number, z: number, at: number } } = {} -- ours, the oldest first
local swept = false
local go_x, go_y = 0.0, 0.0 -- your speed

local Fog = {}

function Fog.is_here(): boolean
    return always or clears_at ~= nil
end

-- What a zombie's lifetime and the chance that its victims turn are multiplied by.
function Fog.life(): number
    return 1 + (cfg.fog_life / 100 - 1) * thick
end

function Fog.spread(): number
    return 1 + (cfg.fog_spread / 100 - 1) * thick
end

local function comes_later()
    comes_in = cfg.fog_every * 60 * (0.6 + math.random() * 0.8)
end

-- Of a kind, or of the one that is picked.
function Fog.come(of: string?)
    local new = of or cfg.fog
    if new ~= SUBTLE and new ~= HEAVY then
        new = if math.random(HEAVY_ONE_IN) == 1 then HEAVY else SUBTLE
    end
    if not Fog.is_here() or new ~= kind then
        Notices.say(if new == HEAVY then "Heavy Vice Breeze fog. Listen for them" else "Vice Breeze fog rolls in. The bad air protects them")
        Host.log("fog: rolls in, " .. string.lower(new))
    end
    kind, next_step, swept = new, 0.0, false
    clears_at = Game.now + cfg.fog_lasts * 60
    comes_in = nil
end

function Fog.clear()
    if clears_at ~= nil then
        clears_at = nil
        if not always then
            Notices.say("The fog clears. The air gets to them again")
            Host.log("fog: clears")
        end
    end
    comes_later()
end

local function give_back()
    if before ~= nil then
        before = nil
        if not cfg.mut_storm then
            Game.call("MISC::CLEAR_OVERRIDE_WEATHER", "->")
            Game.call("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
            Game.call("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
        end
    end
end

local function say_weather(when: string)
    local was, comes = Game.call("MISC::GET_PREV_WEATHER_TYPE_HASH_NAME", "->u32"), Game.call("MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME", "->u32")
    Host.log(string.format("fog: weather %s: 0x%08X, then 0x%08X", when, was or 0, comes or 0))
end

-- Some of it on the way, and all of it once it is there. The game's own slow change did not work.
local function set_weather()
    if thick == 0 or cfg.mut_storm then
        give_back()
        return
    elseif Game.now < next_step then
        return
    end
    local fog = Host.hash(WEATHER)
    if before == nil then
        say_weather("before")
        local now = Game.call("MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME", "->u32")
        before = if type(now) == "number" and now ~= 0 then now else fog
        arrived = false
    end
    next_step = Game.now + (if thick < 1 then STEP_EVERY else HOLD_EVERY)
    if thick < 1 then
        arrived = false
        Game.call("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", before, fog, thick, true)
    else
        Game.call("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", fog, fog, 0.0, true)
        if not arrived then
            arrived = true
            say_weather("in the fog")
        end
    end
end

local function look_where()
    if Game.now < next_where then
        return
    end
    next_where = Game.now + WHERE_EVERY
    day = Game.call("CLOCK::_IS_NIGHT_TIME", "->b") ~= true
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local interior = if Game.exists(player) then Game.call("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", player) else nil
    indoors = type(interior) == "number" and interior ~= 0 and Game.call("INTERIOR::IS_VALID_INTERIOR", "i32->b", interior) == true
end

-- A car that stands at a house has smoke where the street is open, to its sides, instead of behind the house. Radians to the
-- side and metres, or nil when it is shut in.
local function in_sight(x: number, y: number, z: number, fx: number, fy: number, to: number, far: number): (number?, number)
    local best, room = nil, TOO_CLOSE + 1
    for _, more in ASIDE do
        local turn = to + (if to < 0 then -more else more)
        local open = Spots.open_for(x, y, z + EYES, fx * math.cos(turn) + fy * math.sin(turn), fy * math.cos(turn) - fx * math.sin(turn), far + CLOUD / 2) - CLOUD / 2
        if open >= far then
            return turn, far
        elseif open > room then
            best, room = turn, open
        end
    end
    return best, room
end

-- Where the next one goes up for somebody in a car.
local function ahead_of_a_car(player: string, x: number, y: number, z: number, speed: number): (number?, number)
    local heading = Game.call("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
    local fx, fy = -math.sin(heading), math.cos(heading)
    local spread = (place * 5 % PLACES) / (PLACES - 1) * 2 - 1 -- from -1 to 1, not one beside the other
    local ahead, side
    if speed < SLOW then
        local far = cfg.fog_car * (1 + place % 3 * 0.3)
        local turn, away = in_sight(x, y, z, fx, fy, spread * CAR_SIDE, far)
        if turn == nil then
            return nil, 0.0
        end
        ahead, side = math.cos(turn) * away, math.sin(turn) * away
    elseif place * 3 % 10 < cfg.fog_road / 10 then
        ahead, side = math.min(cfg.fog_car + 10 + speed * CAR_GROWS, CAR_FURTHEST) + place % 3 * 10, spread * CAR_LANE
    else
        ahead = math.min(cfg.fog_car + speed * CAR_GROWS, CAR_FURTHEST) - place % 3 * 10
        side = (if spread < 0 then -CAR_LANE else CAR_LANE) + spread * CAR_WIDE
    end
    return x + fx * ahead + fy * side, y + fy * ahead - fx * side
end

-- A car gets to smoke that was far ahead of it a moment ago. That goes at once, so that none comes in.
local function sweep(player: string, speed: number)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local near, gone = math.max(TOO_CLOSE, speed), 0
    if speed >= SLOW then
        near = math.min(near, FURTHEST)
        x, y = x + go_x / speed * near / 2, y + go_y / speed * near / 2 -- a circle ahead of it, over its lane
        near /= 2
    end
    for i = #clouds, 1, -1 do
        local c = clouds[i]
        if Game.distance(x, y, z, c.x, c.y, c.z) < near then
            Game.call("GRAPHICS::REMOVE_PARTICLE_FX_IN_RANGE", "v3,f32->", c.x, c.y, c.z, CLOUD)
            table.remove(clouds, i)
            gone += 1
        end
    end
    if gone > 0 and not swept then
        swept = true
        Host.log(string.format("fog: the car is at smoke, %d clouds are taken away", gone))
    end
end

local function blow_smoke()
    if thick < 0.3 or kind ~= HEAVY or cfg.fog_clouds == 0 or not Fog.is_here() or Game.now < next_cloud then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local rides = Game.in_vehicle(player)
    next_cloud = Game.now + 10 / cfg.fog_clouds / (if rides then CAR_CLOUDS else 1)
    if indoors or not Game.exists(player) then
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local since = Game.now - last_at
    if since >= SPEED_OVER or since < 0 then
        if since > 0 and since < 3 then
            go_x, go_y = (x - last_x) / since, (y - last_y) / since
        else
            go_x, go_y = 0, 0
        end
        last_x, last_y, last_at = x, y, Game.now
    end
    local way = math.sqrt(go_x ^ 2 + go_y ^ 2) * AHEAD
    local share = if way > FURTHEST then FURTHEST / way else 1
    place += 1
    local turn = place * 5 / PLACES * math.pi * 2 -- not one beside the other
    local far = cfg.fog_ring * (if place % 3 == 0 then OUTER else 1)
    local cx, cy = x + go_x * AHEAD * share + math.cos(turn) * far, y + go_y * AHEAD * share + math.sin(turn) * far
    if rides then
        local speed = math.sqrt(go_x ^ 2 + go_y ^ 2)
        sweep(player, speed)
        local ax, ay = ahead_of_a_car(player, x, y, z, speed)
        if ax == nil then
            return
        end
        cx, cy = ax, ay
        local floor = Spots.under(cx, cy, z + 4) -- the street may go up or down on the way there
        if floor ~= nil and math.abs(floor - z) < 8 then
            z = floor + 0.3
        end
    end
    Game.call("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", cx, cy, z - 0.8, SMOKE_GRENADE, 0.0, false, false, 0.0)
    table.insert(clouds, { x = cx, y = cy, z = z - 0.8, at = Game.now })
    while clouds[1] ~= nil and Game.now - clouds[1].at > LIVES do
        table.remove(clouds, 1)
    end
end

-- The game's own value is kept, less some.
local function dim(dt: number)
    local wanted = if kind == HEAVY and day and not indoors then cfg.fog_dark / 10 * DARKEST * thick else 0
    local step = dt * DARKEST / 5
    local new = darker + math.clamp(wanted - darker, -step, step)
    if new == darker and new == 0 then
        return
    end
    darker = new
    if darker == 0 then
        Game.call("VISE::_CLEAR_TIMECYCLE_VAR_OVERRIDE", "u32->b", Host.hash(EXPOSURE))
        return
    end
    local own = Game.call("VISE::_GET_TIMECYCLE_VAR", "u32->f32", Host.hash(EXPOSURE))
    if type(own) == "number" and own == own then
        Game.call("VISE::_SET_TIMECYCLE_VAR_OVERRIDE", "u32,f32->b", Host.hash(EXPOSURE), own - darker)
    end
end

local function gone_at_once()
    thick, clears_at = 0.0, nil
    give_back()
    if darker ~= 0 then
        darker = 0
        Game.call("VISE::_CLEAR_TIMECYCLE_VAR_OVERRIDE", "u32->b", Host.hash(EXPOSURE))
    end
end

Events.on("tick", function(dt)
    if Outbreak.phase == "off" then
        clears_at = nil
    elseif clears_at ~= nil then
        if Game.now >= clears_at then
            Fog.clear()
        end
    elseif cfg.fog ~= OFF and not always then
        if comes_in == nil then
            comes_later()
        end
        comes_in = comes_in :: number - dt
        if comes_in :: number <= 0 then
            Fog.come()
        end
    end
    local was = thick
    thick = math.clamp(thick + (if Fog.is_here() then dt else -dt) / (if Outbreak.phase == "off" then GONE_IN else ROLLS_IN), 0, 1)
    if was == 1 and thick < 1 then
        next_step = 0 -- it does not wait for the next time it is held
    end
    if thick > 0 or was > 0 then
        set_weather()
        look_where()
        blow_smoke()
    end
    if thick > 0 or darker > 0 then
        dim(dt)
    end
end)

-- They see no further in it than you.
Rules.also("notice_range", function(value)
    return if kind == HEAVY and thick > 0.5 and type(value) == "number" then math.min(value, cfg.fog_sight) else value
end)

if kit ~= nil then
    Stage.hud(function()
        if thick > 0 and cfg.fog_haze > 0 then
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { PURPLE[1], PURPLE[2], PURPLE[3], cfg.fog_haze / 100 * thick })
        end
    end)
end

Settings.on_change("fog_every", function()
    comes_in = nil
end)
Settings.on_change("fog", function(now)
    if now == OFF and clears_at ~= nil then
        Fog.clear()
    end
end)

Events.on("unload", gone_at_once)

Settings.action({
    tab = "Testing",
    key = "test_fog",
    label = "Subtle, heavy or no fog",
    help = "While a game runs: subtle first, then heavy, then it clears. Each takes 20 seconds.",
    run = function()
        if Outbreak.phase == "off" then
            Notices.say("Start a game first")
        elseif clears_at == nil then
            Fog.come(SUBTLE)
        elseif kind == SUBTLE then
            Fog.come(HEAVY)
        else
            Fog.clear()
        end
    end,
    closes = true,
})

-- For mutators.luau.
Fog.twist = {
    start = function()
        always, kind, next_step = true, HEAVY, 0.0
    end,
    stop = function()
        always = false
    end,
}

return Fog
end

parts["addons/god_mode_note"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a message, once per game, and a line in the log when bites do not take any health from you, because of god mode in a trainer, say. How
-- hard a mode felt then says nothing about its difficulty.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local LOOK_AFTER = 0.3 -- seconds: long enough for the bite to count, too short to heal
local SURE_AFTER = 4 -- bites without any harm

local MOST = 0.8 -- of all bites

local before: number? = nil
local look_at = 0.0
local bites, harmless = 0, 0
local said = false
local shown = false -- since the game started

Settings.switch({ tab = "Display", key = "god_notice", label = "Say when god mode is on", help = "Once per game, when bites take no health from you.", default = true })

local function health(player: string): number
    return Game.call("ENTITY::GET_ENTITY_HEALTH", "h->i32", player) or 0
end

Events.on("started", function()
    before, bites, harmless, said = nil, 0, 0, false
end)

Events.on("bites_you", function(_, player)
    if before == nil and Game.exists(player) then
        before = health(player)
        look_at = Game.now + LOOK_AFTER
    end
end)

Events.on("tick", function()
    if before == nil or Game.now < look_at then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if Game.exists(player) then
        bites += 1
        if health(player) >= before then
            harmless += 1
        end
    end
    before = nil
    if harmless >= SURE_AFTER and harmless >= bites * MOST and not said then
        said = true
        Host.log(string.format("%d bites took no health from the player: god mode, or armor", harmless))
        if Settings.values.god_notice and not shown then
            shown = true
            Notices.say("Zombies can't hurt you. Is god mode on?")
        end
    end
end)

Events.on("ended", function()
    if bites > 0 then
        Host.log(string.format("the player was bitten %d times, %d of them without losing health", bites, harmless))
    end
end)

return true
end

parts["addons/home"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: at a home, one key opens a list that takes you to the other Vice City, where the zombies are winning. It is the
-- same map: Take Back Leonida without a winner, with land of its own; see modes/free_roam.luau. At any home you can go back.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Stage = require("@/core/joined_base")("ui/stage")
local UseKey = require("@/core/joined_2")("core/use_key")

local MODE = "Take Back Leonida"
local LOOK_EVERY = 0.5
local LEAVES = 10.0 -- metres further out before a home is left, so that it does not flicker
local FADE = 0.7 -- seconds to black; it stays so for a moment and comes back as fast
local BLACK = 0.5
local NEIGHBORS = 300.0 -- metres around a home where the game may keep your weapons away
local TRIGGERS = { "INPUT_ATTACK", "INPUT_ATTACK2", "INPUT_AIM", "INPUT_SELECT_WEAPON", "INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY" }
local TOLD_EVERY = 10.0 -- seconds between two lines in the log about it
local TIP_FIRST, TIP_EVERY, TIPS = 90.0, 600.0, 3 -- seconds with nothing going on, and how often in all
local BEEN = "been_other"
local TRAVEL = FADE * 2 + BLACK
-- Where they live, by day or by night. The places of their doors, a few metres off at most.
local HOMES = {
    { name = "Jason's house", x = -2350.0, y = -5536.6 },
    { name = "The motel in Port Gellhorn", x = -5362.8, y = 3483.1 },
    { name = "The Bayside apartment", x = -466.6, y = 1231.9 },
    { name = "Pegassi Residences", x = -28.6, y = -939.3 },
    { name = "The Watson Bay safehouse", x = -4582.7, y = -2945.8 },
}

Settings.switch({ tab = "Take Back Leonida", key = "home_door", label = "Other city from home", help = "At a home, the Do it key takes you to a Vice City full of zombies, and back.", default = true })
Settings.number({ tab = "Take Back Leonida", key = "home_reach", label = "How close to home", help = "How far from its door you can do that.", unit = " m", default = 25, min = 5, max = 100, step = 5, presets = { 10, 25, 50, 100 } })
Settings.switch({ tab = "Take Back Leonida", key = "home_mark", label = "Closest home on the map", help = "While you are in the other Vice City.", default = true })
Settings.switch({ tab = "Take Back Leonida", key = "home_fade", label = "Fade to black", help = "On the way to the other Vice City and back.", default = true })

Settings.switch({ tab = "Take Back Leonida", key = "home_weapons", label = "Weapons at home", help = "The game may lock them around your homes. This gives them back while a game runs.", default = true })
Settings.switch({ tab = "Take Back Leonida", key = "home_tips", label = "Tip on that city", help = "How to get there, until you have been there once.", default = true })

local cfg = Settings.values
local kit = Host.screens
local marks = Host.new_map_marks()

type Place = { name: string, x: number, y: number }

local Home = {}

local at: Place? = nil
local marked: Place?, mark = nil :: Place?, nil :: number?
local next_look = 0.0
local travels: number? = nil -- seconds since you set off
local arrive: (() -> ())? = nil
local neighbors = false
local next_told, next_unlock = 0.0, 0.0
local idle, tips = 0.0, 0

function Home.is_other(): boolean
    local roam = Outbreak.called(MODE)
    return roam ~= nil and roam.other == true and Outbreak.phase ~= "off"
end

local function travel(there: () -> ())
    if travels ~= nil then
        return
    end
    if kit ~= nil and cfg.home_fade then
        travels, arrive = 0.0, there
    else
        there()
    end
end

function Home.go()
    travel(function()
        local roam = Outbreak.called(MODE)
        if roam == nil then
            Notices.say("Take Back Leonida did not load. See vise.log")
            return
        end
        Host.log("home: off to the other Vice City")
        roam.to_other = true
        Host.save(BEEN, true)
        Outbreak.play(MODE)
    end)
end

function Home.back()
    travel(function()
        if Home.is_other() then
            Outbreak.finish("You are home again. The other Vice City is still there")
        end
    end)
end

local function closest(x: number, y: number): (Place, number)
    local best, least = HOMES[1], math.huge
    for _, home in HOMES do
        local away = math.sqrt((home.x - x) ^ 2 + (home.y - y) ^ 2)
        if away < least then
            best, least = home, away
        end
    end
    return best, least
end

local function unmark()
    if mark ~= nil then
        marks:remove_blip(mark)
    end
    marked, mark = nil, nil
end

local function look()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        at, neighbors = nil, false
        unmark()
        return
    end
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local home, away = closest(x, y)
    neighbors = away <= NEIGHBORS
    local roam = Outbreak.called(MODE)
    if not cfg.home_door or (roam ~= nil and roam.quest ~= nil) then -- a quest has a way back of its own
        at = nil
        unmark()
        return
    end
    local was = at
    at = if away <= cfg.home_reach + (if was == home then LEAVES else 0) then home else nil
    local other = Home.is_other()
    if at ~= nil and was ~= at then
        if other then
            Notices.say(string.format("%s. Press %s to go back to your own Vice City", home.name, UseKey.name()))
        elseif Outbreak.phase == "off" then
            Notices.say(string.format("%s. Press %s for the other Vice City", home.name, UseKey.name()))
        end
    end
    if not other or not cfg.home_mark or at ~= nil then
        unmark()
    elseif marked ~= home then
        unmark()
        marked = home
        mark = marks:add_coord_blip(home.x, home.y, z, { color = Host.MARK_WHITE, scale = 1.1 })
    end
end

-- The game can take your weapons away around a home. While zombies are about, that is no place to be without one.
local function unlock()
    if not cfg.home_weapons or not neighbors or Outbreak.phase == "off" then
        return
    end
    for _, control in TRIGGERS do -- for this frame only, so every frame
        Game.call("PAD::ENABLE_CONTROL_ACTION", "i32,u32->", 0, Host.hash(control))
    end
    if Game.now < next_unlock then
        return
    end
    next_unlock = Game.now + LOOK_EVERY
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    local locked = Game.call("WEAPON::_IS_WEAPON_SELECTION_DISABLED_FOR_PED", "h,i32->b", player, 0) == true
    if locked then
        Game.call("WEAPON::_ENABLE_WEAPON_SELECTION_FOR_PED", "h,b->", player, true)
    end
    if Game.now >= next_told and (locked or Host.key_held("MOUSE1")) then
        next_told = Game.now + TOLD_EVERY
        local shoots = Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true
        Host.log(string.format("home: near one, weapon 0x%08X, %s, %s", Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player) or 0, if locked then "locked, giving it back" else "not locked", if shoots then "shooting" else "not shooting"))
    end
end

-- Easy to miss: so it is said now and then, until you have been there.
local function tip(dt: number)
    if not cfg.home_tips or not cfg.home_door or tips >= TIPS or Outbreak.phase ~= "off" or Host.load(BEEN) == true then
        return
    end
    idle += dt
    if idle >= (if tips == 0 then TIP_FIRST else TIP_EVERY) then
        idle = 0
        tips += 1
        local key = UseKey.name()
        Notices.say(if cfg.phone_app then string.format("There is a Vice City that the zombies took: the GTO app on your phone, or %s at home", key) else string.format("There is a Vice City that the zombies took: press %s at any home of yours", key))
    end
end

local function ask()
    local other = Home.is_other()
    local items = if other
        then { { name = "Go back to your own Vice City", help = "The zombies there keep what they hold until you return.", run = Home.back } }
        else { { name = "Go to the other Vice City", help = "The same streets, but the zombies are winning. Come back to any home to leave.", run = Home.go } }
    table.insert(items, { name = "Stay here", help = "Nothing happens.", run = function() end })
    local open = Shop.open({
        title = "Home",
        fresh = true,
        items = items,
        price = function()
            return ""
        end,
        buy = function(item)
            Shop.close()
            item.run()
            return item.help
        end,
    })
    if not open then
        items[1].run() -- no lists in this VISE
    end
end

Events.on("tick", function(dt)
    marks:tick()
    if travels ~= nil then
        travels += dt
        if arrive ~= nil and travels >= FADE + BLACK / 2 then
            local there = arrive
            arrive = nil
            there()
        end
        if travels ~= nil and travels >= TRAVEL then
            travels = nil
        end
        return
    end
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
    end
    unlock()
    tip(dt)
    -- Another mode may have a use for the same key.
    if at ~= nil and (Outbreak.phase == "off" or Home.is_other()) and UseKey.pressed() then
        ask()
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if travels ~= nil then
            local dark = math.clamp(math.min(travels, TRAVEL - travels) / FADE, 0, 1)
            kit.draw.rect(0, 0, kit.draw.width(), 1080, { Look.INK[1], Look.INK[2], Look.INK[3], dark })
        end
    end)
end

Events.on("unload", function()
    marks:cleanup()
end)

return Home
end

parts["addons/hospital_bill"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: when a game of ours kills you, the hospital still sends its bill, out of the money of your story. This gives
-- back what went missing between your last moments and the time you are up again, once, and never more than that.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")

local PLACES = { { name = "wallet", key = 0x96F2DE61 }, { name = "bank", key = 0x545AA73A } }
local LOOK_EVERY = 1.0
local WAITS = 8.0 -- seconds the bill may take, once you are up again
local MOST = 20000 -- dollars; more than that is no hospital bill

Settings.switch({ tab = "Zombies", key = "hospital_bill", label = "Pay your hospital bill", help = "When you die in one of our games, you get back what the hospital takes.", default = true })

local had: { [string]: number } = {} -- while you were alive
local next_look = 0.0
local down, up_at = false, nil :: number?
local loaded: number? = nil -- which save it is; another one has money of its own

-- How much is there after adding `more`, or nil when the game does not say.
local function money(key: number, more: number): number?
    local there = Game.call("VISE::_ADD_CASH", "u32,i64->i64", key, more)
    return if type(there) == "number" and there >= 0 then there else nil
end

local function look()
    table.clear(had)
    loaded = Host.save_number()
    for _, place in PLACES do
        had[place.name] = money(place.key, 0) :: any
    end
end

-- The bank gets it through the game's own way of paying in. Changing the number there makes the game refuse to pay in or
-- out until the next load.
local function pay(place: any, amount: number): boolean
    if place.name ~= "bank" then
        return money(place.key, amount) ~= nil
    elseif not Host.has_native("VISE::_BANK_CREDIT") then
        Host.log("hospital: this VISE cannot pay into the bank")
        return false
    end
    local paid = Game.call("VISE::_BANK_CREDIT", "i64->i64", amount)
    return type(paid) == "number" and paid >= amount
end

local function give_back(): boolean
    local paid = 0
    for _, place in PLACES do
        local before, now = had[place.name], money(place.key, 0)
        if before ~= nil and now ~= nil and now < before and before - now <= MOST then
            if pay(place, before - now) then
                paid += before - now
                Host.log(string.format("hospital: $%d back in the %s", before - now, place.name))
            end
        end
    end
    if paid > 0 then
        Notices.say(string.format("The hospital took $%d. You got it back", paid))
    end
    return paid > 0
end

Events.on("tick", function()
    if Game.now < next_look then
        return
    end
    next_look = Game.now + LOOK_EVERY
    if not down and Outbreak.phase ~= "active" then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if next(had) ~= nil and Host.save_number() ~= loaded then
        down, up_at = false, nil
        table.clear(had)
        return
    end
    if Game.dead(player) then
        if not down and next(had) ~= nil then
            down = Settings.values.hospital_bill
        end
        up_at = nil
    elseif not down then
        if Settings.values.hospital_bill then
            look()
        end
    else
        up_at = up_at or Game.now
        if give_back() or Game.now - (up_at :: number) > WAITS then
            down, up_at = false, nil
            table.clear(had)
        end
    end
end)

-- Dead or not is looked at once a second, and dying ends most games at once.
Events.on("ended", function()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if next(had) ~= nil and Settings.values.hospital_bill and Game.exists(player) and Game.dead(player) then
        down = true
    elseif not down then
        table.clear(had)
    end
end)

return true
end

parts["addons/start_over"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: everything you have reached in the mod goes back to 0: your Holdout base, the quests, land, Bob Bucks and Keepers,
-- best scores, the daily challenge and what you have unlocked. Settings, your own presets and the game's own saves are not
-- touched, and neither are the notes of a quest that was cut short, because those bring you back to your story.
--
-- Something new that is kept from game to game goes into LONG, or its key starts with one of STARTS.

local Detour = require("@/core/joined_quests")("addons/detour")
local Events = require("@/core/joined_base")("core/events")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Quests = require("@/core/joined_quests")("quests/all")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Unlocks = require("@/core/joined_2")("core/unlocks")

local LONG = { "holdout", "upgrades", "land", "roam_land", "roam_land_free", "roam_land_other", "daily" }
local STARTS = { "best_", "won_", "beat_", "escort_won_", "evolved_yourself" }

local asked = false
local before: { [string]: any }? = nil -- what there was, until you play again

local function is_score(key: string): boolean
    for _, start in STARTS do
        if string.sub(key, 1, #start) == start then
            return Settings.item(key) == nil
        end
    end
    return false
end

-- Everything there is to forget, with what it is now.
local function progress(): { [string]: any }
    local keys = table.clone(LONG)
    for _, quest in Quests.list do
        table.insert(keys, "quest_" .. quest.key)
    end
    for _, unlock in Unlocks.list do
        table.insert(keys, unlock.goal)
    end
    for _, key in Host.short_keys() do
        if is_score(key) then
            table.insert(keys, key)
        end
    end
    local found = {}
    for _, key in keys do
        local value = Host.load(key)
        if value ~= nil and value ~= "" then
            found[key] = value
        end
    end
    return found
end

-- Those that keep it in mind as well read it again. Everything else reads it when a game starts.
local function read_again()
    local ok, upgrades = pcall(function(): any
        return require("@/core/joined_tricks")("core/upgrades")
    end)
    if ok and type(upgrades) == "table" and upgrades.load ~= nil then
        upgrades.load()
    end
    Unlocks.refresh()
end

local function busy(): boolean
    if Outbreak.phase == "off" and Detour.phase() == "off" then
        return false
    end
    Notices.say("End the game or the quest you are in first")
    return true
end

local function forget()
    if busy() then
        return
    end
    local found, count = progress(), 0
    for key in found do
        Host.save(key, nil)
        count += 1
    end
    read_again()
    if count > 0 then
        before = found
    end
    Host.log(string.format("start over: %d things forgotten", count))
    Notices.say(if count > 0 then "You are back at 0. If that was a mistake: Options, \"Bring my progress back\"" else "You are at 0 already")
end

local function bring_back()
    if busy() then
        return
    elseif before == nil then
        Notices.say("There is nothing to bring back")
        return
    end
    local lost = 0
    for key, value in before :: { [string]: any } do
        if not Host.save(key, value) then
            lost += 1
        end
    end
    if lost == 0 then
        before = nil
    end
    read_again()
    Host.log(string.format("start over: taken back, %d could not be saved", lost))
    Notices.say(if lost == 0 then "Your progress is back" else "Not all of it could be saved. Try it again")
end

Settings.action({
    tab = "Options",
    key = "start_over",
    label = "Start over at 0",
    help = "Forgets your progress in all modes and quests. It asks first. Your settings and your story stay.",
    run = function()
        asked = not busy()
    end,
    closes = true,
    everyday = true,
})
Settings.action({
    tab = "Options",
    key = "start_over_undo",
    label = "Bring my progress back",
    help = "Takes back \"Start over at 0\". Works until you play again or close the game.",
    run = bring_back,
    everyday = true,
})

Events.on("starting", function()
    before = nil
end)

Events.on("tick", function()
    if not asked then
        return
    end
    asked = false
    local opened = Shop.open({
        title = "Start over at 0?",
        fresh = true, -- on the first line, which changes nothing
        items = {
            { name = "No, keep everything", help = "Nothing changes." },
            { name = "Yes, back to 0", help = "Holdout, quests, land, Bob Bucks, Keepers, best scores and unlocks. Settings and your story stay.", yes = true },
        },
        price = function(): string
            return ""
        end,
        buy = function(item: any): string
            Shop.close()
            if item.yes then
                forget()
            end
            return ""
        end,
    })
    if not opened then
        Notices.say("This VISE cannot show the question, so nothing was changed")
    end
end)

return true
end

parts["addons/loaded_message"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: slides in once you can play, to show that the mod has loaded and which keys it uses.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Look = require("@/core/joined_screens")("ui/look")
local Makers = require("@/makers")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")

local WAIT = 1.0 -- seconds between the game being ready and the message
local STAY = 10.0
local SLIDE = 0.35
local WAITS_FOR_PAGE = 6.0 -- seconds; when the page that asks where to go takes longer, this comes before it
local W, H = 640, 226
local LEFT, SECOND = 226, 426 -- where the words start, and the second key

Settings.switch({ tab = "Display", key = "show_loaded", label = "Show a message on loading", help = "Tells you the mod is running, and its keys.", default = true })

local kit = Host.screens
local shown_for = -WAIT
local done = not Settings.values.show_loaded
local waited = 0.0
local under_page = false -- that page is up, so nobody could read this
local in_scene = false
local known = done

local function playing(): boolean
    return Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
        and Game.call("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") ~= true
        and Game.call("CAMERA::IS_SCREEN_FADED_OUT", "->b") ~= true
        and Game.call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") ~= true
end

local function keys(): (string, string)
    if require("@/core/joined_2")("core/use_key").on_pad() then
        return "LB + D-pad down", "opens the menu"
    end
    return Settings.values.start_key .. "  start", (Settings.values.panel_key or "VISE Menu") .. "  settings"
end

local function draw()
    local draw = kit.draw
    -- In from the right edge, and out the same way.
    local out = 1 - math.clamp(math.min(shown_for, STAY - shown_for) / SLIDE, 0, 1)
    local x, y = draw.width() - W - 20 + out * out * (W + 20), 30
    local card = draw.picture("@/assets/loaded.png")
    if card ~= nil then
        draw.image(card, x, y, W, H)
    else
        draw.rect(x + 10, y + 48, 612, 162, Look.INK)
        draw.rect(x + 16, y + 54, 600, 150, Look.YELLOW)
        draw.text("Grand Theft Oxygen", x + LEFT, y + 66, { size = 34, face = "heavy", color = Look.INK })
    end
    local outbreak, settings = keys()
    draw.text(string.format("Version 1.8.2, build %d%s", require("@/version").number, require("@/version").letter), x + LEFT, y + 109, { size = 23, face = "bold", color = Look.INK })
    draw.text("(by " .. Makers .. ")", x + LEFT, y + 137, { size = 17, face = "bold", color = Look.INK })
    draw.text(outbreak, x + LEFT, y + 169, { size = 24, face = "heavy", color = Look.INK })
    draw.text(settings, x + SECOND + (if require("@/core/joined_2")("core/use_key").on_pad() then 18 else 0), y + 169, { size = 24, face = "heavy", color = Look.INK })
end

Events.on("started", function() -- the keys are known by now
    done, known = true, true
end)

Events.on("tick", function(dt)
    if kit ~= nil and not known and not under_page and require("@/core/joined_quests")("addons/choose").showing() then
        done, under_page = false, true
    end
    if done then
        return
    end
    in_scene = not playing()
    if in_scene then
        return
    end
    if kit ~= nil then
        local quests = require("@/core/joined_quests")
        local choose = quests("addons/choose")
        if quests("addons/detour").phase() ~= "off" then -- you picked a quest, where the keys do nothing
            done = true
            return
        elseif choose.showing() then
            under_page = true
            return
        elseif under_page then -- all of its time, from here on
            under_page, shown_for, known = false, -0.3, true
            Host.log("loaded: the card with the keys comes up after the page")
        elseif shown_for < 0 and choose.coming() and waited < WAITS_FOR_PAGE then
            waited += dt
            return
        elseif shown_for >= 0 and kit.busy() then -- something else is over it
            return
        end
    end
    if shown_for < 0 and shown_for + dt >= 0 then
        Host.log("loaded: the card with the keys is up")
    end
    shown_for += dt
    if shown_for >= 0 and kit == nil then
        local outbreak, settings = keys()
        Notices.say("Loaded. " .. outbreak .. (if require("@/core/joined_2")("core/use_key").on_pad() then " " else ", ") .. settings)
        done = true
    elseif shown_for >= STAY then
        done = true
    end
end)

if kit ~= nil then
    Stage.hud(function()
        if not done and shown_for >= 0 and not in_scene and not kit.busy() then
            draw()
        end
    end)
end

return true
end

parts["addons/map_marks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: red marks on the minimap, larger for evolved zombies.

local Host = require("@/host")
local Events = require("@/core/joined_base")("core/events")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local OURS = "Our own"
Settings.choice({ tab = "Display", key = "map_colors", label = "Colors of the marks", help = "Ours are red, yellow, white and pink. Try the game's if ours look wrong. For new marks.", default = OURS, options = { OURS, "The game's" } })
local function pick_colors()
    Host.own_colors = Settings.values.map_colors == OURS
end
Settings.on_change("map_colors", pick_colors)
pick_colors()

-- The game has these colors for circles and takes no others. Others, such as blip_style_cop, _enemy and _heat_vehicle, show nothing.
local PINK = "Pink"
local CIRCLES = {
    [PINK] = Host.CIRCLE,
    ["Light blue"] = "blip_style_waypoint",
    ["Pale"] = "blip_style_activity",
}
Settings.choice({ tab = "Display", key = "circle_color", label = "Circles on the map", help = "For the outbreak, your land and places to look for. For new circles.", default = PINK, options = { PINK, "Light blue", "Pale" } })
local function pick_circles()
    Host.circle_style = CIRCLES[Settings.values.circle_color] or Host.CIRCLE
    Host.log("map: circles are " .. Host.circle_style)
end
Settings.on_change("circle_color", pick_circles)
pick_circles()
Settings.switch({ tab = "Display", key = "show_blips", label = "Show zombies on the map", help = "Red marks on the minimap.", default = true })
local DOTS = "Dots"
Settings.choice({ tab = "Display", key = "zombie_marks", label = "Zombies are", help = "The kind of mark. Pick the one you see best.", default = DOTS, options = { DOTS, "Pins" } })
-- The game's own dark red, with its small picture for people.
local RED, PERSON = Host.hash("blip_style_heat_vehicle"), Host.hash("blip_npc")

local blips = Host.new_map_marks()
local marks: { [Zombies.Zombie]: number } = {}

local made, missing = 0, 0 -- in this game, for the log

local function mark(z: Zombies.Zombie)
    if Rules.values.show_blips and not z.hidden and marks[z] == nil then
        local dots = Settings.values.zombie_marks == DOTS
        marks[z] = blips:add_entity_blip(z.ped, {
            color = if dots then nil else Host.MARK_RED,
            style = if dots then RED else nil,
            sprite = if dots then PERSON else nil,
            scale = if z.evolved then 1.2 else 0.7,
        })
        if marks[z] ~= nil then
            made += 1
        else
            missing += 1
        end
    end
end

local function unmark(z: Zombies.Zombie)
    if marks[z] ~= nil then
        blips:remove_blip(marks[z])
        marks[z] = nil
    end
end

Events.on("body_ready", mark)
Events.on("body_gone", unmark)
Events.on("hides", unmark)
Events.on("shows", mark)
Events.on("tick", function()
    blips:tick()
end)
Events.on("started", function()
    made, missing = 0, 0
end)
Events.on("ended", function()
    if made + missing > 0 then
        Host.log(string.format("map: %d zombies had a mark, %d times the game made none", made, missing))
    end
end)
Events.on("unload", function()
    blips:cleanup()
end)
local function redo()
    for _, z in Zombies.list do
        if Rules.values.show_blips then
            mark(z)
        else
            unmark(z)
        end
    end
end
Settings.on_change("show_blips", redo)
Settings.on_change("zombie_marks", function()
    for _, z in Zombies.list do
        unmark(z)
    end
    redo()
end)
Rules.on_change(redo)

return true
end

parts["addons/missing_note"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: says once per session that the Gruesome look cannot show, when the skins for it are not in the game. Without
-- them those zombies look like anybody else, and it seems as if the look does nothing.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")

local AFTER = 8.0 -- seconds; the start has a message of its own

local at: number? = nil
local told = false

Events.on("started", function()
    if not told and Kinds.gruesome() then
        at = Game.now + AFTER
    end
end)

Events.on("ended", function()
    at = nil
end)

Events.on("tick", function()
    if at == nil or Game.now < at then
        return
    end
    at = nil
    told = true
    local missing = Kinds.missing()
    if missing ~= nil then
        Notices.say(missing .. ". The All-In-One download adds them")
    end
end)
end

parts["addons/nights"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: after dark the zombies are faster, notice you from further off, and more of them run. At sunrise they calm down
-- again. An idea by khaosm0nst3r.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local TAB = "Nights"
local CHECK_EVERY = 1.0 -- seconds
local SUNRISE, SUNSET = 6.0, 20.0 -- when the game does not say
local DUSK = 0.5 -- hours: how long after sunset it is dark, and before sunrise it no longer is
local NOT_AT_ONCE = 12.0 -- seconds: when a game starts there are other words on the screen

Settings.switch({ tab = TAB, key = "nights", label = "Dangerous nights", help = "After dark they are faster, notice you from further off, and more of them run.", default = true })
Settings.number({ tab = TAB, key = "night_speed", label = "Speed at night", help = "100 is the same as by day.", unit = "%", default = 120, min = 100, max = 200, step = 5, presets = { 100, 110, 120, 140, 160 } })
Settings.number({ tab = TAB, key = "night_notice", label = "Sight at night", help = "How far off they notice people. 100 is the same as by day.", unit = "%", default = 150, min = 100, max = 300, step = 10, presets = { 100, 150, 200, 300 } })
Settings.number({ tab = TAB, key = "night_runners", label = "Runners at night", help = "How many of those that have not evolved run as fast as they can.", unit = "%", default = 35, min = 0, max = 100, step = 5, presets = { 0, 20, 35, 50, 100 } })

local cfg = Settings.values
local dark = false
local next_check = 0.0
local say_at: number? = nil
local quiet_until = 0.0

local Nights = {}

local function hour_of(native: string, otherwise: number): number
    local hour = Game.call(native, "->f32")
    return if type(hour) == "number" and hour > 0 and hour < 24 then hour else otherwise
end

local function is_dark(): boolean
    local hours, minutes = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32"), Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32")
    if type(hours) ~= "number" then
        return false
    end
    local now = hours + (if type(minutes) == "number" then minutes else 0) / 60
    return now >= hour_of("CLOCK::_GET_SUNSET_TIME", SUNSET) + DUSK or now < hour_of("CLOCK::_GET_SUNRISE_TIME", SUNRISE) - DUSK
end

function Nights.is_on(): boolean
    return dark
end

local function at_night(key: string): (any) -> any
    return function(value)
        return if dark and type(value) == "number" then value * cfg[key] / 100 else value
    end
end
Rules.also("speed_percent", at_night("night_speed"))
Rules.also("notice_range", at_night("night_notice"))

local function pick_runners()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    for _, z in Zombies.everyone() do
        local runs = false
        if dark and not z.evolved and not z.lame and not z.boss and z.ped ~= player then
            z.legs = z.legs or math.random()
            runs = z.legs * 100 < cfg.night_runners
        end
        if runs ~= (z.runs == true) then
            z.runs = runs
            z.staggers = false -- it gets the walk that goes with it
        end
    end
end

Events.on("tick", function()
    if Outbreak.phase == "off" then
        dark, say_at = false, nil
        return
    elseif Game.now < next_check then
        return
    end
    next_check = Game.now + CHECK_EVERY
    local now = cfg.nights and is_dark()
    if now ~= dark then
        dark = now
        Host.log(if now then "nights: it is dark, they are more dangerous now" else "nights: they calm down")
        if now then
            say_at = quiet_until
        else
            say_at = nil
            if cfg.nights then
                Notices.say("The sun is up. They calm down")
            end
        end
    end
    if say_at ~= nil and Game.now >= say_at then
        say_at = nil
        if not (Outbreak.mode ~= nil and (Outbreak.mode :: any).silent) then
            Notices.say("It is dark. They are faster now, and more of them run")
        end
    end
    pick_runners()
end)

Events.on("starting", function()
    quiet_until = Game.now + NOT_AT_ONCE
end)

Settings.action({
    tab = "Testing",
    key = "test_night",
    label = "Night or day",
    help = "Sets the clock to 11 at night, or to 2 in the afternoon.",
    run = function()
        Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", if is_dark() then 14 else 23, 0, 0, false)
    end,
    closes = true,
})

return Nights
end

parts["addons/noise"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: every shot draws the zombies around to whoever fired it: you, an officer or anyone else. Blades, bats and fists are quiet. An idea by khaosm0nst3r.
-- Where all of them come for you anyway, as in Rounds, it makes no difference.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Hits = require("@/core/joined_screens")("core/hits")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Rules = require("@/core/joined_base")("core/rules")
local Settings = require("@/core/joined_base")("core/settings")
local Zombies = require("@/core/zombies")

local TAB = "Nights"
local AGAIN_EVERY = 0.5 -- seconds; one burst is one noise
local LOG_EVERY = 5.0

Settings.switch({ tab = TAB, key = "noise", label = "Gunshots draw them", help = "Whoever hears a shot of yours comes for you. Blades, bats and fists are quiet.", default = true })
Settings.number({ tab = TAB, key = "noise_range", label = "They hear shots within", help = "How far a shot can be heard.", unit = " m", default = 70, min = 10, max = 200, step = 10, presets = { 30, 50, 70, 100, 150, 200 } })
Settings.number({ tab = TAB, key = "noise_seconds", label = "They keep coming for", help = "Counted from your last shot.", unit = " s", default = 15, min = 5, max = 60, step = 5, presets = { 5, 10, 15, 30, 60 } })
Settings.switch({ tab = TAB, key = "noise_silencer", label = "Silencers keep it quiet", help = "With one on your gun nobody hears it.", default = true })
Settings.switch({ tab = TAB, key = "noise_others", label = "Others' shots draw them too", help = "They go after whoever is shooting, such as the police. Off: only after you.", default = true })

local cfg = Rules.values
local next_noise, next_log = 0.0, 0.0
local told = false

local function is_loud(player: string): boolean
    local weapon = Hits.weapon(player)
    if weapon == 0 then
        return Game.in_vehicle(player) -- out of a vehicle the game does not always say with what
    end
    for _, quiet in { "WEAPON::IS_WEAPON_MELEE_WEAPON", "WEAPON::_IS_WEAPON_THROWABLE", "WEAPON::_IS_WEAPON_SILENT" } do
        if Game.call(quiet, "u32->b", weapon) == true then
            return false
        end
    end
    return not cfg.noise_silencer or Game.call("WEAPON::_IS_PED_CURRENT_WEAPON_SILENCED", "h->b", player) ~= true
end

-- The others with a gun, looked for among a few people a frame, and what they fired.
local UNARMED = 0xA2719263
local LOOKS_AT, MOST_GUNS = 3, 8 -- people a frame, and people with a gun we listen to
local KEEPS_TO, KEEPS_GUN = 3.0, 4.0 -- seconds a zombie keeps to the one it heard, and until somebody's gun is looked at again
local guns: { [string]: number } = {} -- who has one, and until when we take that for granted
local fired: { [string]: number } = {} -- when their next shot counts
local turn, others_heard = 0, 0

local function find_guns()
    local people = Zombies.people()
    for _ = 1, math.min(LOOKS_AT, #people) do
        turn = turn % #people + 1
        local ped = people[turn]
        if guns[ped] == nil and Game.exists(ped) and not Game.dead(ped) and not Zombies.is_zombie(ped) then
            local weapon = Hits.weapon(ped)
            if weapon ~= 0 and weapon ~= UNARMED and is_loud(ped) then
                guns[ped] = Game.now + KEEPS_GUN
            end
        end
    end
end

local function listen()
    find_guns()
    local count = 0
    for ped, till in guns do
        count += 1
        if Game.now > till or count > MOST_GUNS or not Game.exists(ped) or Game.dead(ped) or Zombies.is_zombie(ped) then
            guns[ped], fired[ped] = nil, nil
        elseif Game.now >= (fired[ped] or 0) and Game.call("PED::IS_PED_SHOOTING", "h->b", ped) == true then
            fired[ped], guns[ped] = Game.now + AGAIN_EVERY, Game.now + KEEPS_GUN
            local x, y, z = Game.position(ped)
            for _, one in Zombies.list do
                local busy = Game.now < one.called_until and (one.called_only or (one.called_to ~= ped and Game.now < one.called_until - cfg.noise_seconds + KEEPS_TO))
                if x ~= nil and not busy and Game.exists(one.ped) then
                    local zx, zy, zz = Game.position(one.ped)
                    if zx ~= nil and Game.distance(x, y, z, zx, zy, zz) <= cfg.noise_range then
                        if one.called_to ~= ped or Game.now >= one.called_until then
                            others_heard += 1
                        end
                        one.called_to, one.called_until, one.called_only = ped, Game.now + cfg.noise_seconds, false
                    end
                end
            end
        end
    end
    if others_heard > 0 and Game.now >= next_log then
        next_log = Game.now + LOG_EVERY
        Host.log(string.format("noise: %d of them turned to somebody else who was shooting", others_heard))
        others_heard = 0
    end
end

Events.on("tick", function()
    if Outbreak.phase == "off" or not cfg.noise or cfg.hunt_you or #Zombies.list == 0 then
        return
    end
    if cfg.noise_others then
        listen()
    end
    if Game.now < next_noise then
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) or Zombies.is_zombie(player) or Game.call("PED::IS_PED_SHOOTING", "h->b", player) ~= true then
        return
    end
    next_noise = Game.now + AGAIN_EVERY
    local x, y, z = Game.position(player)
    if x == nil or not is_loud(player) then
        return
    end
    local heard = Zombies.lure(x, y, z, player, cfg.noise_range, cfg.noise_seconds)
    if heard > 0 and Game.now >= next_log then
        next_log = Game.now + LOG_EVERY
        Host.log(string.format("noise: %d of them heard your shot", heard))
    end
    if heard > 0 and not told then
        told = true
        Notices.say("They heard that. Blades, bats and fists are quiet")
    end
end)

Events.on("starting", function()
    told, others_heard = false, 0
    table.clear(guns)
    table.clear(fired)
end)

return true
end

parts["addons/phone"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: an app on the phone that starts a mode or ends it. Everything else stays in our own settings, and
-- one line of it opens those. It is on the screen of the phone (phone_screen.luau). Where that does not work, or when it
-- is switched off, our own list opens. That one waits until the phone is put away, because both read the same keys.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Home = require("@/core/joined_extras")("addons/home")
local Host = require("@/host")
local Input = require("@/core/joined_extras")("addons/phone_input")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Screen = require("@/core/joined_extras")("addons/phone_screen")
local Settings = require("@/core/joined_base")("core/settings")
local Shop = require("@/core/joined_screens")("ui/shop")
local Pages = require("@/core/joined_base")("ui/pages")

-- VISE tells when the app is opened, but in the game it never did on foot. So these count too while it is the one picked.
-- E is not one of them: on the phone it goes to the next app.
local AGAIN_EVERY = 10.0 -- seconds between tries to put it on the phone
local TRIES = 5
local FIRST = 6 -- modes on the first page of the list; all of them on one would not fit
local PAGES = { "Survive", "Missions", "Free play" } -- as in the menu, see Pages.modes
local DEAF = 1.0 -- seconds after our list has closed; what you pressed in it may have opened the app again

Settings.switch({ tab = "Keys", key = "phone_app", label = "App on the phone", help = "Pick a mode and start it from your phone.", default = true })
Settings.switch({ tab = "Keys", key = "phone_screen", label = "The app is on the phone's screen", help = "Off: a list opens beside it once you put the phone away.", default = true })
Settings.switch({ tab = "Keys", key = "phone_real", label = "The app looks like the phone's own", help = "Off: it is drawn over the glass.", default = true })
Settings.switch({ tab = "Keys", key = "phone_cards", label = "The app shows big cards", help = "One card for each mode, in three tabs. Off: one long list, as before.", default = true })

local cfg = Settings.values

local id: number? = nil
local tries, next_try = 0, 0.0
local wanted = false -- the app was opened, and its list still has to come
local deaf_until = 0.0
local quest: string? = nil -- picked on the phone, and starts once it is put away

-- They have a card each. In the list they are behind "Where to?".
local QUESTS = { { key = "bad_can", name = "The Bad Can" }, { key = "loop", name = "The Loop" }, { key = "other_side", name = "The Other Side" } }

local function quest_rows(): { any }
    local rows = {}
    for _, one in QUESTS do
        table.insert(rows, { name = one.name, run = function()
            quest = one.key
            if Host.phone_is_out() then
                Notices.say("Put your phone away, then it starts")
            end
        end })
    end
    return rows
end

local function all_items(): { any }
    local items: { any } = {}
    local n = 0
    if Outbreak.phase ~= "off" and Outbreak.mode ~= nil then
        table.insert(items, { group = PAGES[1], name = "End " .. (if Home.is_other() then "your trip" else Outbreak.mode.name), row = if Home.is_other() then "Go back home" else "End this game", help = "Every zombie drops.", run = if Home.is_other() then Home.back else Outbreak.toggle })
    end
    local on: any = if Outbreak.phase ~= "off" and not Home.is_other() then Outbreak.mode else nil
    if on ~= nil and on.explain ~= nil then
        table.insert(items, { group = PAGES[1], name = "How to play", help = "What to do now, and how it all goes together.", explains = true, run = on.explain })
    end
    if not Home.is_other() and Outbreak.phase == "off" then
        table.insert(items, { group = PAGES[1], name = "Where to?", help = "The story, our quests or the game modes.", run = function()
            Events.fire("where_to")
        end })
    end
    for _, name in Pages.modes() do
        if name ~= "Testing" then
            n += 1
            table.insert(items, {
                group = Pages.mode_group(name) or PAGES[3],
                name = name,
                help = Pages.about(name),
                run = function()
                    Outbreak.play(name)
                end,
            })
            if n == FIRST then -- on the page that comes up first, so that nobody has to look for it
                table.insert(items, { group = PAGES[1], name = "All settings", help = "Opens the full menu of the mod.", run = function()
                    Events.fire("open_settings")
                end })
            end
        end
    end
    if not Home.is_other() then
        table.insert(items, { group = PAGES[3], name = "The other Vice City", help = "Take Back Leonida where much of the city is already theirs, and nobody wins.", run = Home.go })
    end
    return items
end

-- While something is on, only what ends it, so that nobody starts a second game by mistake.
local function on_the_phone(): boolean
    local rows, last = {}, nil
    local items = all_items()
    local ends = items[1] ~= nil and items[1].row ~= nil
    for i, item in items do
        local row = { name = item.row or item.name, run = item.run }
        if item.name == "All settings" then
            last = row -- at the end, as on any phone
            row.run = function()
                Notices.say("Put your phone away, then the settings open")
                item.run()
            end
        elseif item.name == "Where to?" then
            row.run = function()
                Notices.say("Put your phone away, then the page opens")
                item.run()
            end
            if not ends and Screen.knows(row.name) then -- its pictures may not have this row
                table.insert(rows, row)
            end
        elseif i == 1 or not ends or item.explains then
            table.insert(rows, row)
        end
    end
    table.insert(rows, last)
    -- a press too many must not end the game: the settings, the last line, are picked first then
    return id ~= nil and Screen.open(id, rows, ends, if ends then nil else quest_rows())
end

local function show()
    local items = all_items()
    local open = Shop.open({
        title = "Grand Theft Oxygen",
        fresh = true,
        items = items,
        price = function()
            return ""
        end,
        buy = function(item)
            Shop.close()
            item.run()
            return item.help
        end,
    })
    if not open then
        Notices.say("This VISE cannot show the list")
    end
end

local function pressed(): string?
    if Host.screens ~= nil and Host.screens.busy() then
        return nil
    end
    return Input.pressed("pick") or (if Host.key_pressed("MOUSE1") then "the mouse" else nil)
end

local function put_on_phone()
    if tries >= TRIES or Game.now < next_try or not Game.exists(Game.call("PLAYER::PLAYER_PED_ID", "->h")) then
        return
    end
    tries, next_try = tries + 1, Game.now + AGAIN_EVERY
    local new, why = Host.phone_app("gto_modes", "GTO", "@/assets/phone.png")
    id = new
    if new ~= nil then
        Host.log("phone: our app is on it the next time it comes out")
    elseif tries == 1 or tries == TRIES then
        Host.log("phone: no app: " .. tostring(why))
    end
end

local function take_off()
    if id ~= nil then
        Host.remove_phone_app(id)
        id = nil
    end
    tries, next_try, wanted, quest = 0, 0.0, false, nil
    Screen.close()
end

Events.on("tick", function()
    if not cfg.phone_app then
        take_off()
        return
    elseif id == nil then
        put_on_phone()
        return
    end
    local opened = Host.phone_app_opened(id)
    Input.tick(Host.phone_is_out())
    Screen.tick()
    if not opened and not wanted and not Screen.is_open() and Game.now >= deaf_until and Host.phone_app_picked(id) then
        local how = pressed()
        if how ~= nil then
            opened = true
            Host.log("phone: opened by " .. how)
        end
    end
    if Shop.is_open() or Screen.is_open() then
        deaf_until = Game.now + DEAF
    elseif opened and Game.now >= deaf_until and not wanted then
        Host.log("phone: our app was opened")
        if cfg.phone_screen and Host.phone_is_out() and on_the_phone() then
            return
        end
        wanted = true
        Screen.hush()
        if Host.phone_is_out() then
            Notices.say("Put your phone away to pick a mode")
        end
    end
    if quest ~= nil and Outbreak.phase ~= "off" then
        quest = nil -- something else was started since
    elseif quest ~= nil and not Host.phone_is_out() then
        local key = quest
        quest = nil
        Events.fire("start_quest", key)
    end
    if wanted and not Host.phone_is_out() and (Host.screens == nil or not Host.screens.busy()) then
        wanted = false
        show()
    end
end)

Events.on("unload", take_off)

return true
end

parts["addons/phone_input"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What is pressed on the phone. VISE reads the keyboard and most controllers. On some runners it sees no controller although the game
-- does (bug 254), so the game's own controls for its menus are asked as well.

local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

type What = "pick" | "back" | "up" | "down" | "left" | "right"

local KEYS: { [What]: { string } } = { pick = { "RETURN", "SPACE" }, back = { "BACK" }, up = { "UP" }, down = { "DOWN" }, left = { "LEFT" }, right = { "RIGHT" } }
local BUTTONS: { [What]: string } = { pick = "A", back = "B", up = "DPAD_UP", down = "DPAD_DOWN", left = "DPAD_LEFT", right = "DPAD_RIGHT" }
local ENDS: { [What]: string } = { pick = "ACCEPT", back = "CANCEL", up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT" }
local MENUS = { "FRONTEND_", "GAME_MENU_" }
local ORDER: { What } = { "pick", "back", "up", "down", "left", "right" }
local QUIET = 0.25 -- seconds after a key or button that VISE saw: the game tells of the same press a little later

local Input = {}

local was: { [What]: boolean } = {}
local new: { [What]: boolean } = {}
local quiet_until = 0.0
local first = true

-- Every frame while the phone is out, before anybody asks what is pressed. A control that is down from the start doesn't count.
function Input.tick(out: boolean)
    table.clear(new)
    if not out then
        first = true
        return
    end
    if Game.now < quiet_until - QUIET then -- a new start
        quiet_until = 0.0
    end
    for _, what in ORDER do
        local down = false
        for _, menu in MENUS do
            down = down or Game.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, Host.hash("INPUT_" .. menu .. ENDS[what])) == true
        end
        if down and not was[what] and not first and Game.now >= quiet_until then
            new[what] = true
        end
        was[what] = down
    end
    if first then
        first = false
        Host.log("phone: " .. Host.controller())
    end
end

-- How it was pressed in this frame, or nothing. Ask once a frame.
function Input.pressed(what: What): string?
    for _, key in KEYS[what] do
        if Host.key_pressed(key) then
            quiet_until = Game.now + QUIET
            return "the key " .. key
        end
    end
    if Host.button_pressed(BUTTONS[what]) then
        quiet_until = Game.now + QUIET
        return "the button " .. BUTTONS[what]
    end
    if new[what] and Game.now >= quiet_until then
        new[what] = false
        quiet_until = Game.now + QUIET
        return "the game's own control"
    end
    return nil
end

return Input
end

parts["addons/phone_page"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- A page of ours on the real screen of the phone, painted by the phone itself, with the light and the dirt of its glass.
-- The phone takes it as its wallpaper, and the plugin of the mod (plugins/gto-phone.asi, source in native/) takes the
-- icons and the reminders off it while it is up, and puts everything back afterwards. Without the plugin, or in another
-- version of the game, phone_screen.luau draws over the glass instead.
--
-- A page is a picture for every line that can be the picked one: assets/phone/<page>_<line>.png, made from
-- art/phone_pages.html. Its lines are here and there, in the same order.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")

local TELL, SAYS = "gto.phone", "gto.phone.says"
local MODES = { "Where to?", "Outbreak", "Rounds", "Swarm", "Last Breath", "Safehouse", "Holdout", "Escort", "Scavenger hunt", "Clean-Up Crew", "Last Bus Out", "Take Back Leonida", "Play as the zombie", "The other Vice City", "All settings" }
local PAGES: { [string]: { string } } = {
    modes = MODES,
    game = { "End this game", "All settings" },
    guide = { "How to play", "End this game", "All settings" },
    trip = { "Go back home", "All settings" },
}
local ICONS, REMINDERS, NAME, KEYS = 1, 2, 4, 8 -- what comes off the home screen; with its keys on, Space opens the app you had picked there
local ASK_EVERY, ASKS = 3.0, 5 -- seconds between questions to the plugin
local AGAIN_EVERY = 0.5 -- seconds; the phone may bring a reminder back while our page is up
local ANSWERS_WITHIN = 1.5
local PICK_AFTER = 1.0 -- seconds after the page is gone. By then the plugin has had the phone highlight our app again, not its first one
local DROP_AFTER, DROP_TRIES = 1.0, 10 -- seconds after the page is gone, and how often to try

local Page = {}

local ready = false
local asks, next_ask = 0, 0.0
local pictures: { [string]: string } = {}
local up: string? = nil -- the picture that is on
local next_show, waits_since = 0.0, nil :: number?
local failed = false
local drop_at, drops = math.huge, 0
local pick_at = math.huge

local function tell(what: string)
    Host.tell_plugin(TELL, what)
end

local function send(key: string)
    tell(string.format("show %s %d", key, ICONS + REMINDERS + NAME + KEYS))
    next_show = Game.now + AGAIN_EVERY
    waits_since = waits_since or Game.now
end

local function fail(why: string)
    failed, ready, waits_since = true, false, nil
    Host.log("phone page: " .. why .. ". The app is drawn over the glass instead")
end

Host.on_plugin(SAYS, function(text: string)
    if text == "ready 1" then
        ready = true
        Host.log("phone page: the plugin is there, our page goes on the phone's own screen")
    elseif text == "ready 0" then
        ready, asks = false, ASKS
        Host.log("phone page: the plugin does not fit this game. The app is drawn over the glass instead")
    elseif string.sub(text, 1, 6) == "shown " then
        waits_since = nil
    elseif string.sub(text, 1, 5) == "pick " then
        Host.log("phone page: " .. text)
    elseif string.sub(text, 1, 3) == "no " and up ~= nil then
        fail("the phone would not take it (" .. text .. ")")
        if text == "no error" then
            asks = ASKS -- the plugin has had enough for this time
        end
    end
end)

-- The page these lines are on, and what each does in its order. Nil when one of them is on no page.
function Page.fit(rows: { any }): (string?, { any })
    local name = if rows[1] == nil then nil elseif rows[1].name == "End this game" then (if rows[2].name == "How to play" then "guide" else "game") elseif rows[1].name == "Go back home" then "trip" else "modes"
    local out = {}
    for _, wanted in PAGES[name or ""] or {} do
        for _, row in rows do
            if row.name == wanted then
                table.insert(out, row)
                break
            end
        end
    end
    if name == nil or #out ~= #PAGES[name] or (name == "modes" and #rows ~= #MODES) then
        return nil, {}
    end
    return name, out
end

function Page.ready(): boolean
    return ready
end

-- Puts a page on the phone with this line picked. False when it cannot.
function Page.show(name: string, line: number): boolean
    if not ready then
        return false
    end
    local file = string.format("%s_%d", name, line)
    local key = pictures[file]
    if key == nil then
        key = Host.load_picture("@/assets/phone/" .. file .. ".png")
        if key == nil then
            fail("no picture " .. file)
            return false
        end
        pictures[file] = key
    end
    up, failed, drop_at, pick_at = key, false, math.huge, math.huge
    send(key)
    return true
end

-- Whether it is up, and stayed so.
function Page.stands(): boolean
    return up ~= nil and not failed
end

function Page.hide()
    if up ~= nil then
        up, waits_since = nil, nil
        tell("back")
        drop_at, drops = Game.now + DROP_AFTER, 0
        pick_at = Game.now + PICK_AFTER
    end
end

-- Every frame while the app is on the phone at all.
function Page.tick()
    if not ready and asks < ASKS and Game.now >= next_ask then
        asks, next_ask = asks + 1, Game.now + ASK_EVERY
        tell("hello")
    end
    if Game.now >= pick_at then
        pick_at = math.huge
        tell("pick") -- how it went, for the log
    end
    if up ~= nil and not failed then
        if waits_since ~= nil and Game.now - waits_since > ANSWERS_WITHIN then
            fail("the plugin does not answer")
        elseif Game.now >= next_show then
            send(up)
        end
    elseif Game.now >= drop_at then -- the pictures are big, and there is room for 64 of all mods together
        for file, key in pictures do
            if Host.drop_picture(key) then
                pictures[file] = nil
            end
        end
        drops += 1
        drop_at = if next(pictures) == nil or drops >= DROP_TRIES then math.huge else Game.now + DROP_AFTER
    end
end

Events.on("unload", Page.hide)

return Page
end

parts["addons/phone_cards"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The app on the phone as cards: three tabs above, one card with a picture and Start, two buttons below. This is only which of
-- them is picked and where a key takes you. phone_screen.luau reads the keys, phone_page.luau puts the picture on the phone.
--
-- There is a picture for each of them: assets/phone/card_<n>.png, tab_<n>.png (the tab picked, with its first card) and
-- more_<n>.png (a button picked), made from art/phone_cards.html, which has the same names in the same order.

type Spot = { at: "card" | "tab" | "more", n: number, card: number } -- `card` is the one you come back to

local TABS = {
    { "Outbreak", "Rounds", "Swarm", "Last Breath", "Safehouse", "Holdout" },
    { "The Bad Can", "The Loop", "The Other Side", "Escort", "Scavenger hunt", "Clean-Up Crew", "Last Bus Out" },
    { "Take Back Leonida", "Play as the zombie", "The other Vice City" },
}
local MORE = { "Where to?", "All settings" }

local CARDS: { string } = {}
local TAB_OF: { number } = {} -- by card
local FIRST: { number } = {} -- by tab
for i, tab in TABS do
    FIRST[i] = #CARDS + 1
    for _, name in tab do
        table.insert(CARDS, name)
        table.insert(TAB_OF, i)
    end
end

local Cards = {}

local last = 1 -- the card that was started last, for the next time

-- The rows by name, when there is one for every card and button and none is left over. Else the app is a list.
function Cards.fit(rows: { any }, quests: { any }): { [string]: any }?
    local by: { [string]: any } = {}
    local n = 0
    for _, list in { rows, quests } do
        for _, row in list do
            by[row.name] = row
            n += 1
        end
    end
    for _, list in { CARDS, MORE } do
        for _, name in list do
            if by[name] == nil then
                return nil
            end
        end
    end
    return if n == #CARDS + #MORE then by else nil
end

function Cards.first(): Spot
    return { at = "card", n = last, card = last }
end

function Cards.name(spot: Spot): string
    return if spot.at == "more" then MORE[spot.n] else CARDS[spot.card]
end

-- Where "left", "right", "up" or "down" leads. The cards go round, from one tab into the next.
function Cards.go(spot: Spot, way: string): Spot
    local step = if way == "right" then 1 elseif way == "left" then -1 else 0
    local at, n, card = spot.at, spot.n, spot.card
    if at == "card" then
        if way == "up" then -- the tab shows its first card
            local tab = TAB_OF[card]
            return { at = "tab", n = tab, card = FIRST[tab] }
        elseif way == "down" then
            return { at = "more", n = 1, card = card }
        end
        card = (card - 1 + step) % #CARDS + 1
        return { at = "card", n = card, card = card }
    elseif at == "tab" then
        if way == "down" then
            return { at = "card", n = card, card = card }
        end
        n = (n - 1 + step) % #TABS + 1
        return { at = "tab", n = n, card = FIRST[n] }
    elseif way == "up" then
        return { at = "card", n = card, card = card }
    end
    return { at = "more", n = (n - 1 + step) % #MORE + 1, card = card }
end

function Cards.started(spot: Spot)
    if spot.at == "card" then
        last = spot.card
    end
end

return Cards
end

parts["addons/phone_screen"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The app on the phone: which card (phone_cards.luau) or line is picked, and the keys. The phone paints it itself (phone_page.luau). Where that does
-- not work, or when it is switched off, this looks where the phone in your hand is on the screen, and lays a picture over
-- its glass in narrow strips that lean and shrink with it.
--
-- The words of that picture are in assets/phone_screen.png, made from art/phone_screen.html. A row that is not in there is left out: add
-- it to both lists.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Input = require("@/core/joined_extras")("addons/phone_input")
local Cards = require("@/core/joined_extras")("addons/phone_cards")
local Page = require("@/core/joined_extras")("addons/phone_page")
local Settings = require("@/core/joined_base")("core/settings")
local Stage = require("@/core/joined_base")("ui/stage")

local ROWS = { "Outbreak", "Rounds", "Swarm", "Play as the zombie", "Scavenger hunt", "Last Breath", "Escort", "Clean-Up Crew", "Safehouse", "Last Bus Out", "Take Back Leonida", "The other Vice City", "All settings", "End this game", "Go back home", "Where to?", "Holdout" }
local EMPTY = 18 -- the row without words
local PICTURE = "@/assets/phone_screen.png"
local WIDE, HIGH = 864, 1348 -- of the picture, in the measure its rows are made in
local HEAD, ROW, FOOT = 156, 62, 116 -- how high the pieces are, in the same measure
local HEAD_AT, FOOT_AT = 1116, 1116 -- how far down in the picture
local SHOWN = 8 -- rows at once
local TALL = HEAD + SHOWN * ROW + FOOT
-- Where the head and the foot are cut in two: above their words. A cut through words shows when the phone leans.
local HEAD_CUT, FOOT_CUT = 62, 44
local STEP, PIECES = 1.5, 22 -- how much lower the next piece may be, and how many one strip may have
local STRIPS = 12 -- two for the head, two for the foot, and the rows
local MOST = 370 -- the game leaves out what comes after 400 sprites in a frame, and other mods draw too
local SPRITE = "GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV"
local SIDE, TOP, BOTTOM = 0.04, 0.07, 0.1 -- how much of the phone is around its glass
local MESSAGES = 0xC44A10D7 -- where the phone's own screens get theirs
local HUSH = 0.3 -- seconds after a press in which the phone does not hear of it
local REST = 0.2 -- seconds between two steps, because one press can arrive twice
local LOST = 0.6 -- seconds without seeing the phone, and the app closes

type Row = { name: string, run: () -> () }
type Point = { x: number, y: number }
type Glass = { tl: Point, tr: Point, bl: Point, br: Point }

local cfg = Settings.values
local kit = Host.screens
local Screen = {}

local open = false
local page: string? = nil -- the one the phone shows itself; without it we draw
local page_at = 0
local cards: { [string]: Row }? = nil -- by name, while the phone shows the cards
local spot = Cards.first()
local rows: { Row } = {}
local at, first = 1, 1
local glass: Glass? = nil
local seen_at, hush_until, rest_until = 0.0, 0.0, 0.0
local sizes: { [string]: { number } } = {}
local told = ""
local claimed: number? = nil
local others = 0 -- how many pieces everything else of the mod drew a frame ago
local let_go = false -- the key that opened the app has come up again. Before that, nothing counts

local function tell(what: string)
    if what ~= told then
        told = what
        Host.log("phone screen: " .. what)
    end
end

-- The phone in the player's hand, and its smallest and largest corner.
local function phone(player: string): (string?, { number }?)
    local held = Game.call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "h->h", player)
    if not Game.exists(held) then
        return nil, nil
    end
    local model = Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", held)
    if model == nil or model ~= Game.call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u64", player) then
        return nil, nil
    end
    local size = sizes[model]
    if size == nil then
        local low, high = buffer.create(16), buffer.create(16)
        Game.call("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high)
        size = {}
        for i = 0, 2 do
            size[i + 1], size[i + 4] = buffer.readf32(low, i * 4), buffer.readf32(high, i * 4)
        end
        sizes[model] = size
        Host.log(string.format("phone screen: the phone is %.3f by %.3f by %.3f", size[4] - size[1], size[5] - size[2], size[6] - size[3]))
    end
    return held, size
end

-- Which of the three ways of the phone is its thickness, which its width and which its height.
local function ways(size: { number }): (number, number, number)
    local order = { 1, 2, 3 }
    table.sort(order, function(a, b)
        return size[a + 3] - size[a] < size[b + 3] - size[b]
    end)
    return order[1], order[2], order[3]
end

-- Where the glass is on the screen, each corner from 0 to 1. Nothing when it cannot be seen.
local function find(player: string): Glass?
    local held, size = phone(player)
    if held == nil or size == nil then
        return nil
    end
    local thin, wide, tall = ways(size)
    if size[tall + 3] - size[tall] < 0.05 then
        return nil
    end
    local function place(t: number, w: number, h: number): (number?, number, number)
        local p = { 0, 0, 0 }
        for way, part in { [thin] = t, [wide] = w, [tall] = h } do
            p[way] = size[way] + (size[way + 3] - size[way]) * part
        end
        return Game.call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", held, p[1], p[2], p[3])
    end
    -- The glass is on the side of the one who holds it. From behind there is nothing to see.
    local px, py, pz = Game.position(player)
    local cx, cy, cz = Game.call("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local ax, ay, az = place(0, 0.5, 0.5)
    local bx, by, bz = place(1, 0.5, 0.5)
    if px == nil or cx == nil or ax == nil or bx == nil then
        return nil
    end
    local front = if Game.distance(ax, ay, az, px, py, pz + 0.65) < Game.distance(bx, by, bz, px, py, pz + 0.65) then 0 else 1
    local nearer = if Game.distance(ax, ay, az, cx, cy, cz) < Game.distance(bx, by, bz, cx, cy, cz) then 0 else 1
    if front ~= nearer then
        return nil
    end
    local _, _, low_z = place(front, 0.5, 0)
    local _, _, high_z = place(front, 0.5, 1)
    local up = if low_z ~= nil and high_z ~= nil and high_z < low_z then 0 else 1 -- which end is the upper one
    local function corner(w: number, top: boolean): Point?
        local h = if top then 1 - TOP else BOTTOM
        local x, y, z = place(front, w, if up == 1 then h else 1 - h)
        if x == nil then
            return nil
        end
        local sx, sy = Game.on_screen(x, y, z)
        return if sx ~= nil then { x = sx, y = sy } else nil
    end
    local tl, tr, bl, br = corner(SIDE, true), corner(1 - SIDE, true), corner(SIDE, false), corner(1 - SIDE, false)
    if tl == nil or tr == nil or bl == nil or br == nil then
        return nil
    end
    if tl.x > tr.x then
        tl, tr, bl, br = tr, tl, br, bl
    end
    return { tl = tl, tr = tr, bl = bl, br = br }
end

-- One strip of the picture, `high` of its measures from `from_x` and `from_y` on, laid `top` down on the glass.
--
-- The game turns a sprite before it stretches it to the screen, so a turned one is no longer square: on a wide screen
-- its sides lean far while its top hardly slopes. That lean is made to fit the sides of the glass. What the top still
-- slopes is made by cutting the strip into pieces, each a bit lower than the one before.
local function strip(g: Glass, picture: any, width: number, top: number, high: number, from_x: number, from_y: number)
    local mid = (top + high / 2) / TALL
    local lx, ly = (g.tl.x + (g.bl.x - g.tl.x) * mid) * width, (g.tl.y + (g.bl.y - g.tl.y) * mid) * 1080
    local rx, ry = (g.tr.x + (g.br.x - g.tr.x) * mid) * width, (g.tr.y + (g.br.y - g.tr.y) * mid) * 1080
    local down = (g.bl.y + g.br.y - g.tl.y - g.tr.y) / 2 * 1080
    if down < 1 or rx - lx < 1 then
        return
    end
    local lean = (g.tl.x + g.tr.x - g.bl.x - g.br.x) / 2 * width / down -- to the left, for each one down
    local turn = math.atan(lean * 1080 / width)
    local function rise(left: Point, right: Point): number
        return math.abs((right.y - left.y) * 1080 - (right.x - left.x) * width * lean * (1080 / width) ^ 2)
    end
    local pieces = math.clamp(math.ceil(math.max(rise(g.tl, g.tr), rise(g.bl, g.br)) / STEP), 1, math.clamp((MOST - others) // STRIPS, 1, PIECES))
    -- A little over the next one, so that nothing shows between.
    local tall, long = (down * high / TALL + 2) / 1080 / math.cos(turn), ((rx - lx) / pieces + 0.6) / width / math.cos(turn)
    local name = vise.joaat(picture.name)
    for i = 0, pieces - 1 do
        local part = (i + 0.5) / pieces
        pcall(kit.draw.native_call, SPRITE, "u64,u32,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->",
            picture.key, name, (lx + (rx - lx) * part) / width, (ly + (ry - ly) * part) / 1080, long, tall, -turn,
            255, 255, 255, 255, (from_x + 432 * i / pieces) / WIDE, from_y / HIGH, (from_x + 432 * (i + 1) / pieces) / WIDE, (from_y + high) / HIGH)
    end
end

local function draw()
    local state = if kit ~= nil then kit.draw.state else nil
    if not open or page ~= nil or cards ~= nil or state == nil or state.skipped then
        return
    end
    glass = find(Game.call("PLAYER::PLAYER_PED_ID", "->h")) -- as late as can be, or it runs behind the phone as you walk
    local g = glass
    if g == nil then
        return
    end
    seen_at = Game.now
    local picture = kit.draw.picture(PICTURE)
    if picture == nil then
        return
    end
    local width = kit.draw.width()
    strip(g, picture, width, 0, HEAD_CUT, 0, HEAD_AT)
    strip(g, picture, width, HEAD_CUT, HEAD - HEAD_CUT, 0, HEAD_AT + HEAD_CUT)
    for i = 0, SHOWN - 1 do -- a list that is short ends in empty rows
        local row = rows[first + i]
        local number = if row ~= nil then table.find(ROWS, row.name) or EMPTY else EMPTY
        strip(g, picture, width, HEAD + i * ROW, ROW, if first + i == at then 432 else 0, (number - 1) * ROW)
    end
    local foot = FOOT_AT + (if kit.input.device() == "pad" then FOOT else 0)
    strip(g, picture, width, TALL - FOOT, FOOT_CUT, 432, foot)
    strip(g, picture, width, TALL - FOOT + FOOT_CUT, FOOT - FOOT_CUT, 432, foot + FOOT_CUT)
end

-- What you press while the app is open must not start another one below it. The phone may still hear which icon it is on.
local function keep_quiet()
    for _ = 1, 4 do
        if Game.call("UIEVENTS::EVENTS_UI_IS_PENDING", "u32->b", MESSAGES) ~= true then
            return
        end
        Game.call("UIEVENTS::EVENTS_UI_POP_MESSAGE", "u32->", MESSAGES)
    end
end

-- Whether the picture has a row with this name.
function Screen.knows(name: string): boolean
    return table.find(ROWS, name) ~= nil
end

local function held(): boolean
    for _, key in { "RETURN", "SPACE", "MOUSE1", "BACK", "UP", "DOWN", "LEFT", "RIGHT" } do
        if Host.key_held(key) then
            return true
        end
    end
    return Host.button_held("A") or Host.button_held("B")
end

function Screen.is_open(): boolean
    return open
end

function Screen.close()
    open, glass, page, page_at, cards = false, nil, nil, 0, nil
    Host.phone_has_keys = false
    Page.hide()
    if claimed ~= nil then
        Host.claim_phone(claimed, false)
        claimed = nil
    end
    table.clear(rows)
end

local function start(id: number, line: number)
    open, at, first, claimed, let_go = true, line, 1, id, false
    Host.claim_phone(id, true)
    Host.phone_has_keys = true
    seen_at, hush_until = Game.now, Game.now + HUSH
    rest_until = Game.now + REST
end

local function open_page(id: number, what: { Row }, at_the_end: boolean?): boolean
    local name, fitting = Page.fit(what)
    if not cfg.phone_real or name == nil or not Page.ready() then
        return false
    end
    Screen.close()
    local line = if at_the_end then #fitting else 1
    if not Page.show(name, line) then
        return false
    end
    rows, page, page_at = fitting, name, line
    start(id, line)
    tell("open, on the phone's own screen")
    told = ""
    return true
end

-- What the glass has words for, for when the phone lets go of the cards.
local function known(what: { Row }): { Row }
    local out = {}
    for _, row in what do
        if Screen.knows(row.name) then
            table.insert(out, row)
        end
    end
    return out
end

local function open_cards(id: number, what: { Row }, quests: { Row }): boolean
    local fitting = Cards.fit(what, quests)
    if not cfg.phone_real or not cfg.phone_cards or fitting == nil or not Page.ready() then
        return false
    end
    Screen.close()
    local from = Cards.first()
    if not Page.show(from.at, from.n) then
        return false
    end
    rows, cards, spot = known(what), fitting, from
    start(id, 1)
    tell("open, with cards, on the phone's own screen")
    told = ""
    return true
end

-- The phone no longer shows the cards. The list goes on where you were, or at its top if that was a quest.
local function let_cards_go()
    local name = Cards.name(spot)
    cards, at = nil, 1
    for i, row in rows do
        if row.name == name then
            at = i
        end
    end
end

-- Shows these on the phone, with the first line picked or the last. The quests are only on the cards. False when it cannot: then show
-- them another way.
function Screen.open(id: number, what: { Row }, at_the_end: boolean?, quests: { Row }?): boolean
    if quests ~= nil and open_cards(id, what, quests) then
        return true
    elseif open_page(id, what, at_the_end) then
        return true
    end
    if kit == nil or kit.draw.native_call == nil or kit.draw.state == nil or kit.draw.state.backend ~= "game" then
        tell("this VISE cannot draw it")
        return false
    end
    local there = find(Game.call("PLAYER::PLAYER_PED_ID", "->h"))
    if there == nil then
        tell("the phone was not found, or not from the front")
        return false
    elseif kit.draw.picture(PICTURE) == nil then
        tell("no picture")
        return false
    end
    Screen.close()
    rows = known(what)
    glass = there
    start(id, if at_the_end then math.max(#rows, 1) else 1)
    tell(string.format("open, corners %.3f %.3f, %.3f %.3f, %.3f %.3f, %.3f %.3f", there.tl.x, there.tl.y, there.tr.x, there.tr.y, there.bl.x, there.bl.y, there.br.x, there.br.y))
    told = ""
    return true
end

-- The phone does not hear of the key that was just pressed.
function Screen.hush()
    hush_until = Game.now + HUSH
end

-- Once a frame, after the phone was asked whether it is out.
function Screen.tick()
    Page.tick()
    if not open then
        if Game.now < hush_until then
            keep_quiet()
        end
        return
    elseif not Host.phone_is_out() then
        Screen.close()
        return
    end
    others = if kit.draw.state ~= nil then kit.draw.state.count or 0 else 0
    if cards ~= nil then
        if not Page.stands() then
            Page.hide()
            let_cards_go()
        end
        seen_at = Game.now
    elseif page ~= nil then
        if page_at ~= at and Page.stands() then
            page_at = at
            Page.show(page, at)
        end
        if not Page.stands() then
            Page.hide()
            page = nil -- from now on we draw
        end
        seen_at = Game.now
    elseif Game.now - seen_at > LOST then
        tell("the phone is out of sight")
        Screen.close()
        return
    end
    local pick, back = Input.pressed("pick"), Input.pressed("back")
    if pick or back then
        hush_until = Game.now + HUSH
    end
    if Game.now < hush_until then
        keep_quiet()
    end
    if Game.now < rest_until or not let_go then
        let_go = let_go or not held()
    else
        local up, down = Input.pressed("up"), Input.pressed("down")
        local left = cards ~= nil and Input.pressed("left")
        local right = cards ~= nil and Input.pressed("right")
        if up or down or left or right or back or pick then
            rest_until, let_go = Game.now + REST, false
        end
        local way = if left then "left" elseif right then "right" elseif up then "up" elseif down then "down" else nil
        if cards ~= nil and not back and (way ~= nil or (pick and spot.at == "tab")) then
            local to = Cards.go(spot, way or "down") -- a pick on a tab goes to its card and starts nothing
            if to.at ~= spot.at or to.n ~= spot.n then
                spot = to
                Page.show(to.at, to.n)
            end
        elseif cards ~= nil and not back and pick then
            local row = cards[Cards.name(spot)]
            Cards.started(spot)
            Host.log(string.format("phone: \"%s\" by %s", row.name, pick))
            Screen.close()
            row.run()
            return
        elseif up then
            at = if at > 1 then at - 1 else #rows
        elseif down then
            at = if at < #rows then at + 1 else 1
        elseif back then
            Screen.close()
            return
        elseif pick and rows[at] ~= nil then
            local run = rows[at].run
            Host.log(string.format("phone: \"%s\" by %s", rows[at].name, pick))
            Screen.close()
            run()
            return
        end
    end
    first = math.clamp(first, math.max(1, at - SHOWN + 1), at)
end

if kit ~= nil then
    Stage.hud(draw)
end
Events.on("unload", Screen.close)

return Screen
end

parts["addons/rising_tip"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: says once in every outbreak that a victim on the ground may not stay there.

local Events = require("@/core/joined_base")("core/events")
local Notices = require("@/core/joined_base")("ui/notices")

local told = false

Events.on("started", function()
    told = false
end)
Events.on("stirs", function()
    if not told then
        told = true
        Notices.say("Somebody they bit is getting up. Stop them before they stand")
    end
end)

return true
end

parts["addons/strain"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: a button on the Testing page that finds out what makes the game slower. It does each thing the mod does as often as
-- in a long evening, one kind after the other, and writes the frames a second before and after each to vise.log.

local Bleeds = require("@/core/joined")("core/bleeds")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")
local Skins = require("@/core/joined_tricks")("core/skins")

local MODEL = "gto_skin_rot_subtle_man"
local OTHERS, ASIDE = "gto_skin_rot_subtle_woman", 4.0 -- another model and metres off: who comes is found by both
local CLIPS, CLIP = "scripted@interactive_events@ie_vrbow@ig2_crazed_ped_grapple_attack", "stage_01_male"
local SOUND = "@/assets/sounds/cough_2.wav"
local RESTS, COUNTS = 4.0, 6.0 -- seconds after each kind: the first are not counted
local LONGEST = 45.0 -- seconds for one kind at most
local AHEAD = 3.0 -- metres

-- `each` is called with the number of the turn, from 1, and says "wait" to be called again with the same one.
type Kind = { name: string, times: number, a_frame: number, each: (number) -> string?, ends: (() -> ())? }

local spawner = Host.new_spawner()
local marks = Host.new_map_marks()
local ped: string? = nil
local kinds: { Kind } = {}
local at = 0 -- the kind that runs; 0 is none
local turn = 0
local resting: number? = nil
local spent = 0.0
local frames, seconds = 0, 0.0
local before: number? = nil
local px, py, pz = 0.0, 0.0, 0.0
local fetching = false

local function add(name: string, times: number, a_frame: number, each: (number) -> string?, ends: (() -> ())?)
    table.insert(kinds, { name = name, times = times, a_frame = a_frame, each = each, ends = ends })
end

add("nothing", 300, 1, function() return nil end)
add("the outfits of dead zombies let go", 1, 1, function()
    Host.log(string.format("strain: %d of them were kept", Skins.let_go_of_kept()))
    return nil
end)
add("clothes looked at", 6000, 20, function()
    Skins.worn_ids(ped)
    return nil
end)

local dressing: { collection: number, since: number }? = nil
add("clothes put on", 150, 1, function()
    if dressing == nil then
        local collection = Skins.copy_of(ped)
        if collection ~= nil then
            if Game.call("VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", collection) == true then
                dressing = { collection = collection, since = Game.now }
                return "wait"
            end
            Skins.release(collection)
        end
        return nil
    end
    local now = dressing :: any
    local look = Game.call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "i32->h", now.collection)
    local ready = Game.valid(look) and Game.call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", look) == true
    if not ready and Game.now - now.since < 1 then
        return "wait"
    elseif ready then
        Game.call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, look, false)
    end
    Skins.release(now.collection)
    dressing = nil
    return nil
end, function()
    if dressing ~= nil then
        Skins.release(dressing.collection)
        dressing = nil
    end
end)

local coming = false
add("people made and taken away", 40, 1, function()
    if coming then
        return "wait"
    end
    coming = true
    spawner:spawn_async({ model = OTHERS, x = px + ASIDE, y = py, z = pz, behavior = "none", timeout_ms = 4000 }, function(made: string?)
        coming = false
        if made ~= nil then
            spawner:untrack(made)
            if made ~= ped then
                Game.delete_ped(made)
            end
        end
    end)
    return nil
end)
add("sounds", 600, 2, function()
    local _, id = Host.play_at(SOUND, px, py, pz, 1, 20, 0.02)
    if id ~= nil then
        Host.stop_sound(id)
    end
    return nil
end)
add("marks on the map", 600, 2, function(i)
    local id = marks:add_coord_blip(px + i % 20, py, pz, { name = "Test" })
    if id ~= nil then
        marks:remove_blip(id)
    end
    return nil
end)
add("movements", 200, 1, function(i)
    if Host.clips_ready(CLIPS) == true then
        if i % 2 == 1 then
            Host.play_clip(ped :: string, CLIPS, CLIP, 0.1, 0.1)
        else
            Host.stop_clip(ped :: string, CLIPS, CLIP, 0.1)
        end
    end
    return nil
end, function()
    Host.stop_clip(ped :: string, CLIPS, CLIP, 0.1)
    Host.drop_clips(CLIPS)
end)
add("bent bones", 600, 1, function(i)
    Host.bend(ped :: string, "skel_spine3", 20 * math.sin(i / 10), 0, 0, 100)
    return nil
end)
add("tasks", 1000, 2, function(i)
    if i % 2 == 1 then
        Game.call("TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", ped, Game.call("PLAYER::PLAYER_PED_ID", "->h"), -1, 1.0, 2.0)
    else
        Game.call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    end
    return nil
end)
add("blood that flies", 300, 1, function(i)
    if i == 1 then
        Bleeds.ask("strain")
    end
    if Bleeds.ready() then
        Bleeds.at(Bleeds.BLOOD, px, py, pz + 1, 0, i, 1)
    end
    return nil
end, function()
    Bleeds.let_go("strain")
end)
add("blood on the ground", 100, 1, function(i)
    local way = i * 2.4
    Game.call("GRAPHICS::_ADD_BLOOD_POOL_AT_COORDS_WITH_PARAMS", "v3,f32,f32,f32,b,f32,b->", px + 0.15 * math.sqrt(i) * math.cos(way), py + 0.15 * math.sqrt(i) * math.sin(way), pz - 0.95, 0.2, 0.2, 0.0, true, 1.0, false)
    return nil
end)

local function stop(why: string)
    local kind = kinds[at]
    if kind ~= nil and kind.ends ~= nil and resting == nil and ped ~= nil then
        kind.ends()
    end
    at, turn, resting, before, coming, fetching = 0, 0, nil, nil, false, false
    spawner:cleanup("delete")
    marks:cleanup()
    if ped ~= nil then
        Game.delete_ped(ped)
        ped = nil
    end
    Host.log("strain: " .. why)
    Notices.say("Slowdown test: " .. why)
end

local begin_next: () -> ()

-- Somebody new to try things on, and then the next kind.
local function fetch()
    local kind = at
    fetching = true
    spawner:spawn_async({ model = MODEL, x = px, y = py, z = pz, behavior = "none", timeout_ms = 10000 }, function(made: string?, problem: string?)
        if not fetching or at ~= kind then
            return
        elseif made == nil then
            stop("nobody could appear, " .. tostring(problem))
            return
        end
        fetching = false
        spawner:untrack(made)
        Game.call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", made, true, true)
        Game.call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", made, true)
        Game.call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", made, true)
        Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", made, true)
        ped = made
        begin_next()
    end)
end

function begin_next()
    at = math.max(at, 0) + 1
    turn, resting, spent = 0, nil, 0.0
    if kinds[at] == nil then
        stop("done, the numbers are in the log")
    end
end

local function begin()
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    local fx, fy = Game.call("ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", player)
    px, py, pz = x + (fx or 0) * AHEAD, y + (fy or 1) * AHEAD, z
    at, before = -1, nil -- until somebody stands there
    Host.log("strain: it begins")
    Notices.say("Slowdown test: about five minutes. Stand still")
    fetch()
end

Events.on("tick", function(dt)
    if at == 0 then
        return
    end
    spawner:tick(dt)
    marks:tick(dt)
    local kind = kinds[at]
    if kind == nil or fetching then
        return
    elseif not Game.exists(ped) then
        Host.log(string.format("strain: the one to try it on is gone during \"%s\", turn %d. Somebody new comes for the next", kind.name, turn))
        if dressing ~= nil then
            Skins.release(dressing.collection)
            dressing = nil
        end
        ped, before, coming = nil, nil, false
        fetch()
        return
    end
    if resting == nil then
        spent += dt
        for _ = 1, kind.a_frame do
            if turn < kind.times and kind.each(turn + 1) ~= "wait" then
                turn += 1
            end
        end
        if turn >= kind.times or spent > LONGEST then
            if kind.ends ~= nil then
                kind.ends()
            end
            resting, frames, seconds = 0.0, 0, 0.0
        end
        return
    end
    resting = (resting :: number) + dt
    if resting :: number > RESTS then
        frames += 1
        seconds += dt
    end
    if seconds >= COUNTS then
        local now = frames / seconds
        Host.log(string.format("strain: %s, %d times in %.0f s: %s frames a second before, %.1f after", kind.name, turn, spent, if before ~= nil then string.format("%.1f", before) else "?", now))
        before = now
        begin_next()
    end
end)

Events.on("unload", function()
    if at ~= 0 then
        stop("the mod stops")
    end
end)

Settings.action({
    tab = "Testing",
    key = "strain",
    label = "Find what slows the game down",
    help = "Takes five minutes, best without a round. Stand still. The numbers go to the log. Press again to stop.",
    run = function()
        if at ~= 0 then
            stop("stopped")
        else
            begin()
        end
    end,
})

return true
end

parts["addons/unlocks"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: the Unlocks group, and a word on the scorecard when you have earned something. What there is to
-- earn is in unlocks.luau.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Kinds = require("@/core/joined_base")("core/kinds")
local Notices = require("@/core/joined_base")("ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Settings = require("@/core/joined_base")("core/settings")
local Unlocks = require("@/core/joined_2")("core/unlocks")

local TAB = "Unlocks"

for i, unlock in Unlocks.list do
    Settings.info({
        tab = TAB,
        key = "unlock_" .. i,
        label = unlock.name,
        help = unlock.how,
        has_help = true,
        text = function()
            if Unlocks.open(unlock) then
                return "Yours"
            end
            local have, need = Unlocks.progress(unlock)
            return if need == 1 then "Locked" else string.format("%d of %d", have, need)
        end,
    })
end

for _, unlock in Unlocks.list do
    if unlock.kind ~= nil then
        table.insert(Kinds.guests, {
            kind = Kinds.make(unlock.kind),
            about = function()
                local mode = if Outbreak.phase == "off" then nil else Outbreak.mode
                return Unlocks.open(unlock) and (mode == nil or table.find(unlock.not_in or {}, mode.name) == nil)
            end,
        })
    end
end

Unlocks.each(function(unlock, open)
    if unlock.kind ~= nil then
        Settings.allow("next_kind", unlock.kind.name, open)
        if Settings.values.you_kind ~= nil then
            Settings.allow("you_kind", unlock.kind.name, open)
        end
    end
end)

-- What you had when the mode began.
local earned: { [string]: boolean } = {}
Events.on("starting", function()
    for _, unlock in Unlocks.list do
        earned[unlock.name] = Unlocks.earned(unlock)
    end
end)

local function just_earned(): { string }
    local new = {}
    for _, unlock in Unlocks.list do
        if not earned[unlock.name] and Unlocks.earned(unlock) then
            earned[unlock.name] = true
            table.insert(new, unlock.name)
            Host.log("unlocked: " .. unlock.name)
        end
    end
    if #new > 0 then
        Unlocks.refresh()
        Notices.say("Unlocked: " .. table.concat(new, ", ") .. ". Look under Unlocks")
    end
    return new
end

-- A quest ends without a scorecard.
local QUESTS = { won_bad_can = true, won_loop = true, won_other_side = true }
local look_at = math.huge
Events.on("did", function(key: string)
    if QUESTS[key] then
        look_at = Game.now + 1
    end
end)
Events.on("tick", function()
    if Game.now >= look_at then
        look_at = math.huge
        just_earned()
    end
end)

Events.on("result", function(result)
    local new = just_earned()
    if #new == 0 then
        return
    end
    result.unlocked = if #new == 1 then "UNLOCKED: " .. new[1] else string.format("%d THINGS UNLOCKED", #new)
end)

return true
end

parts["addons/wardrobe"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: what you have unlocked to wear, on you. It is put on while you stand still, because it can only be
-- lined up then, and it is out of the way in vehicles and cutscenes.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Settings = require("@/core/joined_base")("core/settings")
local Unlocks = require("@/core/joined_2")("core/unlocks")
local Wear = require("@/core/joined_2")("core/wear")

local PLACES = { "head", "body", "back" } -- where something counts as belonging, first one first
local NOTHING = "Nothing"
local LOOKS = 3 -- how often it measures before it settles; you can stand still longer than a zombie
local TRIES = 3 -- at lining it up
local TIDY = 4.0 -- seconds spent making sure it is gone
local LOOK_EVERY = 0.5

local LABELS = { head = "On your head", body = "Around your middle", back = "On your back" }
for _, place in PLACES do
    Settings.choice({ tab = "Unlocks", key = "wear_" .. place, label = LABELS[place], help = "Stand still for a few seconds and it goes on.", default = NOTHING, options = { NOTHING } })
end

type Worn = { prop: any, place: string, name: string, key: string, tries: number, off_at: number? }

local cfg = Settings.values
local by_name: { [string]: Unlocks.Unlock } = {}
local worn: { [string]: Worn } = {} -- by place
local leaving: { Worn } = {}
local gave_up: { [string]: string } = {} -- by place: what would not fit
local hidden = false
local next_look = 0.0

-- The place it is picked under. "Patient Zero's Can" goes around you, and what is on top comes with it.
local function main_place(unlock: Unlocks.Unlock): string?
    local wears = unlock.wears :: any
    if wears.body ~= nil then
        return "body"
    end
    return if wears.head ~= nil then "head" elseif wears.back ~= nil then "back" else nil
end

Unlocks.each(function(unlock, open)
    if unlock.wears == nil then
        return
    end
    local place = main_place(unlock)
    if place ~= nil then
        by_name[unlock.name] = unlock
        Settings.allow("wear_" .. place, unlock.name, open)
    end
end)

-- What goes on this place: what you picked for it, or else a part of something you picked for another.
local function wanted(place: string): Unlocks.Unlock?
    local own = by_name[cfg["wear_" .. place]]
    if own ~= nil then
        return own
    end
    for _, other in PLACES do
        local unlock = by_name[cfg["wear_" .. other]]
        if unlock ~= nil and (unlock.wears :: any)[place] ~= nil then
            return unlock
        end
    end
    return nil
end

local function take_off(place: string)
    local w = worn[place]
    if w ~= nil then
        worn[place] = nil
        w.off_at = Game.now
        table.insert(leaving, w)
    end
end

local function put_on(place: string, unlock: Unlocks.Unlock, tries: number)
    local fitted = Wear.first_fit((unlock.wears :: any)[place], place)
    if fitted == nil then
        return
    end
    local spec = table.clone(fitted)
    local key = place .. ":" .. spec.models[1]
    spec.looks = LOOKS
    spec.place_key = string.format("gto_yours:%s:%d", key, tries) -- a new try measures again
    Wear.misfits[key] = nil
    local made, prop = pcall(Host.new_worn_prop, spec)
    if not made then
        Host.problem("nothing for you to wear: " .. tostring(prop))
        gave_up[place] = unlock.name
        return
    end
    worn[place] = { prop = prop, place = place, name = unlock.name, key = key, tries = tries }
end

local function look()
    for _, place in PLACES do
        local unlock = wanted(place)
        local w = worn[place]
        Wear.yours[place] = unlock ~= nil
        if unlock == nil or gave_up[place] ~= unlock.name then
            gave_up[place] = nil :: any
        end
        if w ~= nil and (unlock == nil or unlock.name ~= w.name) then
            take_off(place)
        elseif w ~= nil and Wear.misfits[w.key] then
            take_off(place)
            if w.tries < TRIES then
                put_on(place, unlock :: Unlocks.Unlock, w.tries + 1)
            else
                gave_up[place] = w.name
                Host.log(w.name .. " would not line up, so it is off. Pick it again to try once more")
            end
        elseif w == nil and unlock ~= nil and gave_up[place] == nil then
            put_on(place, unlock, 1)
        end
    end
end

Events.on("tick", function(dt)
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    local here = Game.exists(player)
    if Game.now >= next_look then
        next_look = Game.now + LOOK_EVERY
        look()
        if next(worn) ~= nil then
            hidden = not here or Game.in_vehicle(player) or Game.call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b") == true
        end
    end
    for _, w in worn do
        local fine, problem = Host.update_worn_prop(w.prop, dt, here and not hidden, if here then player else Game.NOBODY)
        if not fine then
            Host.problem(w.name .. " broke, so it is off: " .. tostring(problem))
            gave_up[w.place] = w.name
            worn[w.place] = nil
        end
    end
    for i = #leaving, 1, -1 do
        local w = leaving[i]
        Host.update_worn_prop(w.prop, dt, false, Game.NOBODY)
        if Game.now >= w.off_at :: number + TIDY and Host.is_tidy(w.prop) then
            table.remove(leaving, i)
        end
    end
end)

Events.on("unload", function()
    for _, w in worn do
        w.prop:remove("unload")
    end
    for _, w in leaving do
        w.prop:remove("unload")
    end
    table.clear(worn)
    table.clear(leaving)
end)

return true
end

parts["quests/icon_pictures"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The small pictures for the map, made by art/icons/pack.py: the colors, then the dots from the top left, a letter for the
-- color and how many of it.

return {
    bob = { "1f162cfbfcd21efff8f3dbfee4b38afe60535afc1f143020271c30619ca09afe285765ff5c9699ff685428ffe2c5a7fe000061022b3646fe8f766bfeab8c24ff271c30a71d7280ffd1ac21ff4b3b44fe8c7228ff473732ff30818cffcaa077ffae876eff55005503fae065ff00550003a5c1b8ffbdcec1ff000000002a7a86ff", "e24Me14Me45Me4F3G6F3e4Me43F2GQA12QGFe43FQA6NE6NA6GFe38GA5EHDLC8LDHEA4QGe34FQA3EHC18HEA3QFe31QA3ELC22LEA3Qe26MeFA3ELC7cHJ2Wf2WJ2HcC7LEA3FeMe23GA3HC6HJf2Rf8Rf2JHC6HA3Ge23GA2EC5dJfRf16RfJdC5EA2Ge19FeGA2EC5Jf24JC5EA2GeFe15MeGA2OC4Hf28HC4OA2GeMe13MeGA2OC4JRf28RJC4OA2GeMe13FA2EC4JRf30RJC4EA2Fe12MFA2EC4Jf15I4f15JC4EA2eMe9MeGA2C4Jf12I2A8I2f11RJC4A2GeFe9FA2HC3JRf9WINA12NIf10RJC3HA2Fe8ZeQAEC3HRf10IA3KPSB4SPKA3If10RHC3EAQeZe7FA2LC3f11NA2KSB10SKA2Nf11C3LA2Fe6MeQAEC3Jf9WIA2PB14PA2If10JC3EAQeMe5FA2LC3f10IA2PB16PA2If10C3LA2Fe4MeGAEC3Jf9IA2UB18UA2If9JC3EAGeMe3FA2HC3f9WIAVB20VAIWf9C3HA2Fe2MeFA2C3HRf9A2PB20PA2f9RHC3A2FeMFeGAEC3Jf9IA2B10S2B10A2If9JC3EAGeFe2QAHC3f10NAUB6SUVA4VUSB6UANf10C3HAQe3bA2DC2Hf10A2SB5UA10UB5SA2f10HC2DA2be2FA2LC2JRf8IA2SB4KA2VOX4OVA2KB4SA2If8RJC2LA2Fe2FATC3Jf8WIAKB4KA2OD8OA2KB4KAIWf8JC3NAFe2GAEC3Jf9IAKB3PA2OLD8LOA2PB3KAIf9JC3EAGe2GAEC3Wf9IAUB3A2ELD10LEA2B3UAIf9WC3EAGe2GAEC3f10NAPB2PA2D2E2YD4YE2D2A2PB2PANf10C3EAGe2GAEC3f10NAPB2KAELOA2VD4VA2OLEAKB2PANf10C3EAGe2GAEC3Wf9A2SB2VAYLOA2ED4EA2OLOAVB2SA2f9WC3EAGe2GAEC3Jf9A2SBSA2D3O2D6O2D2XA2SBPA2f9JC3EAGe2FANC3Jf9A2PBSAVD16VASBPA2f9JC3NAFe2FA2LC2JRf8NAPBPAED16EAPBPANf8RJC2LA2Fe2FA2DC2Hf9NAPBKAED16EAKBPANf9HC2DA2e4QAHC3f9NAKPA2TD16TA2PKANf9C3HAQe2FeGAEC3Jf8IA6OLXET8EXLOA6If8JC3EAGeFMeFA2C3HRf8IN2INA2DXA10XDA2NIN2If8RHC3A2FeMe2FA2HC3f14A2TD12VA2f14C3HA2Fe3MeGAEC3Jf13IA3YDL6DYA3If13JC3EAGeMe4FA2LC3f13WIA3TO2Y2O2TA3IWf13C3LA2Fe5MeQAEC3Jf11INA16NIf10RJC3EAQeMe6FA2LC3f8WIA4VKUPK6PUKVA4IWf8C3LA2Fe7ZeQAEC3HRf6IA3KSB6U2B6SKA3If6RHC3EAQeZe8FA2HC3JRf4IA2KSB8A2B8SKA2IWf3RJC3HA2Fe9MeQA2LC3Jf3IA2UB10A2B10UA2If3JC3LA2GeMe9MFA2EC4JRIA2KB11A2B11KA2IRJC4EA2FMe12FA2EC4JNAVB12A2B12A2NJC4EA2Fe13MeGA2OC3LA2PB12A2B12PA2C4OA2GeMe13MeGA2OC2HAVB13A2B13VAHC2OA2GeMe15FeGA2ECEAUB13A2B13UAECEA2GeFe19GA2EHTPB13A2B13PTHEA2Ge21FeGA2NHaB13A2B13aHNA2GeFe23FA3ELaB11A2B11aDEA3Fe28GA3EDXUK8A2K8UXDEA3Ge31FQA3EHOETA12TEOHEA3QFe31Fe2FQA3TEOH12OETA3QFe2Fe35FQA6E7TA6QFe42FG2QA12QG2Fe43Me4F3G6F3e4Me44FMe14MFe23" },
    merle = { "20192af794745ffe5e5558fcc4492fff1f1430204c3335ffe0a57cff271c3061efe4cefe5e824bffb34930ffa3978efd614b35ffd8cbb7fea48b6fff00006102d9b08efe271c30a78f392eff4d3b43fe3e3442ff3d473aff550055030055000300000000795939ff1a122afefefae2ff241a2efb5b7e49fffdf4dbfe322532fe", "Y24PY14PY45PY4E3H6E3Y4PY43E2HRc2a8c2RHEY43ERAa2AafUC6UfaAa2AHEY38HAca2fCLQNIe2b2e2INQLCfa2cRHY34ERcAcCLIb4e8b4ILCcAcREY31RcacCNb2e2b3eI6eb3e2b2NCcacRY26PYEAcaCNb2eb2INQO2B2Z2B2O2QNIb2eb2NCAcAEYPY23HcafLb2ebeNOBZ2MZ8MZ2BLNebeb2LfacHY23HcACIbebeNBZ20BNebebICAcHY19EYHcACebebNOZ24ONbebeCAcHYEY15PYHcaBbe3LZ28Le3bBacHYPY13PYHcABbebIOZ30OIbebBAcHYPY13EcACbebIBZ32BIbebCAcEY12PEAaCe2bIBZ34BIbe2CaAYPY9PYHcfIbeIBZ15M6Z15BIebIfcHYEY9EcaLbebOMZ11MFfca6cfFMZ12ObebLacEY8WYRaCbebQZ12Fca2cfF4fca2cFZ12QbebCaRYWY7Ec2Nb2IZ11McacFSK3D2K3SFa2fMZ11Ib2Nc2EY6PYRACbebOZ10McacSD12ScacMZ10ObebCARYPY5Ec2Nb2NZ11fafKDK5D2K5DKfafZ11Nb2Nc2EY4PYHaCe3OZ10FacKDKD12KDScaFZ10Obe2CaHYPY3EA2Lb2NZ11faFDKD14KDFafZ11Nb2LA2EY2PYEcfIebLMZ9MafKD18KfaMZ10LbeIfcEYPEYHaCbeIBZ10FaFDK18DFaFKZ9BIebCaHYEY2RALb2NZ11faSD20SacFZ10Nb2LARY3XAaQb2QZ11fcFS20Fc4FMZ7Qb2QaAXY2EcfNb2OZ11ca24c2a3MZ6Ob2NfcEY2EaTIbeBZ11Ff2cfF16fcf7Z7BebIUaEY2HaCe2IBZ12KFABQG14QBAFKZ12BIe2CaHY2HaCe2IBZ13faBQG14QBafZ13BIe2CaHY2HaCbeICZ13faBG3CTBG4BTCG3BafZ14IebCaHY2HaCbeICZ13faBGQBAaFG4FaABQGBafZ13CIebCaHY2HaCe2IBZ13faBG2BA2TG4TA2BG2BafZ13BIe2CaHY2HaCe2IBZ13faBQG2B2GQG2QGB2G2QBafZ13BIe2CaHY2EaUIbeBZ13faBQGQGOBCT2CBOQ2GQBafZ13BebIUaEY2EcfNb2OZ13faBQGBFaAa4AaFBGQBafZ13Ob2Nc2EY2EAaQb2QZ13FABGFAacfF4fca2FQBAFZ13Qb2QA2Y4RALb2NZ13MaFGFafMZMZ2MZFfaFGFaMZ13Nb2LARY2EYHaCbeIBZ13caBGacfF6fcaGBacZ13BIebCaHYEPYEcfIebLZ13FafGBc10BGfaFZ13LbeIfcEYPY2EA2Lb2NZ14faFGOAa6AOGFafZ14Nb2LA2EY3PYHaCbebOZ14fAfB10fafZ14ObebCaHYPY4Ec2Nb2NZ14Mfa2CB2O2B2Ca2fMZ14Nb2Nc2EY5PYRACbebOZ13KZFca8cFZKZ13ObebCARYPY6Ec2Nb2IZ13MFfc10fFMZ13Ib2Nc2EY7WYRaCe2bQZ10MfcaAcfA6fcAacfMZ10Qbe2CaRYWY8EcALbIbOZ8FcacAMCdJ6dCMAcacFZ8ObIbLAcEY9PYRcfNbeIBZ6FacACJ4d6J4CAcaFZ6BIebNfcHYPY9PEAaCe2bIBZ4FacMJ2d14J2VcaFZ4BIbe2CaAEPY12EcACbebIBMKMacVJd18JVcaMKMBIbebCAcEY13PYHcABbebeOZfaAJd20JAafZOebebBAcHYPY13PYHcaBbe2bOAcCJd20JCcAObe2bBacHYPY15EYHcACe2bCAVJd22JVABbe2CAcHYEY19HcACIefACJd22JCAfeICAcHY21EYHcafLBfMJ2d20J2MfBLfacHYEY23EAcaCLOJd2J18d2JOLCacAEY28HcAfCLOCAfA14fACOLCfAcHY31ERcAfCLBC2caA8acC2BLCfAcREY31EY2ERca2TCBL12BCTa2cREY2EY35ERAaAacfC7TfcaAaAREY42EH2Rc2aA6ac2RH2EY43PY4E3H6E3Y4PY44EPY14PEY23" },
    force = { "e1e3e2fe615863fd241a2df81f1430209c979bfeeac9abfe271c306133324effd2b096fe7189b8ffa2aec5ff00006102271c30a7897773fe516594ffab8b79ff394571ffaacee1ff463945fe550055033e5081ff00550003827d8bffc1bfcaff000000004b6db2fffefdf5ff4f71b5fffdf5dbfe23192dfb1c1127fe170d23fe", "Y24LY14LY45LY4D3G6D3Y4LY43D2GMd2e8d2MGDY43DMCe2feCHB6HCefe2CGDY38GCde2CBEIFAc2a2c2AFIEBCe2dMGY34DMdfdBEAa4c8a4AEBdfdMDY31MdedBFa2c6A6c6a2FBdedMY26LYDCdeBFa2c4AK2J2b4J2K2Ac4a2FBfdCDYLY23GdeCEa2c3AKJZ14JKAc3a2ECedGY23GdfBAac3AJZ4b5Z2b5Z4JAc3aABfdGY19DYGdfBcac2AJZ2b3Z14b2Z3JAc2acBfdGYDY15LYGdeNac3KbZb2Z20b2ZbKc3aNedGYLY13LYGdfNac2AEZ2bZ9bZ6bZ7bZ2EAc2aNfdGYLY13DdfBac2AJZb2Z11b5Z2bZ7b2ZJAc2aBfdDY12LDCeBc3AJZbZ5b6HdHZ3OHdObZ8bZJAc3BeCYLY9LYGdCAacAJZbZ5bZQOZ2QdeCdC2dCdCOb5Z4bZJc2aACdGYDY9DdeEaAcKZbZ6bHd2C2dCB2de2COHfdHQ3ZbZ4bZKc2aEedDY8TYMeBac2KZbZ6bZHd2e2dBA3E2AaKHfC2d2ObZ5bZKc2aBeMYTY7Dd2FacAbZbZ4bZ2UdCAKEA5aA5EB2CdObZ5bZbAcaFd2DY6LYMfBac2EZbZ4bZHC3EaA13a2ACdObZ6bZEc2aBfMYLY5Dd2FacAZbZ5bUdfeBA18HeObZ7bZAcaFd2DY4LYGeBc3JZbZ5bHfBXA19BCHbZ7bZJc2aBeGYLY3DCfEacAZ7bZCdAaA4aA4KA4aA3aEedQbZ9AcaEfCDY2LYDdCAacKZbZ5bZd2A3aAKEBCd2ed2CBEKAaA2BC2ZbZ6bZKcaACdDYLDYGeBac2JZbZ6bHCWaAOSeC2edC3d2C2dBEA2BfHbZ7bZJc2aBeGYDY2MfEacAZ9bQeCBCf2CBNI7NBdC2B2fdZbZ10AcaEfMY3VCeIacKZbZ8bHefdeBF12INCfedQbZ9bZKcaIeCVY2DdCFacKZbZ8bZHCdCI2PNPIF4IPNPI2CdHbZ10bZKcaFCdDY2DeSAc2JZbZ9b2QfB2eC2fCPF2PCfC2eNBfQbZ10bZJc2AHeDY2GeBc2AJZbZ10bHdCfdB2Hf2P2f2HB2dfCdHbZ10bZJAc2BeGY2GeBacAbZbZ11Hd2CKA3OeC2eOA3KCd2HZ11bZbAc2BeGY2GeBacAbZ11bZHdeJAJBRABe2BARBJAJedHZbZ11bAcaBeGY2GeBacAbZ11bZHd2R2dCBAOf2OABCdR2d2HZbZ11bAcaBeGY2GeBc2AbZbZ9bZHd2KRHCBABe2BABCHRKd2HZbZ9bZbAc2BeGY2GeBc2AOZbZ9bZHdeBAREARCe2HRAERABedHZbZ9bZOAc2BeGY2DeHAc2JZbZ9bZHd2eBR2EHfB2fHER2Bed2HZbZ9bZJcaAHeDY2DdCFacKZbZ10bHdSdCeCf2CI2Cf2CeCdSdHbZ10bZKcaFd2DY2DCeIacKZbZ10bHCNESC3BIF2IBC3SENCHbZ10bZKcaIfCY4MfEacAZ12bQfSF2I3F6I3F2SfUbZ12AcaEfMY2DYGeBac2JZbZ9bZdePF14PedZbZ9bZJc2aBeGYDLYDdCAacKZbZ10bQeCIFINB6NIFICeQbZ10bZKcaACdDYLY2DCfEacAZ12bZHfSI2Cf6CI2SfHZbZ12AcaEfCDY3LYGeBac2JZbZ10bZCfCPEP6EPCfCZbZ10bZJc2aBeGYLY4Dd2FacAZbZ11bOHfeBNPI2PNBe2HObZ11bZAcaFd2DY5LYMfBac2EZbZ11b2Qde8dQb2Z11bZEc2aBfMYLY6Dd2FacAbZbZ8b2OH2Ce8CH2Ob2Z8bZbAcaFd2DY7TYMeBc3KZbZ7bOHdC2dHB6HdC2dHObZ7bZKc3BeMYTY8DdfEaAcKZbZ4bZQdCdBEAa8AEBdCdQZbZ4bZKcAaEfdDY9LYMdCFacAJZbZ3bHdfBAa14ABfdHbZ3bZJAcaFCdGYLY9LDCeBc3AJZbZbHdeEa18EedQbZbZJAc3BeCDLY12DdfBac2AJZbOdeEa20EedObZJAc2aBfdDY13LYGdfNac3KZHCBa22BCHZKc3aNfdGYLY13LYGdeNac2aEfCAa22ACfEac2aNedGYLY15DYGdfBca2NCBa24BCNa2cBfdGYDY19GdfBAaC2Ka24EC2cABfdGY21DYGdeCENHAa24AHNECedGYDY23DCdeBEa26EBedCDY28GdfCBIFEB18EFIBCfdGY31DMdfdBENBSdfC8fdSBNEBdfdMDY31DY2DMde2SBNE12NBSe2dMDY2DY35DMCefedCB7SCdefeCMDY42DG2Md2ef6ed2MG2DY43LY4D3G6D3Y4LY44DLY14LDY23" },
    dot = { "23182cfae4daddfe945a96ff62515dfd9b6c4efe1f143020a4939efe271c306155365cfe2f9386ff342e44ff4c3436ff000061026c493dff2a565aff271c30a77b5382ffd2c8b8fec7adb4feb9b4c6ff5500550373a296ff0055000321847affc1bbcdff00000000894c8eff241a2efc1b1228fefdf5dcfe2e8e82fffefbe2ff", "Z24MZ14MZ45MZ4F3H6F3Z4MZ43F2HPb2c8b2PHFZ43FPAc2AcAKD6KAcAc2AHFZ38HAbc2ADGSRBd2f2d2BRSGDAc2bPHZ34FPbAbDGBf4d8f4BGDbAbPFZ31PbcbDRf2d6B6d6f2RDbcbPZ26MZFAbcDRf2d3B2SGC8GSB2d3f2RDAbAFZMZ23HbcAGf2d3BGCa14CGBd3f2GAcbHZ23HbADBfd3BCa5Ca8Ca5CBd3fBDAbHZ19FZHbADdfdfBCa3Ca5CaQ2aCa5Ca3CBfdfdDAbHZFZ15MZHbcEfd3Sa11IKb2KIa10CSd3fEcbHZMZ13MZHbAEfd2BCa2Ca7QAcAb2AcKQa7Ca2CBd2fEAbHZMZ13FbADfd2BCaCa9KcAGT2GAcKa9CaCBd2fDAbFZ12MFAcDd3BCaCa8CIcbGB4GbcIa9CaCBd3DcAZMZ9MZHbABfdBCaCa9CIADB6DAICa9CaCBdfBAbHZFZ9FbcGfd2GaCa9CQKAGB6GAKQCa9CaGd2fGcbFZ8UZPcDfdfSaCa8CaIb2cQB6Qcb2IaCa10SfdfDcPZUZ7Fb2RfdBCa10IAc2AcKB6KcAc2AIa10CBdfRb2FZ6MZPADfd2CaCa7CIbcIGTA2DTB2TDA2TGIcbICa7CaGd2fDAPZMZ5Fb2RfdBa10DbADB3GbA2D2bAbGB3DAbDa10BdfRb2FZ4MZHcDfd2Ca10KADB5GDbA2bDGB5DAKa8CaCd2fDcHZMZ3FA2GfdBa9CIcAYB7TG2TB7YAcICa9BdfGA2FZ2MZFbABfdGaCa7CIAQB20QAICa9SdfBAbFZMFZHcDfdBCa10AcGB4TGQD2I2D2QGTB4GcAa10CBdfDcHZFZ2PAGfdBa9CDcKB3GDA5c2A5DGB3KcDa10BdfGAPZ3WAcSfdSa9CIADBTIA2bL2NDE2DNL2bA2DTBIAICa9SdfScAWZ2FbARfdGa9CIADGbAbNE12NbAbGDAICa9GdfRAbFZ2FcIBd2Ca9CIcKAcAE16AcAKcICa9Cd2BKcFZ2HcDd2BCa9CIcb2cNE2Ab2ANE2NAb2AE2Ncb2cICa9CBd2DcHZ2HcDfdBCa10Db3cE2c2A2bcN2cbA2c2E2cb3Da10CBd2DcHZ2HcDfdBCa10Qb4EAcL4b4L4cLEb4Qa10CBdfDcHZ2HcDfdBCa11KA2bNbALc2L2c2L2c2LAbNbA2Ka11CBdfDcHZ2HcDd2BCa13KbLbLNc2LNc2NLc2NLbLbKa13CBd2DcHZ2HcDd2BCa13AbNb2EDNELc2LENDEb2NbAa13CBd2DcHZ2FcKBd2Ca13KcELcANDLcA2cLDNAcLEcKa13CdfBKcFZ2FbARfdGa13KcDELcAc2AE2Ac2AcLEDcKa13GdfRb2FZ2FAcSfdSa12CIcNE3L2NE4NL2E3NcICa12SdfSA2Z4PAGfdBa12CIcLE16AcICa12BdfGAPZ2FZHcDfdBCa12QbcDE2NE8NE2DcbQa12CBdfDcHZFMZFbABfdGaCa10CIcAE2cbLE4LbcE2AcICa10CaGdfBAbFZMZ2FA2GfdBa14AcAENbAcb2cAbNEAcKa14BdfGA2FZ3MZHcDfd2CaCa11QbcAE2NLA2LNE2AcbQa11CaCd2fDcHZMZ4Fb2RfdBa14QAc2LNDN2DNLc2AQa14BdfRb2FZ5MZPADfd2GaCa11CaIbc8bIaCa11CaGd2fDAPZMZ6Fb2RfdBCa10CaDIKb10KIDa12CBdfRb2FZ7UZPcDd2fSaCa7CDKbcAbAK2O2K2AbAcbKDCa7CaSfd2DcPZUZ8FbAGfBdGaCa6IbcbKO2eJ6eO2KbcbIa6CaGdBfGAbFZ9MZPbARfdBCaCa4IcbKOJ4e6J4OKbcIa4CaCBdfRAbHZMZ9MFAcDd3BCaCa2IcbOJ2e14J2ObcIa2CaCBd3DcAFMZ12FbADfd2BCaCIcbOJe18JObcICaCBd2fDAbFZ13MZHbAEfd2BGaKbKJe20JKbKaGBd2fEAbHZMZ13MZHbcEfd2fGAbOJe20JObAGfd2fEcbHZMZ15FZHbADdf2DAOJe22JOAEf2dDAbHZFZ19HbADBfA2OJe22JOA2dBDAbHZ21FZHbcAGEAOJ2e20J2OAEGAcbHZFZ23FAbcDGVJXeJ18eXJVGDcbAFZ28HbA2DGVOKAKO12KAKOVGDA2bHZ31FPbA2DGED2b2A8b2IDEGDA2bPFZ31FZ2FPbc2IDEG12EDIc2bPFZ2FZ35FPAcAcbAD7IAbcAcAPFZ42FH2Pb2cA6cb2PH2FZ43MZ4F3H6F3Z4MZ44FMZ14MFZ23" },
    dale = { "23192efaf8ecd5fef7a53cff0fa9a3ffac6a37fff29f5cff5d525bfc1e143020e8ceb1fe271c305f9b9395fe593931fffd598cff000062021f505affe4b4a6fe271c30a9724932ffcf7739ff54939dff393543ff4a3849ff8f777bfe5500550300550003797a8eff87837fffb98039ff00000000f0893bfffefae2ff1a1129fe", "c24Nc14Nc45Nc4H3J6H3c4Nc43H2JQA2f8A2QJHc43HQAf2AfAUG6UAfAf2AJHc38JQAf2AGKPIB3e2B3IPKGAf2AQJc34HQA3GKBe4B8e4BKGA3QHc31QAfAGIe2B2e3B8e3B2e2IGAfAQc28HA3GIe2Be2BI2F10I2Be2Be2IGA3HcNc21HcJAfAKBeBeBIPFd14FPIBeBe2KAfAJc23JA2GBeBe2IFd20FIBeBeBGA2Jc19HcJA2GBeBeIFd24FIeBeBGA2JcHc15NcJAfWeB2eId28IB3eWfAJcNc13NcJA2WeB3Fd30FBeBeWA2JcNc13HA2GeBeBFd32FBeBeGA2Hc12NcAfGB2eBFd34FBeB2GfAcNc9NcJA2BeB2Fd9C2d14C2d9FB2eBA2JcHc9HAfKeBeFd10E2L13RE2d10FeBeKfAHc8XcQfGeBeId9SLfA16fLSd9IeBeGfQcXc7HA2Ie2Bd9SAfAO16AfASd8FBe2IA2Hc6NcQAGeBeFd9LfAD18AfLd6S2dFeBeGAQcNc5HA2Ie2Id9SA2OD18OA2Sd4RA2LEIe2IA2Hc4NcJfGB3Fd8CEfAD20AfECd2LA5FeB2GfJcNc3HA2Ke2Id9CEfAD20AfEd2SfUPBGARIe2KA2Hc2NcHA2B2ePd9CEfAD20AfEdCEAGe2PALPeB2A2HcNHcJfGeB2Fd9CEfAT20AfEd2EA2KBGARFB2eGfJcHc2QAKe2Id4RAECd2CEfAM20AfEd3Af2A3SdIe2KAQc3YAfPe2Id4LA2ECd2EfAP6WVA4VWP6AfECdRfA3LSCdIe2PfAYc2HA2Ie2Fd5Rf2EdCEfABeBeIGAfL4fAGBeBeBAfECEf2EdSd4Fe2IA2Hc2HfVBeBFd6Rf2RCSA2B2eKAfEC6EA2KeB2A2SEf2ECd6FBeBUfHc2JfGB3Fd7Ef2REfABePfAC10AfPeBAfRAfRCd7FB3GfJc2JfGB3Fd7CEAfA3B2A2C12A2B2A3fRd9FB3GfJc2JfGeB2Fd8CEAfA2BKAEC12EAKBA2fLd10FB2eGfJc2JfGeB2Fd9CSLfAIUAC3RLC4L2C3AVIAfLd11FB2eGfJc2JfGB3Fd10CEAUKfEC2RA2RC2RA2RC2EfKUAECd10FB3GfJc2JfGB3Fd11EAVKfEC2Ef2EC2Ef2EC2EfKVAEd11FB3GfJc2HfUBeBFd10CEAVKfEC14EfKVAECd10FBeBUfHc2HA2Ie2Fd10CEAUKfEC14EfKUAECd10Fe2IA2Hc2HAfPe2Id10CEAUKfRC2RAEC4EARC2RfKUAECd10Ie2PA2c4QAKe2Id10CEA2BVAC3LALE2LALC3AGBA2ECd10Ie2KAQc2HcJfGeB2Fd9CEfABKAEC3EA4EC3EAKBAfECd9FB2eGfJcHNcHA2Be2Pd9CEfAB2VAEC4E2C4EAGB2AfECd9PeB2A2HcNc2HA2Ke2Id9CEfABeBA2EC8EA2BeBAfECd9Ie2KA2Hc3NcJfGeBeFd8CEfAB2eIVALbC4ELAVIeB2AfECd8FeBeGfJcNc4HA2Ie2Id8CEfABeBeBaA8aBeBeBAfECd8Ie2IA2Hc5NcQAGeBeFd7CEfAB6IKGV2GKIB5IAfECd7FeBeGAQcNc6HA2Ie2BFd6CEfAM20AfECd6FBe2IA2Hc7XcQfGB2eId6CEfAZK18ZAfECd6IeB2GfQcXc8HA2KeBeFd5CEfAD20AfECd5FeBeKA2Hc9NcQA2IeB2Fd4CEfAD20AfSCd4FB2eIA2JcNc9NHAfGB2eBFd4SA2OD18OA2Sd4FB4GfAHNc12HA2GeBeBFd3CRfAD18AfRCd3FBeBeGA2Hc13NcJA2WeBeBFd3SA3UO14UA3Cd3FBeBeWA2JcNc13NcJAfWeB2eIFd2SLfA16fLSd2FIeB2eWfAJcNc15HcJA2GBeBeBFd3ERL14REd3FBeBeBGA2JcHc19JA2GBeB2eIFd20FIe2BeBGA2Jc21HcJAfAKe2Be2IF2d14F2Ie2Be2KAfAJcHc23HQA2GIe2Be2BIPF10PIBe2Be2IGfA2Hc28JAfAGIe2B2e2B10e2B2e2IGAfAJc31HQA3GKBe5B6e5BKGA3QHc31Nc2JQAfA2GKPIB3e2B3IPKGA2fAQHc2Hc35HQA2fAfAUG6UAfAfA2QHc42HJ2QA2f8A2QJ2Hc43Nc4H3J6H3c4Nc44HNc14NHc23" },
    zero = { "f5edd9fe231a2df90fa9a3ff642e94ffcb9ff3ff5d515dfc1f1430209065acff9d909cfe271c306137274aff4b2c63fffd598dff00006102764f99ff1d4e5affd4c8b9fe271c30a7b38dd0ffe0b2b2fe54939dffac70e6ff867b7bfe5500550300550003c172ffff00000000682d9cfffdf6dcfe24192dfc1c1326fe6d31a3ff", "a24Na14Na45Na4G3J6G3a4Na43G2JRd2e8d2RJGa43GRBe2BeBKF6KBeBe2BJGa38JBde2BFITQAc2A2c2AQTIFBe2dRJa34GRdBdFIA5c8A5IFdBdRGa31RdedFQA2c6A6c6A2QFdedRa26NaGBdeFQA2c3A2EIHOf4OHIEA2c3A2QFBdBGaNa23JdeBIA2c3EIOb2DbD2b5Db2OIAc3A2IBedJa23JdBFA2c3EHb4D2fDLb2D5b4HEc3A2FBdJa19GaJdBFcAc2AHb2D3b2fLdeLfb6D3b2HAc2AcFBdJaGa15NaJdeWAc3IDbD2b4fLe2dLf6b4D2bDIc3AWedJaNa13NaJdBWAc2AHb2Db5fLedLedLbDLKDfb5Db2HAc2AWBdJaNa13GdBFAc2AHbD2b6fKBOVLBed2Bedb7D2bHAc2AFBdGa12NGBeFc3AHbDb8DKBHV2OKd2LKeDfb7DbHAc3FeBaNa9NaJdBA2cAHbDb7f3LBLV2ZV3ZLBLf2b7DbHAcA2BdJaGa9GdeIA2cHbDb6fbL2K2d2LD3O2DKdKL2bfb6DbHcA2IedGa8XaReFAc2SbDb6fDKeB2d3B8d2BeKDfb6DbEc2AFeRaXa7Gd2QAcADbDb5Dbd3P16d3bfb5DbfAcAQd2Ga6NaRBFAc2HbDb6DKdBC18BdKfb6DbHc2AFBRaNa5Gd2QAcEbDb6fbd2PC18Pd2bfb6DbEcAQd2Ga4NaJeFc3HbDb6fDd2C20d2Dfb6DbHc2AFeJaNa3GB2IAcAb9fDdBC20BdDfb9AcAIB2Ga2NaGdBA2cIbDb7fDdBC20BdDfb7DbIcA2BdGaNGaJeFAcAObDb7fDeBU20BdDfb7DbOAcAFeJaGa2RBIAcAb2Db7fDeBM20BeDfb10AcAIBRa3YBeTAcSbDb8fDeBT6HLd4LHT6BeDfb8DbScATeBYa2GdBQAcHbDb8fDeBA2cA2FBeKL2KeBFA2cA2BeDfb8DbHcAQBdGa2GeLAc2HbDb8fDeBAcAIdBOSE4SOBdIAcABeDfb8DbHc2AKeGa2JeFc2AObDb8fDeBA2TeBSE8SdeTA2BeDfb8DbOAc2FeJa2JeFAcAObDb8fDeBA2BdSE10SdBA2BeDfb8DbOAc2FeJa2JeFAcAfb10fDeBAIBHE12HBIABeDfb10fAcAFeJa2JeFAcAfb9f2LeBAK2E2SL2SE2SL2SE2KLABeLf2b9fAcAFeJa2JeFc2AfbDb6fbKdeKIeOE2FB2FE2FB2FE2OeIKedKbfb6DbfAc2FeJa2JeFc2AObDb4DfLdedeKIeHE2HeBOE2OBeHE2HeIKededLfDb4DbOAc2FeJa2GeKAc2HbDb3fbKdeKLeKIeHE3VSE4SVE3HeIKeLKedKbfb3DbHcA2KeGa2GdBQAcHbDb2fDdedLfDeKIeHE4OHE2HOE4HeIKeDfLdedDfb2DbHcAQd2Ga2GBeTAcSbDb2LdedLf2DeKIeFE3OBeH2eBOE3FeIKeDf2LdedLb2DbScATB2a4RBIAcAb2fLedKbfbfDeBALBE2HeBdB2dBeHESdFABeDfbfbKdBLfb2AcAIBRa2GaJeFAcAObfLdLf2b2fDeBAIBOEeBSHe2HSBdEOBIABeDfb2f2LdLfbOAcAFeJaGNaGdBA2cIbD2bfb4fDeBAcLBH2VE2H2E2VH2BFcABeDfb4fbD2bIcA2BdGaNa2GB2IAcAb9fDeBA3BeHE8HB2A3BeDfb9AcAIB2Ga3NaJeFAc2HbDb6fDeBAcAQLBLHS4HLBLQAcABeDfb6DbHc2AFeJaNa4Gd2QAcEbDb6fDeBA2cA2IB2dK2dB2IA2cA2BeDfb6DbEcAQd2Ga5NaRBFAc2HbDb5fDeBA6QIFL2FIQA5QBeDfb5DbHc2AFBRaNa6Gd2QAcAfbDb4fDeBM20BeDfb4DbfAcAQd2Ga7XaReFc3EbDb4fDeBOI18OBeDfb4DbSc3FeRaXa8GdBIAc2HbDb3fDdBC20BdDfb3DbHcA2IBdGa9NaRdBQAcAHbDb2fDd2C20d2Dfb2DbHAcAQBdJaNa9NGBeFc3AHbDbfbd2PC18Pd2bfbDbHAc3FeBGNa12GdBFAc2AHbD2fKdBC18BdKfD2bHAc2AFBdGa13NaJdBWAc2AHb2fbd3KP14Kd3bfb2HAc2AWBdJaNa13NaJdeWAc3SfbfbKed16eKbfbfSc3AWedJaNa15GaJdBFcA2cAHbDbLK15L2D2bHAcA2cFBdJaGa19JdBFA2c3AHbD2f14D2bHAc3A2FBdJa21GaJdeBIA2c3EIOb14OIEc3A2IBedJaGa23GBdeFQA2c3A2IH2Of4OH2IA2c3A2QFedBGa28JdedFQA3c5A6c5A3QFdedJa31GRdBdFIA5c7A6IFdBdRGa31Ga2GRdeB2FITQAc2A2c2AQTIFB2edRGa2Ga35GRBdeBeBKF6KBeBedBRGa42GJ2Rd2e8d2RJ2Ga43Na4G3J6G3a4Na44GNa14NGa23" },
    mirror = { "595b67fedaebe9fe9a9a9afefcce4cff2c2233f394753eff1f143020393444ff271c30616a5438ff00006102d1c9bafe271c30a7d6ab46ffb18d41ff737b85ffb3ccd5ff8d7b67fe7c838bff463633ffc1b6abfd403c4cff5500550300550003a2b6c0ff000000005b6470ff241a2efc150b25fefdf4dcfefefbe4ff1b1128fe", "Z24KZ14KZ45KZ4G3I6G3Z4KZ43G2IMb2f8b2MIGZ43GMEf2cfEHA6HEfcf2EIGZ38IEbf2EACULBd2e2d2BLUCAEf2bMIZ34GMbcbACBe4d8e4BCAbcbMGZ31MbfbALe2d3e2dB6de2d3e2LAbfbMZ26KZGEbfALe2de2B2C3A2a2A2C3B2e2de2LAcbEGZKZ23IbfECe2dedLCAaA3a6A3aACBdede2CEfbIZ23IbcABed3LCaAa16AaCLd3eBAcbIZ19GZIbcAdedeBCA2a20A2CBededAcbIZGZ15KZIbfRed3CaAa24AaCd3eRfbIZKZ13KZIbcRed2BCAa8A2H2E4H2A2a8ACBd2eRcbIZKZ13GbcAed2BPAa7AHbfc3f2c3fbHAa7APBd2eAcbGZ12KGEfAd3BPAa7HbcbTJFO4FJTbcbHa7APBd3AfEZKZ9KZIbEBedBSAa7Hf2JND10NJf2Ha7ASd2eBEbIZGZ9GbfCeBeCAa7EfbFD2NOFJ4FOND2FbfEa7ACedeCfbGZ8WZMfAedeCAa7HfEOD2FTfc6fTFD2OEfHa7ACedeAfMZWZ7Gb2LedBa8VfbODNJc2EA2P2A2Ec2JNDObfAa8BdeLb2GZ6KZMcAed2CAa6AbfFDNTcESQeB5QSEcTNDFfbAa6ACd2eAcMZKZ5Gb2Le2LAa7HcJD2JcEYBe2B7YEcJD2JcHa7ALe2Lb2GZ4KZIfAed2CAa7EcODOfbCBe3B8CbfODOcEa7ACd2eAfIZKZ3GEcCedBa8AfENDJcABe3B10AcJDNEfAa8BdeCcEGZ2KZGbEBe2CAa7AcJDNb2Qe3B11Qb2NDJcAa7ACe2BEbGZKGZIfAedBAa8HcJDOcABe2B3CA2CB6AcODJcHa8Ad2eAfIZGZ2McCedBa9HcFDRcAB4QAc4AQB4AcRDFcHa9BdeCcMZ3XEfUe2CAa8HcFDFcAB4VEb4EVB4AcFDFcHa8ACe2UfEXZ2GbELedCAa8HcFDFcAB3Ccb6cCB3AcFDFcHa8ACdeLEbGZ2GfVBd2CAa8HcFDFcAB3Acb6cPB3AcFDFcHa8ACd2BHfGZ2IfAd2BAa9HcFDFcAB3Acb6cAB3AcFDFcHa9PBd2AfIZ2IfAedBAa9HcFDFcAB3Acb6cAB3AcFDFcHa9ABd2AfIZ2IfAedBAa9HcFDFcAB3Acb6cAB3AcFDFcHa9ABdeAfIZ2IfAedBAa9HcFDFcAB3Pcb6cPB3AcFDFcHa9ABdeAfIZ2IfAd2BAa9HcFDFcAB3Cfb6cCB3AcFDFcHa9ABd2AfIZ2IfAd2BAa9HcFDFcAB4AEb4EAB4AcFDFcHa9ABd2AfIZ2GfHBedCAa8HcFDFcAB5PEb2ESB5AcFDFcHa8ACdeBHfGZ2GbELedCAa8HcFDFcAB6Q4B6AcFDFcHa8ACdeLb2GZ2GEfUe2CAa8HcFDFcAB16AcFDFcHa8ACe2UcEZ4McCedBa9HcFDFcAB4QA2H2A2QB4AcFDFcHa9BdeCcMZ2GZIfAedBAa8HcFDFcAB3Cbcfb2fcbCB3acFDFcHa8ABdeAfIZGKZGbEBe2CAa7HcFDRcAB2Ccb8cCB2AcRDFcHa7ACe2BEbGZKZ2GEcCedBa8HcJDOcHB2Hfb8fHB2HcODJcHa8BdeCcEGZ3KZIfAed2CAa6AcJDNEfQCcb10cCQfENDJcAa6ACd2eAfIZKZ4Gb2Le2LAa6AbENDJcASEb10ESAcJDNEbAa7LdeLb2GZ5KZMcAed2CAa6EcFDNb2Eb12Eb2NDFcEa6ACd2eAcMZKZ6Gb2LedBa7AfENDFcb4fc4fb4cFDNEfAa6ABdeLb2GZ7WZMfAd2eCAa6EcJD2Jcb2HaP4aHb2cJD2JcEa6ACed2AfMZWZ8GbcCeBeCAa5AbfFD2FbfbEA4EbfbFD2FfbAa5ACeBeCcbGZ9KZMbELedBSAa5HfbFD2NJEfc4fEJND2FbfVa5ASBdeLEbIZKZ9KGEfAd3BA2a5HbfJND2NO6ND2NJfbHa5APBd3AfEGKZ12GbcAed2BSAa5AbcEFND8NFEcbAa5ASBd2eAcbGZ13KZIbcRed3CAa5AEfcbTJ2F2J2TbcfEAa5ACd3eRcbIZKZ13KZIbfRed2eCaAa5AHbc8bHAa5A2Ced2eRfbIZKZ15GZIbcAdeBeBCaAa5A3H3VA3a5AaCBeBedAcbIZGZ19IbcABed3BCaAa4Aa6Aa4AaCBd3eBAcbIZ21GZIbfECe2dedLCAaA4a4A4aACLdede2CEfbIZGZ23GEbfALe2de2B2C3A2a2A2C3B2e2de2LAfbEGZ28IbfbALe2d3ed2B6d2ed3e2LAbfbIZ31GMbcbACBe5d6e5BCAbcbMGZ31GZ2GMbfcEACULBd2e2d2BLUCAEcfbMGZ2GZ35GMEbfcfEHA6HEfcfbEMGZ42GI2Mb2f8b2MI2GZ43KZ4G3I6G3Z4KZ44GKZ14KGZ23" },
    karen = { "1f152afadd4379ff63585ffdefc8aafef3ddcffe1f143020fad75dffdb3b74ff271c3061e7608bffdfa1a2fe582e46fea29592fe8d7667fe00006102d0b153ffa73863ff271c30a7472c39ffac8f5bff63503cff3e3444ff5500550300550003bfbbc1ff00000000e0457bfffefdf3ff1a1228fefdf5dcfe251a2efbf0cd5aff", "Z24OZ14OZ45OZ4F3I6F3Z4OZ43F2IRe2c8e2RIFZ43FRAc2AcAVC6VAcAc2AIFZ38IAec2ACMKDEd2b2d2EDKMCAc2eRIZ34FReAeCMEb4d8b4EMCeAeRFZ31ReceCDb2d3b2dE6db2d3b2DCeceRZ26OZFAecCDb2d2bE2K2J3a2J3K2E2bd2b2DCAeAFZOZ23IecAMb2dbdEKJaH3B2a2B2H3aJKEdbdb2MAceIZ23IeACEbd3KJBHBa14BHBJKd3bECAeIZ19FZIeACdbdbEJH2a20H2JEbdbdCAeIZFZ15OZIecNbd3KaHa24HaKd3bNceIZOZ13OZIeANbd2EJHa10B9a9HJEd2bNAeIZOZ13FeACbd2EJHa9B2a9B2a8HJEd2bCAeFZ12OFAcCd3EJHa8Ba2JaBQ5B2JaB2a7HJEd3CcAZOZ9OZIeAEbdEJHa7B2aBQL2e2c3e2SLQa2Ba7HJEdbEAeIZFZ9FecMbdbKHa7Ba2QScAc2A4e2A2eLQa2Ba6HKd2bMceFZ8WZRcCbdbKHa7BaBLcAeUTP2f3P2NSeceQa2Ba6HKbdbCcRZWZ7Fe2DbdEa8BaHScANPG10fPUAcLBaBa7EdbDe2FZ6OZRACbd2JHa6BaBScAPG2f11GfNecLaBa6HJd2bCARZOZ5Fe2DbdEHa9LcAPGf15GCAeQaBa6HEdbDe2FZ4OZIcCbd2JHa6BaQceTGf18UcSBaBa5HJd2bCcIZOZ3FA2MbdEa7Ba2SANGf18GPAcQaBa7EdbMA2FZ2OZFeAEb2KHa6BaQcAPGf19GNALaBa6HKb2EAeFZOFZIcCbdEJBa6BaLACGf14G2f4GPe2HaBa5BJEdbCcIZFZ2RAMbdEa7BaBecPGf12G2P2Gf4GUAQJBa7EdbMARZ3XAcKb2KHa6BaQcAfG13PNAeTGf3GNALaBa6HKb2KcAXZ2FeADbdKHa6BJQAUG2PNTP2f3P2TUA3cePGf2GTcSa8HKdbDAeFZ2FcLEd2JHa6BaLANG2UAcA2S3AcA2eCNLASf3GPceBaBa5HJd2EVcFZ2IcCd2EJBa8ScTGfAe2Ac4A2LCNCLcecTGfGPAeHaBa5BJEd2CcIZ2IcCbdEJa8BScPGPcAKCA2e2AMKLeceL2AUGfGfAeQaBa6JEd2CcIZ2IcCbdEa9BecPGTACD2KAe3K2ce2AK2cAPG2fScQaBa7EdbCcIZ2IcCbdEa7BaBe2PGNACD2NAeSKD2KAeANDAcTGf2ScQaBa7EdbCcIZ2IcCd2EJa6BaBe2PGUAND2NA2CD4CA2NDCATGf2ScQaBa6JEd2CcIZ2IcCd2EJBa5BaBe2PGUAND3N2KD4KNTKDCANGf2ScQaBa5BJEd2CcIZ2FcVEbdJHa5BaBecPGUAND15NACGf2ScQaBa5HJdbEVcFZ2FeADbdKHa7BAcPGUAND15NAUG2PAeHaBa5HKdbDe2FZ2FAcKb2KHa8ScTGCAND15NAUG2PAeBaBa5HKb2KA2Z4RAMbdEa9LcCTUALD15TAUG2PceBa8EdbMARZ2FZIcCbdEJBa5BaLc4ecTD4TCL2CTD2KDNAUfPNcSa7BJEdbCcIZFOZFeAEb2KHa5BaQL4AcAKDKCA2c2A2CKDKAcA2ec2LaBa5HKb2EAeFZOZ2FA2MbdEa7Ba2B2aBSACMA2LNK2NLA2MLAc3eL2QaBa6EdbMA2FZ3OZIcCbd2JHa6Ba3BaHecA2ND6NA2ceQ2HB2JaBa5HJd2bCcIZOZ4Fe2DbdEHa8B2aBaHSceCNTM2TNCecSHJa4B2a6BEdbDe2FZ5OZRACbd2JHa10B2JaLec8eLaJB5a7HJd2bCARZOZ6Fe2DbdEa9B2a2QL2ec8eL2Qa2B2a7BaEdbDe2FZ7WZRcCd2bKHa6BaJQLeA2eVC6VeA2eLQJaBa6HKbd2CcRZWZ8FeAMbd2KHa4BaBQeAeCMEb8EMCeAeQBaBa4HKdEbMAeFZ9OZReADbdEJHa2Ba2LcACEb14ECAcLa2Ba2HJEdbDAeIZOZ9OFAcCd3EJHaBaLceMb18Mc2LaBaHJEd3CcAFOZ12FeACbd2EJHJQc2Mb20Mc2QJHJEd2bCAeFZ13OZIeANbd2EKHSACb22CALHKEd2bNAeIZOZ13OZIecNbd2bMA2Eb22EA2Mbd2bNceIZOZ15FZIeACdb2CACb24CACb2dCAeIZFZ19IeACEbA2Yb24MA2dECAeIZ21FZIecAMNVEb24EVNMAceIZFZ23FAecCMb26MCceAFZ28IeA2CKDMC18MDKCA2eIZ31FReAeCMNCLeA10eLCNMCeAeRFZ31FZ2FRec2LCNM12NCLc2eRFZ2FZ35FRAcAceAC7LAecAcARFZ42FI2Re2cA6ce2RI2FZ43OZ4F3I6F3Z4OZ44FOZ14OFZ23" },
    otis = { "21192cfc5d5d5afde6e6dffea7c47cff1e143020639063ff271c30619c9b93fe3d824bff543431ffaecb85ffd1cfb8fe000062028aa170ff271c30a7366543ff2f4e3cffc73a2bff867a7bfeb2362bff3c3343ff433947fec1b6aafd550055037b7784ff00550003827e8bff000000003b7c49ff24192dfcfcf9e7fffcf3dbfe", "b24Mb14Mb45Mb4E3G6E3b4Mb43E2GOd2A8d2OGEb43EOA6UB6UA6GEb38GAdA3BHWLCf2e2f2CLWHBA3dOGb34EOdAdBHCe4f8e4CHBdAdOEb31OdAdBLe2f3e2fC6fe2f3e2LBdAdOb26MbEAdABLe2fe2fLKHF8HKLfe2fe2LBAdAEbMb23GdA2He2fefLHFc2Qc8Qc2FHLfefe2HA2dGb23GdABCefefLFc20FLfefeCBAdGb19EbGdABfefeCFc24FCefefBAdGbEb15MbGdASef3Hc28Hf3eSAdGbMb13MbGdASefeCFc30FCefeSAdGbMb13EdABefeCFc32FCefeBAdEb12MbA2Bf3CFcBc30BcFCf3BA2bMb9MbGdACefCFc28I2c6Ff2eCAdGbEb9EdAHeCeFcBc26IQ2c5BcFeCeHAdEb8XbOABefeKc15I3c4I3c2IcQd2PIc6KefeBAObXb7Ed2LefCIc12I2cPQA6QPcIcAd2Qc8FCfeLd2Eb6MbOABefeFc12IPA2d10A3d2PIc9FefeBAObMb5Ed2Le2Lc12IQd4A8d4APIc11Le2Ld2Eb4MbGABf3Fc11IQd2A2J10Ad3PIc11Ff2eBAGbMb3EA2He2Lc11Icd2AJ14Ad2c13Le2HA2Eb2MbEdACfeHc11IQd2J4A8J4d2QIc11HefCAdEbMEbGABef2Fc12AdAJAd2A8d2AJAdAc12Ff2eBAGbEb2OAHe2Lc11IPd2AdA3B3F2B3A3dAd2PIc11Le2HAOb3ZA2We2Hc11IPd4BN2DK6DN2Bd4PIc11Ke2WA2Zb2EdALe2Nc11IPd2ANKD12KNd3PIc11Ne2LAdEb2EAVCefFc13A2BKD14KBA2c13FfeCUAEb2GABf2CFc12IA2BKD14KBA2Ic12FCf2BAGb2GABf2CFc13A2FKD14KFA2c13FCf2BAGb2GABefCFc13AdND2NB2ND4NB2ND2NdAc13FCfeBAGb2GABefCFc13AdNDKBA3D4A3BKDNdAc13FCfeBAGb2GABf2CFc13AdND2BA2BD4BA2BD2NdAc13FCf2BAGb2GABf2CFc13AdNKDNB2ND4NB2D2KNdAc13FCf2BAGb2EAUCefFc13AdNKD2K2D6K2D2KNdAc13FfeCUAEb2EdALe2Nc13A2FKD14KFA2c13Ne2Ld2Eb2EA2We2Kc12IA2BKD14KBA2Ic12Ke2WA2b4OAHe2Lc12IQA2D2K12D2A2PIc12Le2HAOb2EbGABef2Fc11IcdAFDB4FB2FB4DFAdcIc11Ff2eBAGbEMbEdACe2Hc12IQA2NBA10BNA2QIc12He2CAdEbMb2EA2He2Lc14A3NBAd3Ad2ABNA3c14Le2HA2Eb3MbGABefeFc12IPA3FBd2B2d2BFA3PIc12FefeBAGbMb4Ed2Le2Lc13IPA2dAdAN2AdAdA2PIc13Le2Ld2Eb5MbOABefeFc13IcQd4A2d4QcIc13FefeBAObMb6Ed2LefCFc10IcPQA2d3A2d3A2QPcIc10FCfeLd2Eb7XbOABf2eKc9IPAdA2dAd2J2d2AdA2dAPIc9Kef2BAObXb8EdAHefeFcBc6QdAdBHCYAJR2JAYCHBdAdQc6BcFefeHAdEb9MbOdALefCFcBc4AdABC2e2BAJR2JABe2C2BAdAc4BcFCfeLAdGbMb9MEA2Bf3CFcBcIQdAHe2C3BATR2TABC3e2HAdQIcBcFCf3BA2EMb12EdABef2CFcIPdAHeC3eCAdTR2TdUCeC3eaAdPIcFCefeBAdEb13MbGdASef3NcA2BeC4eCAdTR2TdACeC4eBA2cNf3eSAdGbMb13MbGdASef2eHA2CeC4eHAJRT2RJAHeC4eCA2Hef2eSAdGbMb15EbGdABf2eSABeC5eHAJRT2RJAHeC5eBASe2fBAdGbEb19GdABCeA2HeC5eBAJRT2RJABeC5eHA2fCBAdGb21EbGdA2HSUCeC6VAJRT2RJAVC6eCUSHA2dGbEb23EAdABHe2C2e4YAdJR2JdAYe4C2e2HBAdAEb28GdA2BH3B5AdAJ2AdAB5H3BA2dGb31EOdAdBHSBVdA10dVBSHBdAdOEb31Eb2EOdA2VBSH4NB2NH4SBVA2dOEb2Eb35EOA4dAB7VAdA4OEb42EG2Od2A8d2OG2Eb43Mb4E3G6E3b4Mb44EMb14MEb23" },
    breezy = { "f7f4e9fe20152afc60565ffd27355affe5b58efe1f143020271c30619e9798fe5daed7ff2f9edaff8b736bfe00006102c99b7bff271c30a72b709effb48c72ff294d70ffd9c7b2fe9dcad8ff473b47fe2c87bcff41313cff55005503765f29ff846b2affffe01dff817b85ffabbdcaff005500037f7a83ff000000002e9ad5ff", "e24Le14Le45Le4F3G6F3e4Le43F2GNB12NGFe43FNB6DC6DB6GFe38GB5CHERA8REHCB4NGe34FNB3CHA18HCB3NFe31NB3CRA22RCB3Ne26LeFB3CRA7SbI3f2I3S2A7RCB3FeLe23GB3HA6SIf14ISA6HB3Ge23GB2CA5SIf20ISA5CB2Ge19FeGB2CA5If24IA5CB2GeFe15LeGB2KA4Sf28SA4KB2GeLe13LeGB2KA4If30IA4KB2GeLe13FB2CA4If13J6f13IA4CB2Fe12LFB2CA4If10Jf2UO6Uf2Jf10IA4CB2eLe9LeGB2A4If9J2OQDB8DQOJ2f9IA4B2GeFe9FB2HA3If8JfQB5DC4DB5QfJf8IA3HB2Fe8WeNBCA3Sf8JODB2THbA2Hd2HA2bHTB2DUJf8SA3CBNeWe7FB2RA3f8JOB2DHA4HB4HA4HDB2OJf8A3RB2Fe6LeNBCA3If9B2CA5HB2Y2B2HA5CBDf9IA3CBNeLe5FB2RA3f8JQBTA6aBYZ2YBaA6TBQJf8A3RB2Fe4LeGBCA3If8JB2HA6HBXZ2XBHA6HB2f9IA3CBGeLe3FB2HA3f8JOBTA8B2X2B2A8TBOJf8A3HB2Fe2LeFB2A3Sf8JQBHA8HB4HA8aBQJf8SA3B2FeLFeGBCA3If8OB11DB4DB11Of8IA3CBGeFe2NBHA3f8JQB28QJf8A3HBNe3cB2EA2Sf9JB2D24B2Jf9SA2EB2ce2FB2RA2If9JOB2D22B2OJf9IA2RB2Fe2FBTA3If10JQB24QJf10IA3DBFe2GBCA3If11JDB22DJf11IA3CBGe2GBCA3If13DBKM16KBDf13IA3CBGe2GBCA3f14DBPRE2C2PE4PC2E2RPBDf14A3CBGe2GBCA3f14DBPE2KB2VE4VB2KE2PBDf14A3CBGe2GBCA3Jf13DBPE2KB2CE4CB2KE2PBDf13JA3CBGe2GBCA3If13DBPE3K2E6K2E3PBDf13IA3CBGe2FBDA3If13DBPE16PBDf13IA3DBFe2FB2RA2If13DBKRE14RKBDf13IA2RB2Fe2FB2EA2Sf12JQBKEM14EKBQJf12SA2EB2e4NBHA3f12JOBTCB14CTBOJf12A3HBNe2FeGBCA3If12JB2PKB3C6B3KPB2Jf12IA3CBGeFLeFB2A3Sf12JQB2EKB2TKP2KTB2KEB2QJf12SA3B2FeLe2FB2HA3f14DBTEPVB6VPETBDf14A3HB2Fe3LeGBCA3If12JUB3PEPKC2KPEPB3UJf12IA3CBGeLe4FB2RA3f13JUDB2TKP4KTB2DUJf13A3RB2Fe5LeNBCA3If13JfQB10QfJf13IA3CBNeLe6FB2RA3f11JfOQDB10DQOfJf11A3RB2Fe7WeNBCA3Sf9JODB4DC6DB4DOJf9SA3CBNeWe8FB2HA3If8OB3CHA10HCB3Of8IA3HB2Fe9LeNB2RA3If6QB2CA16CB2Qf6IA3RB2GeLe9LFB2CA4If4QB2HA18HB2Qf4IA4CB2FLe12FB2CA4IfJOB2HA20HB2OJfIA4CB2Fe13LeGB2KA4IfDBCA22CBDfIA4KB2GeLe13LeGB2KA4HB2A24B2HA4KB2GeLe15FeGB2CA3KBCA24CBKA3CB2GeFe19GB2CA2B2HA24HB2A2CB2Ge21FeGB3HKDA26DKHB3GeFe23FB3CHA26HCB3Fe28GB3CE2HC18HEHCB3Ge31FNB3CHKCTB12TCKHCB3NFe31Fe2FNB3TCKH12KCTB3NFe2Fe35FNB6C7TB6NFe42FG2NB12NG2Fe43Le4F3G6F3e4Le44FLe14LFe23" },
    driver = { "22172bfae4ddd2fe695d5dfd1f143020271c3061dcceb2feb4985dffa19b9dfe90774ffe00006102271c30a7c3aa78ff3a3143ff433b4dffc9b797fe453636ff66523cff55005503a2813fff817b87ffc1bec4ff005500037c7682ffbebbc0ffb4dce6ff00000000a78849fffefcf3fffdf3dbfe241a2efb1c1228fe4e4656fe", "Z24JZ14JZ45JZ4D3E6D3Z4JZ43D2EKd2e8d2KEDZ43DKAe2AeAMf2C2f2MAeAe2AEDZ38EAde2ACHOFBc2b2c2BFOHfAe2dKEZ34DKdAdCHBb4c8b4BHCdAdKDZ31KdedCFb2c3b2cB6cb2c3b2FCdedKZ26JZDAdeCFb2cb2cF2OG3a2G3OF2cb2cb2FCAdADZJZ23EdeAHb2cbcFOGa2Sa8Sa2GOFcbcb2HAedEZ23EdAfBbcbcFGa20GFcbcbBfAdEZ19DZEdACcbcbBLa24LBbcbcCAdEZDZ15JZEdeIbc3Fa28Fc3bIedEZJZ13JZEdAIbcbBLa30LBbcbIAdEZJZ13DdACbcbBGa32GBbcbCAdDZ12JDAefc3BGa34GBc3feAZJZ9JZEdABbcBGa36Gc2bBAdEZDZ9DdeHbcbLa38LbcbHedDZ8RZKeCbcbFa40FbcbCeKZRZ7Dd2FbcBa42BcbFd2DZ6JZKACbcbLa42LbcbCAKZJZ5Dd2Fb2Fa44Fb2Fd2DZ4JZEefc3Ga6I2C20Ia15Lc2bfeEZJZ3DA2Hb2Fa6QdA21dQGa14Fb2HA2DZ2JZDdABcbOa5QAdfC19fedIGa13ObcBAdDZJDZEeCbc2Ga5A2Hb21CA2Ia13Gc2bfeEZDZ2KAHb2Fa5IdABb18TABbfA2Ia13Fb2HAKZ3VAeOb2Fa5IeAb5B2b4BXBb5fA2BbNA2Ga12Fb2OeAVZ2DdAFb2La5IeAb4BAefBbCdAHb5fe2dB2MAPa12Lb2FAdDZ2DeNBbcGa5IeAb4BCA2fWAdfBb5fAMAdB2A2Pa11GcbBMeDZ2Eefc2BGa5IeAb5BUNe2dHBb6fAHCAdB2dAQa10GBc2feEZ2Eefc2BGa5IeAb3BfeA2d2AMeAHb4fAHYfedB2deQaGa7GBc2feEZ2EeCbcBa6IeAb2BdA2dAd2AeAeAHb3fAd5eBHe2PCa8BcbCeEZ2EeCbcBa6IeAb2CACB2HMdWB2HAdBb2Td6ABbHdA3QIa5BcbCeEZ2Eefc2BGa5IeAb2TNBb3fABb3CfBb3B6b4BHNeAPa4GBc2feEZ2Eefc2BGa5IeAb8NABb22HA2a4GBc2feEZ2DeMBbcGa5IeAb8NABb22UAPa4GcbBMeDZ2DdAFb2La5IeAb8NABb22HAPa4Lb2Fd2DZ2DAeOb2Fa5IeAb8NABb22HAPa4Fb2OA2Z4KAHb2Fa5IeAb8NABb22HAPa4Fb2HAKZ2DZEefbc2Ga4IeAb6B2NABb14B2b6HAPa3Gc2bfeEZDJZDdABcbOa4IeAb4HfAd2eHb12HfAdACBb3HAPa3Ob2BAdDZJZ2DA2Hb2Fa4IeAb3HA2d5Hb10CAed2eA2Bb2HAPa3Fb2HA2DZ3JZEefbcbLa3IeAb2HAdMNfNAdeBb8HAdMNfNA2MBbUAPa2LbcbfeEZJZ4Dd2Fb2Fa3IdAXBNeMf5A2fB7HAdMf5A2CBHePa2Fb2Fd2DZ5JZKACbcbLa2Ie2A2d2Nf5NdeA8dAf6MdeA2eAaLbcbCAKZJZ6Dd2FbcBa3PA3dAf7d2A8dAf6Nd2A3QGBcbFd2DZ7RZKefc2bFa4GId2f6Nd2Ia5GQeAf6MeAa4Fbc2feKZRZ8DdAHbcbLa4GAdMf5MeAa7Id2Nf5AePa3LbcbHAdDZ9JZKdAFbc2Ga4QedMf3MdeQa8PeANf3Md2IGaGBcbFAdEZJZ9JDAefc3BGa4PAdA3dAPa9IAedA2de2QGaGBc3feADJZ12DdACbcbBGa4QAe3AQa11IPde3AQa2GBbcbCAdDZ13JZEdAIbc3La3GICQCIGa13IQ2Ia3Lc3bIAdEZJZ13JZEdeIbc2bFa24Ga3Fbc2bIedEZJZ15DZEdACcbBbBLa24LBbcbcCAdEZDZ19EdAfBbc2bFGaSa16SaGFbc2bBfAdEZ21DZEdeAHb2cbcFOGa14GOFcbcb2HAedEZDZ23DAdeCFb2cb2cFOLG3a2G3LOFcb2cb2FCedADZ28EdedCFb2c2b2c2B6c2b2c2b2FCdedEZ31DKdAdCHBb5c6b5BHCdAdKDZ31DZ2DKdeA2CHOFBc2b2c2BFOHCA2edKDZ2DZ35DKAdeAeAMf2C2f2MAeAedAKDZ42DE2Kd2e8d2KE2DZ43JZ4D3E6D3Z4JZ44DJZ14JDZ23" },
    seller = { "605761fd24192bf5eadfcefe553330ff1f143020fd6192ff9e979bfe271c306190522fffe3ceb5fed69361ff5d2e48ffcf7130ff00006102271c30a7985c6cfecb6e53ffd7b597fe923d5eff684332ff3e3443ff550055030055000300000000c5692cfffefcf2ff181229fe251a2ffbfdf3dbfef85d8cff120a23fe795939ff", "X24NX14NX45NX4E3H6E3X4NX43E2HOb2a8b2OHEX43EOBa2eaBUA6UBaea2BHEX38HBba2BAGRJCc2Z2c2CJRGABa2bOHX34EObebAGCZ4c8Z4CGAbebOEX31ObabAJZ2c2Z3cC6cZ3c2Z2JAbabOX26NXEBbaAJZ2cZ2CJRK2QMY2MQK2RJCZ2cZ2JAebBEXNX23HbaBGZ2cZcJKQY14QKJcZcZ2GBabHX23HbeACZcZcJKY20KJcZcZCAebHX19EXHbeAcZcZJKY24KJZcZcAebHXEX15NXHbaPZc3RY28Rc3ZPabHXNX13NXHbePZcZCKY30KCZcZPebHXNX13EbeAZcZCKY32KCZcZAebEX12NEBaAc2ZCQY34KCZc2AaBXNX9NXHbBCZcCKY36Kc2ZCBbHXEX9EbaGZCZKY38KZcZGabEX8VXOaAZcZRY4ID30IY4RZcZAaOXVX7Eb2JZ2JY5Da30DY5JZ2Jb2EX6NXOeAZcZKY4IBaSPS2DaLPS3PSb2SPS3PLaDS2PSaBIY4KZcZAeOXNX5Eb2JZ2JY5IaBdF2dDaQF5db2dF5QaDdF2dBaIY5JZ2Jb2EX4NXHaAc3KY5TaLFdFdb2dFd3Fdb2dFd3Fdb2dFdFLaTY5KZc2AaHXNX3EBeGZ2JY6DaPFdFQaBdFd3Fdb2dFd3FdBaQFdFPaDY6JZ2GeBEX2NXEbBCcZKY5Ib2F2dFPaLd5Fdb2dFd5LaPFdF2b2IY5KZcCBbEXNEXHaAZc2QY5IaLdFdFSaLFd4Fdb2dFd4FLaSFdFdLaIY5Qc2ZAaHXEX2OeGZ2JY6DaSFd2FLaSFd4Fdb2dFd4FSaLFd2FSaDY6JZ2GeOX3WBaRZ2RY5IBaQFd2FLaPFd4Fdb2dFd4FPaLFd2FPaBIY5RZ2RaBWX2EbBJZ2KY5IaBdFdFdDaQFd4Fdb2dFd4FQaDdFdFdbaIY5KZ2JBbEX2EaLCZcKY5TaLFd2Fdb2dFd4Fdb2dFd4Fdb2dFd2FLaTY5KcZCUaEX2HaAc2CQY5DaDL5b2L8b2L8b2L5DaDY5QCc2AaHX2HaAc2CMY4IDa4B28a4DIY4MCc2AaHX2HaAZcCY6I2DaLG28LaDI2Y6CcZAaHX2HaAZcCY7MIeAZ28AeIMY7CcZAaHX2HaAc2CMY7IeAZ28AeIY7MCc2AaHX2HaAc2CQY6MIeAZ28AeIMY6QCc2AaHX2EaUCZcKY6MIeAZ9GA8GZ9AeIMY6KcZCUaEX2EbBJZ2KY6MIeAZ8ABe8BAZ8AeIMY6KZ2Jb2EX2EBaRZ2RY6MIeAZ7CBbT8bBCZ7AeIMY6RZ2ReBX4OeGZ2JY6MIeAZ7CbBfI6fBbCZ7AeIMY6JZ2GeOX2EXHaAZcCQY5MIeAZ7CbBf8BbCZ7AeIMY5QCcZAaHXENXEbBCcZKY5MIeAZ7CbBf8BbCZ7AeIMY5KZcCBbEXNX2EBeGZ2JY5MIeAZ7CbBf8BbCZ7AeIMY5JZ2GeBEX3NXHaAZcZKY4MIeAZ7CbBf8BbCZ7AeIMY4KZcZAaHXNX4Eb2JZ2JY4MIeAZ7CbBf8BbCZ7AeIMY4JZ2Jb2EX5NXOeAZcZKY3MIeAZ7CbBf8BbCZ7AeIMY3KZcZAeOXNX6Eb2JZ2JY3MIeAZ7CbBf8BbCZ7AeIMY3CZ2Jb2EX7VXOaAc2ZRY2MIeAZ7CbBf8BbCZ7AeIMY2RZc2AaOXVX8EbeGZCZKIMIeAZ7CbBf8BbCZ7AeIMIKZCZGebEX9NXObBJZcCKYIeAZ7CbBf8BbCZ7AeIYKCcZJBbHXNX9NEBaAc2ZCKTeAZ7CbBfIf4IfBbCZ7AeTKCZc2AaBENX12EbeAZcZCPeUG8BbD8bBG8UePCZcZAebEX13NXHbePZcZCABe8a12e8BACZcZPebHXNX13NXHbaPZc2CPD28PCc2ZPabHXNX15EXHbeAcZcZJKY3MY16MY3KCZcZcAebHXEX19HbeACZcZ2JKYIY16IYKJZ2cZCAebHX21EXHbaBGZ2cZ2JKQY14QKJZ2cZ2GBabHXEX23EBbaAJZ2cZ2CJRK2QMY2MQK2RJCZ2cZ2JAabBEX28HbabAJZ2c2Z2c2C6c2Z2c2Z2JAbabHX31EObebAGCZ5c6Z5CGAbebOEX31EX2EObaeBAGRJCc2Z2c2CJRGABeabOEX2EX35EOBbaeaBUA6UBaeabBOEX42EH2Ob2a8b2OH2EX43NX4E3H6E3X4NX44ENX14NEX23" },
    guard = { "665f66fd1e1430209b9491fe271c305fd4a079ff292b43ff907569fe00006302d0c7b9fe271c30a6ddd5c4fe261c2fcf4a3a43fecab5a2fd604d29ff7c7d83ff473536ff55005503fcd61eff00550003b08469ff000000003a4256ff2d364fff24192dfd2b2538fefdf4dcfefefbe2ff1b1229fe160d25fef0e7d2fe514853fc", "V24HV14HV45HV4B3D6B3V4HV43B2DJY2c8Y2JDBV43BJLc2dcZXf2A2f2XZcdc2LDBV38DLYc2ZACNIea2b2a2eINCfZc2YJDV34BJYdYACeb4a8b4eCAYdYJBV31JYcYAIb2a3b2ae6ab2a3b2IAYcYJV26HVBLYcAIb2ab2eKC2A3W2A3C2Keb2ab2IAdYLBV25DYcZCb2abaICAWX5W2X5WACIababaCZcYDVBV21DYdfKbabaNAX3W14X3AIba2bKfdYDV19BVDYdAababKAX2W20XWPKbebaAdYDVBV15HVDYcGba3CWXW24XfCba2bGcYDVHV13HVDYdGba2eAXW27X2Ca3bGdYDVHV13BYdAba2eAXW30XAea2bAdYBV12HVLcfa3eAXW12X8W12XAea3fcLVHV9HVDYZKbaeAXW9X2ZY10ZX2W9XAeabKZYDVBV9BYcCbabPXW9FY6ZY2ZY6FW9XPbabCcYBV8RVJcAbabCXW8XZY3ZFX2FY2FX2FZY3ZXW8XCbabAcJVRV7BY2IbaKW9XY3FX4FYc2YFX4FY3XW9KabIY2BV6HVJdAbabAXW8ZY2X5FYcO2cYFX5Y2ZW8XAa2bAdJVHV5BY2Ib2IXW8FY2X6ZcOS2OcZX6Y2FW8XIb2IY2BV4HVDcfba2AXW7XY2FX6FcQS2QcFX6FY2XW7XAa2bfcDVHV3BLdCb2IW9XYZX8Y2O2Y2X8ZYXW9Ib2CdLBV2HVBYZKabCXW8ZYFX8ZYd2YZX8ZYZW8XCb2KZYBVHBVDcAbaeAXW8ZYFX8FZ4FX8FYZW8XAeabfcDVBV2JdCbaKW10XYZX22ZYXW10KabCdJV3TLcNb2CXW9XY2FX20FY2XW9XCb2NcLTV2BYZIb2CXW10ZYZ22YZW10XCb2IZYBV2BcMea2AXW10XY3cY16cY3XW10XAabeXcBV2Dcfa2eAXW11XYcM2Y14M2cYXW11XAea2fcDV2Dcfa2eAXW12ZYAZY14ZAYZW12XAea2fcDV2DcAbaefW13YZ2cY14cZ2YW13feabAcDV2DcAbaefW13Y2ZY16ZY2W13feabAcDV2Dcfa2eAXW12YZ2Y16Z2YW12XAea2fcDV2Dcfa2eAXW12Y2fc2Y12c2fZYW12XAea2fcDV2BcXebaAXW12ZYG2Z14G2YZW12XAabKXcBV2BYZIb2CXW12ZcGNE14NGcZW12XCb2IY2BV2BLcNb2CXW12ZdGE16AdZW12XCb2NdLV4JdCbaKW13XcQE16QcXW13KabCdJV2BVDcfbaeAXW11XYcGE14GcYXW11XAeabfcDVBHVBYZKb2CXW12FcZE2A10E2ZcFW12XCb2KZYBVHV2BLdCb2IW14ZcMGYd8YGQcZW14Ib2CdLBV3HVDcfba2AXW12XYcZAG8AZcYXW12XAa2bfcDVHV4BY2Ib2IXW13XZcYfG2U2G2fYcZXW13XIb2IY2BV5HVJdAba2AXW14FYc8YFW14XAa2bAdJVHV6BY2IbaKW13XZ2Y10Z2XW12fKabIY2BV7RVJcfa2bCXW9XZY5Z6Y5ZXW9XCba2fcJVRV8BYdCbabPXW7FY3ZF2X8F2ZY3FW7XPbabCdYBV9HVJYZIbaeAXW5ZY2ZX16ZY2ZW5XAeabIZYDVHV9HBLcfa3eAXW3ZY2ZX18ZY2ZW3XAea3fcLBHV12BYdAba2eAXWXY2ZX20ZY2XWXAea2bAdYBV13HVDYdGba2eCXZYZX22ZYZXCa3bGdYDVHV13HVDYcGba2bCdYX24YdCba2bGcYDVHV15BVDYdAa2bGdZX24ZdGb2aAdYDVBV19DYdfKaZcX26cZaKfdYDV21BVDYcZCGYFX24FYACZcYDVBV23BLYcACAXFX20FXPCAcYLBV28DYdZACAXYc2Z12c2YXACAZcYJV31BJYdZACGAfZYcd6cYZfAGCAZdYJBV31BV2BJYc2MAGC12GAMc2YJDV38BJLcdcYZf2A4fMZYcdcLJBV42BD2JY2cd6cY2JD2BV43HV4B3D6B3V4HV44BHV14HBV23" },
    base = { "20182cfbe8d9b8fee1674afff2e7c8fe895733ff584e56fc1f143020589b6aff9a9d8afe271c3061a2614dfea28b74ff00006102271c30a72f443dff356449ffcab59afe3e905affa8c7a1ff623437ff7aaf82ff3e3442ff55005503473c46ff005500037e4c27ffc4a47fff000000003d8e59fffdf3dbfefefae2ff41925bff", "b24Mb14Mb45Mb4G3J6G3b4Mb43G2JNA12NJGb43GNA6VF6VA6JGb38JA5FIQBDd2e2d2DBQIFA4NJb34GNA3FIDe4d8e4DIFA3NGb31NA3FBe2d3e2dD6de2d3e2BFA3Nb26MbGA3FBe2de2dDSIH3f2H3ISDde2de2BFA3GbMb23JA3Ie2dedBIHc14HIBdede2IA3Jb23JA2FDededBHc4f4Hc2Hf4c4HBd3eDFA2Jb19GbJA2FdedeDHc2Hf2c14f2Hc2HDededFA2JbGb15MbJA2Ked3SHcf2c20f2cfSd3eKA2JbMb13MbJA2Ked2DHc2fc24fc2HDd2eKA2JbMb13GA2Fed2DHcfHc26f2cHDd2eFA2Gb12MGA2Fd3DHcfc30fcHDd3FA2bMb9MbJA2Ded2Hcfc15f2c15fcHd2eDA2JbGb9GA2IedeIcfc14R2P2fRc14fcIedeIA2Gb8WbNAFedeScfc14fROA2ORfc14fcSedeFANbWb7GA2BedDfcfc13fcA6cfc13fcfDdeBA2Gb6MbNAFed2Ucfc13fcA3E2A3cfc13fcUd2eFANbMb5GA2Be2Bcfc13fcA3KC2KA3cfc13fcBe2BA2Gb4MbJAFed2Hcfc12fPA3KC4KA3Pfc12fcHd2eFAJbMb3GA2Ie2Bc14fPA3C7KA3Pfc14Be2IA2Gb2MbGA2DdeIcfc11fPA2TC10TA2Pfc11fcIe2DA2GbMGbJAFed2HcHc10fPA2TC12TA2Pfc10fcHd2eFAJbGb2NAIedDc12fPA2TC14TA2Pfc12DdeIANb3YA2Qe2Scfc8fRPA2TC16TA2Pf2c8fcSe2QA2Yb2GA2Be2Icfc7fROA2TC18TA2ORfc7fcIe2BA2Gb2GAXDd2Hcfc6fcA3EC20EA3cfc6fcHdeDVAGb2JAFd2DHcfc5fcA3EC22EA3cfc5fcHDd2FAJb2JAFd2DHcHc4fcA3KC24KA3cfc4HcHDd2FAJb2JAFedDfc5fPA2TKCK24CKA3Pfc5fDdeFAJb2JAFedDfc4fPA3T2A26T2A3Pfc4fDdeFAJb2JAFd2DHcHcRcA7FX2F21A7c3HcHDd2FAJb2JAFd2DHcfc3PA5LB23DLA5PRc2fcHDd2FAJb2GAVDedHcfc2RfRcfA2IdDBD3B14D2BDIA2fcRfRc2fcHdeDVAGb2GA2Be2Icfc6fA2IDLK2aB2D2B8D3B3DIA2fc6fcIe2BA2Gb2GA2Qe2Scfc6fA2IBE5KLB2D2B2D3BQLKELDIA2fc6fcSe2QA2b4NAIedDc8fA2IBE8KLB4QLE6BIA2fc8DdeIANb2GbJAFed2HcHc5fA2IDLE10K2E9BIA2fc5HcHd2eFAJbGMbGA2De2Icfc5fA2ID2BQLKE15KQDIA2fc5fcIe2DA2GbMb2GA2Ie2Bc7fA2IDBDdDQKE13LBD2IA2fc7Be2IA2Gb3MbJAFed2Hcfc4fA2IDB2LKE17LDIA2fc4fcHd2eFAJbMb4GA2Be2Bcfc4fA2IBKE9KL2KE7ZBIA2fc4fcBe2BA2Gb5MbNAFed2Ucfc3fA2IQZE6KLQBD3BQLKE4BIA2fc3fcUd2eFANbMb6GA2BedDfcfc2fA2IBE4KLQBD3B3D3BQLKLdIA2fc2fcfDdeBA2Gb7WbNAFd2eScfc2fA2IdQKLQBD2B10D6IA2fc2fcSed2FANbWb8GA2IedeIcfcfA2ID2BD2B18DIA2fcfcIedeIA2Gb9MbNA2Bed2Hcf2A2IDB22DIA2f2cHd2eBA2JbMb9MGA2Fd3DHcfA2IdD22dIA2fcHDd3FA2GMb12GA2Fed2DHcPAFL24FAPcHDd2eFA2Gb13MbJA2Ked3IPA28PId3eKA2JbMb13MbJA2Ked2eSPO2PO20PO2PSed2eKA2JbMb15GbJA2FdeDeDURcf20cRUDededFA2JbGb19JA2FDed2eBHc4H5c2H5c4HBed2eDFA2Jb21GbJA3Ie2dedBIHc14HIBdede2IA3JbGb23GA3FBe2de2dBSUH3f2H3USBde2de2BFA3Gb28JA3FBe2d2e2d2D6d2e2d2e2BFA3Jb31GNA3FIDe5d6e5DIFA3NGb31Gb2GNA4FIQBDd2e2d2DBQIFA4NGb2Gb35GNA6VF6VA6NGb42GJ2NA12NJ2Gb43Mb4G3J6G3b4Mb44GMb14MGb23" },
    survivor = { "20172bfce1674afff3f2dbfee7b58bfe30a095ff503834ff5f5259fc1f143020295c61ff271c30615db1a4ff936e63fea19590fd00006102271c30a72b3542ffb08870ffd9c7b2fe98c9b8ff463843fed69e7dff2c817dff5500550386433dff00550003bfd9c6ffc6543cff7f403cff000000002e9d93fffdf4dcfe24182dfb", "c24Nc14Nc45Nc4H3J6H3c4Nc43H2JOf2A8f2OJHc43HOA6PG6PA6JHc38JAfA3GMDRCe2C2e2CRDMGA3fOJc34HOfAfGMC5e8C5MGfAfOHc31OfAfGRC2e6C6e6C2RGfAfOc26NcHAfAGRC2e4CS2K3E2K3S2Ce4C2RGAfAHcNc23JfA2MC2e3CSKd14KSCe3C2MA2fJc23JfAGC2e3ZKd20KZe3C2GAfJc19HcJfAGeCeC2Kd24KC2eCeGAfJcHc15NcJfALCe3Sd28Se3CLAfJcNc13NcJfALCe2CKd30KCe2CLAfJcNc13HfAGCe2CKd32KCe2CGAfHc12NHA2Ge3CKd34KCe3GA2cNc9NcJfAC2e2Kd36Ke2C2AfJcHc9HfAMCe2KdEd12E10d12EdKe2CMAfHc8WcOAGCe2Sd12E2dVI8VdE2d12Se2CGAOcWc7Hf2RCeCEd11EdIAfA2f4Af2AIdEd11ECeCRf2Hc6NcOAGCe2Kd11EIAf3A8f3AIEd11Ke2CGAOcNc5Hf2RCeCd11EIf3AF10Af3IEd11CeCRf2Hc4NcJAGCe2Kd10EIf2AF14Af2IEd10Ke2CGAJcNc3HA2MCeCd12PfAF16AfPd12CeCMA2Hc2NcHfAC2eSd10EIf2F18f2IEd10SeC2AfHcNHcJAGCe2Kd10EIfAF18AfIEd10Ke2CGAJcHc2OAMCeCd12PfAF4A10F4AfPd12CeCMAOc3YA2DCeSd10E2AfA3f2A10f2A3fAE2d10SeCDA2Yc2HfARCeKd10E2Af2A4FG3L2G3FA4f2AE2d10KeCRAfHc2HATCe2Kd10E2f3ALQUD10UQLAf3E2d10Ke2CPAHc2JAGe2CKd12IA2LRD14RLA2Id12Ke3GAJc2JAGCeCKd12EPAQD16QAPEdEd10KCe2GAJc2JAGCeCEd13PfQD3G2QD4QG2D3QfPdEVdEd8ECeCGAJc2JAGCeCEd13PfQD2LA2FD4FA2LD2QfAEIfId9ECeCGAJc2JAGe2CEd13PfQD2LA2GD4GA2LD2QfPIf3IEd7ECe2GAJc2JAGe2CKd13PfQD3L2D6L2D3QfA2f4IEd6KCe2GAJc2HAPCe2Kd13PfQD16Qf8VEd5KeC2PAHc2HfARCeKd12EPALD16LAfAIfI2A2dEd4KeCRf2Hc2HA2DCeSd12EIALD16LAfVIAIdA2dEd4SC2DA2c4OAMCeCd12EIATD16TAIEIAIE4d5CeCMAOc2HcJAGCe2Kd11E2A2QRDLQD6QLDRLA2E2IAIE3d5Ke2CGAJcHNcHfAC2eSd12EIA2DUA2GQD2QGA2UDA2IE2IAIEd7SeC2AfHcNc2HA2MCeCd12EdPATULA3f2A3LUTAPd2EIAIEd7CeCMA2Hc3NcJAGCe2Kd12E2A3QDLGF2GLDQA3E2dEIAIEd6Ke2CGAJcNc4Hf2RCeCd13E2PA2GLQL4GA2PE2d2EIAIEd6CeCRf2Hc5NcOAGCe2Kd13E2IA10IE2d3EIAIEd5Ke2CGAOcNc6Hf2RCeCEd10E2I2PAfA6fAPI2E2dEIAIEd4ECeCRf2Hc7WcOAGe3Sd9EIPfA2fAF6AfA2fPIE2IAIEd4Se3GAOcWc8HfAMCe2KdEd6IfAfFXLB8LXFfAfIEdIVEdEdKe2CMAfHc9NcOfARCe2Kd5EIA2FLB14LFA2IE3dEdKe2CRAfJcNc9NHA2Ge3CKdEdEIfAXB18bAfIEdEdKCe3GA2HNc12HfAGCe2CKdEIfAFB20FAfIEdKCe2CGAfHc13NcJfALCe3KdPAFB22FAPdKe3CLAfJcNc13NcJfALCe2CMAfLB22LfAMCe2CLAfJcNc15HcJfAGeC2LAFB24FALC2eGAfJcHc19JfAGC2A2LB24LA2eCGAfJc21HcJfA2MLAaB24aALMA2fJcHc23HAfAGMUB24UMGAfAHc28JfA2GMQLF18LQMGA2fJc31HOfA2GMLG2fA10fG2LMGA2fOHc31Hc2HOfA2TGLM12LGTA2fOHc2Hc35HOA4fAG7TAfA4OHc42HJ2Of2A8f2OJ2Hc43Nc4H3J6H3c4Nc44HNc14NHc23" },
    infested = { "6a6469fda19f98fe1f1430209360b9ff271c3061191023efddd2ccfe372845ff492f61ffcec9b9fe00006102271c30a762358cffb38dc3ffc8aacaff847c7cfec1b6abfd55005503bec2b3ff0055000382817fff00000000783daffff6f4dbfefbfce3ff7c41b1ffebebd6fe251a2ffb1b1226fe170d24fe524853fc302638fe", "V24KV14KV45KV4C3E6C3V4KV43C2ELb2c8b2LECV43CLFc2dcfHe2A2e2Hfcdc2FECV38EFbc2fABQJaX2Y2X2aJQBefc2bLEV34CLbdbABaY4X8Y4aBAbdbLCV31LbcbAJY2X6a6X6Y2JAbcbLV26KVCFbcAJY2X3aGOND3Z2D3NOGaX3Y2JAdbFCVKV23EbcfBY2X3GNDW14DNGX3Y2BfcbEV23EbdeGYX3ODW4Z5W2Z5W4DOX3YGedbEV19CVEbdAXYX2GDW2Z3W14Z2W3DGX2YXAdbEVCV15KVEbcPYX3NZWZ2W20Z2WZNX3YPcbEVKV13KVEbdPYX2aDW2ZW24ZW2DaX2YPdbEVKV13CbdAYX2aDWZ2W26Z2WDaX2YAdbCV12KCFceX3aDWZW11Z8W11ZWDaX3ecFVKV9KVEbfGYXaDWZW10DZWM6WZDW10ZWDaXYGfbEVCV9CbcBYX2DWZW9ZWMIb2cd2cb2IMWZW9ZWDX2YBcbCV8RVLcAYX2OWZW8ZWMHcFcfIA2IfcFcHMZ2W8ZWOX2YAcLVRV7Cb2JYXGZWZW7ZWHcFfABGaX2aGBAfFcIWZW7ZWZGXYJb2CV6KVLdAYX2DWZW7ZMHcbAGY2X6Y2GAbcHWZW7ZWDX2YAdLVKV5Cb2JYXOWZW7ZWHcfBYXa10XYBfcHWZW7ZWGXYJb2CV4KVEceX3DWZW8HcHGYa2X10a2YGHcHW8ZWDX2YecEVKV3CFdBYXGW9ZIcfJYaX14aYJfcIZW9GXYBdFCV2KVCbfGYXNWZW6ZMbcBYaX16aYBcbMZW6ZWNXYGfbCVKCVEcAYXaDWZW6ZIFeXaX18aXeFIZW6ZWDaXYecEVCV2LdBYXGW10HcBYaXa5X6a5XaYBcHW10GXYBdLV3TFcQYXOWZW6ZMcHGXa2XY4a2X2a2Y4Xa2XGFbMZW6ZWOXYQcFTV2CbfJYXDWZW6DIFAYa2XaBA2BX6BA2BaXa2YAFIDW6ZWNXYJfbCV2CcIaX2DWZW6ZIFAYaXGedcdcAX3aAcd3eGXaYAFIZW6ZWDX2aHcCV2EceX2aDWZW6ZIFBYaXAdb4dBX2Bdb4dAXaYBFIZW6ZWDaX2ecEV2EceYXaDWZW6ZIFBYXaHb5dAX2Adb4cHaXYBFIZW6ZWDaX2ecEV2EcAYXaZW8ZIFBYXaIcb4dAX2Adb4cIaXYBFIZW8ZaXYAcEV2EcAYXaZW8ZIFAYaXAdfb3dBX2Bdb3fdAXaYAFIZW8ZaXYAcEV2EceX2aDWZW6DMcIa2XJfdc2FeaXYaeFc2dfJXa2IcMZW6ZWDaX2ecEV2EceX2aDWZW6ZWb2JXaXJAe2AGYUBYGAe2AJXaXJb2WZW6ZWDaX2ecEV2CcHaX2DWZW7ZHFPYa2XYa2Y2Bd2BY2a2YXa2YPFHZW7ZWDXYGHcCV2CbfJYXNWZW7ZMcfGXa3XaXGfb2fGXaXa3XGfcMZW7ZWNXYJb2CV2CFcQYXOWZW8ZHFAXa2Xa2XAFb2FAXa2Xa2XAFHZW8ZWOXYQdFV4LdBYXGW10ZMbdBYa2Y3BfI2FBY3a2YPdbMZW10GXYBdLV2CVEceYXaDWZW8DIc2BYXB4A4B4XYBcbIDW8ZWDaXYecEVCKVCbfGYXNWZW9ZIcdA2dF10dA2dcIZW9ZWNXYGfbCVKV2CFdBYXGW12ZIbcdfA10fdcbIZW12GXYBdFCV3KVEceYX2DWZW10DMbcBY10BcbMDW10ZWDX2YecEVKV4Cb2JYXGWZW11ZHcBXaX2a2X2aXBcHW12ZWGXYJb2CV5KVLdAYX2DWZW11HcBYaB2X2B2aYBcHW11ZWDX2YAdLVKV6Cb2JYXGZWZW10HcBYJdHX2HdJYBcHW10ZWZGXYJb2CV7RVLceX3OWZW10HcBYSdHa2HdSYBcHW10ZWOX3ecLVRV8CbdBYX2DWZW9HcBYSdHa2HdSYBcHW9ZWDXaYBdbCV9KVLbfJYXaDWZW8HcBYJdHY2HdJYBcHW8ZWDaXYJfbEVKV9KCFceX3aDWZW6ZIFAB2cfB2fcB2eFIZW6ZWDaX3ecFCKV12CbdAYX2aDWZ2W4ZWbFc2b2c2b2c2FbWZW4Z2WDaX2YAdbCV13KVEbdPYX2aDW2ZW4ZWIH10IWZW4ZW2DaX2YPdbEVKV13KVEbcPYX3OZWZ2W3ZDZW8ZDZW3Z2WZOX3YPcbEVKV15CVEbdAXYaXGDW2Z3W14Z3W2DGXaYXAdbEVCV19EbdeGYX3GDW4Z5W2Z5W4DGX3YGedbEV21CVEbcfBY2X3GNDW14DNGX3Y2BfcbEVCV23CFbcAJY2X3aGND4Z2D4NGaX3Y2JAcbFCV28EbcbAJY3X5a6X5Y3JAbcbEV31CLbdbABGY4X8Y4GBAbdbLCV31CV2CLbcdfABQJaX2Y2X2aJQBAfdcbLCV2CV35CLFbcdcfHe2A2e2HfcdcbFLCV42CE2Lb2c8b2LE2CV43KV4C3E6C3V4KV44CKV14KCV23" },
    supplies = { "d8a969ff594f59fc180f26f41f143020f2e3cefe271c3061483638ff8a5f36ffdeceb4fe00006102271c30a7d4b397fe94775dfea19691fdd43636ffdd4c4cff3e3442ff6e4c34ff4c3846ff55005503f8c171ff00550003bb915eff00000000af7839ffe4b16afffefae6ff1b1229fefdf3dbfe23192efab28856ff362732fe", "X24JX14JX45JX4D3F6D3X4JX43D2FKd2b8d2KFDX43DKCb2CbfQB6QfbCb2CFDX38FCdb2fBNLIEc2a2c2EILNBfb2dKFX34DKdCdBNEa4c8a4ENBdCdKDX31KdbdBIa2c2a3cE6ca3c2a2IBdbdKX26JXDCdbBIa2ca2cI2A2e2Y2e2A2I2ca2ca2IBCdCDXJX23FdbfNa2cacIAeY14eLIcaca2NfbdFX23FdCBEacacIAY20AIcacaEBCdFX19DXFdCBcacaIAY24AIacacBCdFXDX15JXFdbMac3LY28Lc3aMbdFXJX13JXFdCMacaEAY30AEacaMCdFXJX13DdCBacaEeY32eEacaBCdDX12JDCbBc2aEeY34eEac2BbCXJX9JXFdfEacEAY36Ac2aEfdFXDX9DdbNaEaAY38AaEaNbdDX8TXKbBacaLY40LacaBbKXTX7Dd2Ia2EY42Ea2Id2DX6JXKCBacaAY42AacaBCKXJX5Dd2Ia2IY18H8Y18Ia2Id2DX4JXFbBc3AY17RdC6dRY17Aac2BbFXJX3DC2Na2IY17Hd2B6d2HY17Ia2NC2DX2JXDdfEcaLY17HCBa6BCHY17LacEfdDXJDXFbBac2eY6HRGf9CBa6BCf9GRHY6ec2aBbFXDX2KCNa2IY7GCb11Ba2E2a2Bb11CGY7Ia2NCKX3VCbLa2LY6HbfMe8MCBaEP2EaBCMe8MfbHY6La2LbCVX2DdfIa2AY6HbGZ8UeCBELO2LEBCeUZ8GbHY6Aa2IfdDX2DbSEacAY6HbGA8ZMCSPO4PSCMZA8GbHY6AcaEQbDX2FbBc2EeY6HbGA8ZMCSPO4PSCMZA8GbHY6eEc2BbFX2FbBc2EeY6HbGZ8UeCBELO2LEBCeUZ8GbHY6eEc2BbFX2FbBacEMY6Hbfe9MCBaEP2EaBCMe9fbHY7EcaBbFX2FbBacEMY6Rbdb11Ba6Bb11dbRY6MEcaBbFX2FbBc2EeY6HbfG9fCBa6BCfG9fbHY6eEc2BbFX2FbBc2EeY6HbGA8ZMCBa6BCMZA8GbHY6eEc2BbFX2DbQEacAY6HbGAZ8Ad2B6d2AZ8AGbHY6AcaEQbDX2DdfIa2AY6HbGAZA5ZAZMbC6bMZAZA5ZAGbHY6Aa2Id2DX2DCbLa2LY6HbGAZAZ8We6WZ8AZAGbHY6La2LC2X4KCNa2IY6HbGAZAZ7AZ8AZ7AZAGbHY6Ia2NCKX2DXFbBac2eY5HbGAZAZ8A8Z8AZAGbHY5ec2aBbFXDJXDdfEcaLY5HbGAZAZ24AZAGbHY5LacEfdDXJX2DC2Na2IY5HbGAZAZ24AZAGbHY5Ia2NC2DX3JXFbBacaAY4HbGAZAZ24AZAGbHY4AacaBbFXJX4Dd2Ia2IY4HbGAZAZ24AZAGbHY4Ia2Id2DX5JXKCBacaAY3HbGAZAZ24AZAGbHY3AacaBCKXJX6Dd2Ia2EY3HbGAZAZ24AZAGbHY3Ea2Id2DX7TXKbBc2aLY2HbGA30GbHY2Lac2BbKXTX8DdCNacaAYHbGZ30GbHYAacaNCdDX9JXKdfIacEAHbfe30fbHAEcaIfdFXJX9JDCbBc2aEefbd30bfeEc3BbCDJX12DdCBacaEeGf30GeEacaBCdDX13JXFdCMacacAHY28HAcacaMCdFXJX13JXFdbMac2aIY28Iac2aMbdFXJX15DXFdCBcaEaEAY24AEaEacBCdFXDX19FdCBEaca2IAY20AIa2caEBCdFX21DXFdbfNa2ca2IAeY14eAIa2ca2NfbdFXDX23DCdbBIa2ca2cILA2e2Y2e2A2LIca2ca2IBbdCDX28FdbdBIa2c2a2c2E6c2a2c2a2IBdbdFX31DKdCdBNEa5c6a5ENBdCdKDX31DX2DKdbCfBNLIEc2a2c2EILNBfCbdKDX2DX35DKCdbCbfQB6QfbCbdCKDX42DF2Kd2b8d2KF2DX43JX4D3F6D3X4JX44DJX14JDX23" },
}
end

parts["quests/voice"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Lucia speaks when you play Lucia, and Jason when you play Jason. These are short reactions out of the player's own copy of
-- the game, asked for by their kind, such as a greeting or a curse. No recording is in here, and they cannot say our lines.
--
-- Whoever has something to react to calls `Voice.say("shock")`. What each moment asks for is in MOMENTS, and which part of a
-- quest is which moment is in STEPS. The game is asked first whether this voice has such a line. If not, the next one in the
-- list is tried, and in the end nothing is said.

local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Notices = require("@/core/joined_base")("ui/notices")
local Settings = require("@/core/joined_base")("core/settings")

local TAB = "Your voice"
local MODELS = {
    Lucia = { "player_story000_00", "gto_skin_rot_bright_lucia" },
    Jason = { "player_story000_01", "gto_skin_rot_bright_jason" },
}
local EVERY = { Rarely = 30.0, Normal = 12.0, Often = 5.0 } -- seconds between two reactions, at least
local PAIN_EVERY = 15.0
local TAUNT_EVERY = 60.0
local STREAK, STREAK_IN = 4, 8.0 -- so many kills in so many seconds
local TOO_LATE = 3.0 -- seconds after which a reaction does not fit any more
local MOST_NOTES = 80 -- lines in the log
local MOST_FAILS = 6 -- in a row, then it stays quiet until the mod is loaded again

-- The game's kinds of lines. Heard in the game: neither of them has GENERIC_GREET,
-- GREET_MALE, GREET_FEMALE, YOU_AGAIN, GOODBYE_START, GOODBYE_RESPONSE, GET_LOST or INSULT_RESPONSE. A number is one of its sounds of pain and effort instead, which have no words.
local GRUNT, GAG, HURT, HIT, STRUGGLE, GROAN, WINDED = 1, 2, 3, 4, 8, 7, 9
local MOMENTS: { [string]: any } = {
    confused = { "VOCAL_FX_CONFUSED", "GENERIC_SHOCKED" },
    greet = { "GREET_FRIENDLY", "GENERIC_AGREE" },
    again = { "VOCAL_FX_CONFUSED", "GENERIC_SHOCKED" },
    bye = { "GENERIC_AGREE", "THANKS_FRIENDLY" },
    thanks = { "THANKS_FRIENDLY", "THANKS_COMPLIMENT" },
    shock = { "GENERIC_SHOCKED_HIGH", "GENERIC_SHOCKED" },
    annoyed = { "VOCAL_FX_ANNOYED", "WHATEVER" },
    angry = { "GENERIC_CURSE_HIGH", "VOCAL_FX_ANNOYED" },
    relief = { "GENERIC_EXCITED", "GENERIC_IMPRESSED" },
    sorry = { "VOCAL_FX_SYMPATHIZE", "GENERIC_SHOCKED" },
    taunt = {
        Lucia = { "VOCAL_FX_MOCK", "WHATEVER" },
        Jason = { "GENERIC_CURSE_HIGH", "VOCAL_FX_MOCK" },
    },
    effort = { GRUNT },
    gag = { GAG },
    grabbed = { STRUGGLE, HURT, GRUNT, HIT }, -- of sounds any one is picked, but not the last one again
    hungry = { GROAN },
    winded = { WINDED },
}

-- The name of the mission as in its file, and its part. "wake" is where it starts, confused unless it says otherwise.
local STEPS: { [string]: { [string]: string } } = {
    ["One night"] = { six = "relief" },
    ["Last seat"] = { Dot = "greet" },
    ["Second opinion"] = { door = "greet", ["he comes too"] = "thanks", ["no notice"] = "annoyed" },
    ["Who coughed first?"] = { cough = "confused", Dot = "greet" },
    ["Ground zero"] = { ["your face"] = "shock", Dale = "shock", ["he sits"] = "relief" },
    ["Day one"] = { Karen = "greet", free = "thanks", six = "shock" },
    ["The first cough"] = { wake = "again", yesterday = "again", ["eleven days"] = "confused", ["Dale turns"] = "shock" },
    ["The delivery"] = { ["no use"] = "annoyed", ["a new minute"] = "confused", sirens = "shock" },
    ["The factory"] = { ["thank you"] = "thanks", handle = "effort" },
    ["The perfect day"] = { six = "relief" },
    ["Last gasp"] = { cough = "gag", ["first bite"] = "hungry", sorry = "shock", garage = "winded" },
    ["Stay inside"] = { bridge = "winded" },
    ["Fresh air fanatics"] = { ["hide 1"] = "shock" },
    ["One dose"] = { doctor = "greet", cure = "relief", bite = "effort" },
}

Settings.switch({ tab = TAB, key = "voice_on", label = "Lucia and Jason speak", help = "Short reactions in their own voices, from your own game.", default = true })
Settings.choice({ tab = TAB, key = "voice_every", label = "How often", help = "Rarely: 30 seconds between two at least. Normal: 12. Often: 5.", default = "Normal", options = { "Rarely", "Normal", "Often" } })
Settings.switch({ tab = TAB, key = "voice_pain", label = "Pain and effort", help = "Also sounds without words, as when one grabs you.", default = true })
Settings.switch({ tab = TAB, key = "voice_modes", label = "In the other modes too", help = "Off: only in the quests.", default = true })

local ALL = { "greet", "again", "bye", "thanks", "relief", "confused", "shock", "sorry", "annoyed", "angry", "taunt", "effort", "gag", "grabbed", "hungry", "winded" }
Settings.choice({ tab = TAB, key = "voice_pick", label = "Moment to try", help = "What the row below says out loud.", default = ALL[1], options = ALL })

local cfg = Settings.values
local Voice = { quest = false } -- whether a quest of ours goes on
local last_at, last_pain, last_taunt = -math.huge, -math.huge, -math.huge
local waiting: { moment: string, at: number, soon: boolean }? = nil
local kills: { number } = {}
local notes, fails = 0, 0
local last_sound = -1
local wrong = false -- the game did not take it
local tour: { n: number, next: number, began: number }? = nil -- all of them, one by one

function Voice.trying(): boolean
    return tour ~= nil
end

local function note(text: string)
    notes += 1
    if notes <= MOST_NOTES then
        Host.log("voice: " .. text)
    end
end

-- The game's way to make a number of a name. For the kinds of lines it leaves out the end of the sum.
local function u32(n: number): number
    return n % 4294967296
end

function Voice.kind_number(name: string): number
    local h = 0
    for i = 1, #name do
        h = u32(h + string.byte(string.lower(string.sub(name, i, i))))
        h = u32(h + bit32.lshift(h, 10))
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    return h
end

function Voice.number(name: string): number
    local h = Voice.kind_number(name)
    h = u32(h + bit32.lshift(h, 3))
    h = bit32.bxor(h, bit32.rshift(h, 11))
    return u32(h + bit32.lshift(h, 15))
end

-- What the game wants to know about a line.
local SIZE = 0x60
function Voice.request(kind: string, who: string): buffer
    local b = buffer.create(SIZE)
    buffer.writeu32(b, 0x10, Voice.kind_number(kind))
    buffer.writeu32(b, 0x14, if MODELS[who] ~= nil then Voice.number(who) else 0) -- 0: whatever voice they have
    buffer.writei32(b, 0x18, -1) -- any of its recordings
    buffer.writeu32(b, 0x1C, Voice.number("SPEECH_PARAMS_FORCE"))
    buffer.writeu32(b, 0x24, 4)
    buffer.writeu32(b, 0x28, 2)
    buffer.writeu8(b, 0x40, 2)
    buffer.writeu8(b, 0x44, 1)
    buffer.writeu8(b, 0x46, 1)
    return b
end

local function you(): string?
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    return if player ~= nil and Game.exists(player) and not Game.dead(player) then player else nil
end

function Voice.who(player: string): string
    local model = tostring(Game.call("ENTITY::GET_ENTITY_MODEL", "h->u64", player))
    for name, models in MODELS do
        for _, of in models do
            if model == tostring(Host.model_hash(of)) then
                return name
            end
        end
    end
    return "somebody"
end

-- Nil when it cannot be asked.
local function has(player: string, kind: string): boolean?
    if not Host.has_native("AUDIO::DOES_CONTEXT_EXIST_FOR_THIS_PED") then
        return nil
    end
    return Game.call("AUDIO::DOES_CONTEXT_EXIST_FOR_THIS_PED", "h,u32,b->b", player, Voice.kind_number(kind), false) == true
        or Game.call("AUDIO::DOES_CONTEXT_EXIST_FOR_THIS_PED", "h,u32,b->b", player, Voice.number(kind), false) == true
end

local function speaking(player: string): boolean
    return Host.has_native("AUDIO::IS_ANY_SPEECH_PLAYING") and Game.call("AUDIO::IS_ANY_SPEECH_PLAYING", "h->b", player) == true
end

local function kinds_of(moment: string, who: string): { any }
    local m = MOMENTS[moment]
    if m == nil then
        return {}
    end
    return if m[1] ~= nil then m else m[who] or m.Lucia
end

local function wordless(moment: string): boolean
    return type(kinds_of(moment, "Lucia")[1]) == "number"
end

-- Asks for it now. Returns what was asked for, or nil and why not.
local function speak(player: string, moment: string): (string?, string?)
    local who = Voice.who(player)
    local why = "no line for that"
    local kinds = kinds_of(moment, who)
    if #kinds > 1 and type(kinds[1]) == "number" then
        kinds = table.clone(kinds)
        local last = table.find(kinds, last_sound)
        if last ~= nil then
            table.remove(kinds, last)
        end
        kinds = { kinds[math.random(#kinds)] }
    end
    for _, kind in kinds do
        if type(kind) == "number" then
            last_sound = kind
            if Host.has_native("AUDIO::PLAY_PAIN") then
                Game.call("AUDIO::PLAY_PAIN", "h,i32,f32,b->", player, kind, 100.0, false)
                note(string.format("%s, %s: sound %d", who, moment, kind))
                return "sound " .. kind, nil
            end
            why = "this VISE cannot do that"
        elseif not Host.has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
            why = "this VISE cannot do that"
        elseif has(player, kind) ~= false then
            if Game.call("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", player, Voice.request(kind, who)) == true then
                fails = 0
                note(string.format("%s, %s: %s", who, moment, kind))
                return kind, nil
            end
            fails += 1
            why = "the game did not say it"
            note(string.format("%s, %s: %s was not taken", who, moment, kind))
        else
            note(string.format("%s has no %s", who, kind))
        end
    end
    if fails >= MOST_FAILS and not wrong then
        wrong = true
        Host.log("voice: the game takes none of it, so it stays quiet now")
    end
    return nil, why
end

-- For anybody. It is said in the next moment that is free, or not at all.
-- With `soon` it needs only half the rest since the last one, for what belongs to a mission.
function Voice.say(moment: string, after: number?, soon: boolean?)
    if cfg.voice_on and not wrong and not Voice.trying() and (Voice.quest or cfg.voice_modes) and (cfg.voice_pain or not wordless(moment)) then
        waiting = { moment = moment, at = Game.now + (after or 0.0), soon = soon == true }
    end
end

function Voice.step(mission: string, step: string, after: number?)
    local moment = if STEPS[mission] ~= nil then STEPS[mission][step] else nil
    if moment == nil and step == "wake" then
        moment = "confused"
    end
    if moment ~= nil then
        Voice.say(moment, after or 0.4, true)
    end
end

local function rest(moment: string): number
    return if moment == "grabbed" then PAIN_EVERY else EVERY[cfg.voice_every] or EVERY.Normal
end

Events.on("tick", function()
    local w = waiting
    if w == nil or Game.now < w.at then
        return
    end
    if Game.now > w.at + TOO_LATE or not cfg.voice_on then
        waiting = nil
        return
    end
    local pain = wordless(w.moment)
    if Game.now - (if pain then last_pain else last_at) < rest(w.moment) * (if w.soon then 0.5 else 1) then
        waiting = nil
        return
    end
    local player = you()
    if player == nil or Game.screen_hidden() or speaking(player) then
        return
    end
    waiting = nil
    if pain then
        last_pain = Game.now
    else
        last_at = Game.now
    end
    speak(player, w.moment)
end)

-- What happens in every mode -----------------------------------------------------------------------

Events.on("grabbed", function(_, target)
    if target ~= nil and cfg.voice_on and target == you() then
        Voice.say("grabbed")
    end
end)

local function taunt()
    if Game.now - last_taunt >= TAUNT_EVERY then
        last_taunt = Game.now
        Voice.say("taunt", 0.5)
    end
end

Events.on("killed", function()
    if not cfg.voice_on then
        return
    end
    table.insert(kills, Game.now)
    if #kills > STREAK then
        table.remove(kills, 1)
    end
    if #kills == STREAK and Game.now - kills[1] <= STREAK_IN then
        table.clear(kills)
        taunt()
    end
end)
Events.on("round", function(round)
    if type(round) == "number" and round > 1 then
        taunt()
    end
end)
Events.on("growing", function()
    Voice.say("shock", 0.6)
end)
Events.on("companion_down", function()
    Voice.say("shock", 0.3)
end)

-- To try them out ----------------------------------------------------------------------------------

Settings.action({ tab = TAB, key = "voice_try", label = "Say it now", help = "Lets the one you play say the moment above. It also works with the switch off.", closes = true, run = function()
    local player = you()
    if player == nil then
        return
    end
    local what, why = speak(player, cfg.voice_pick)
    Notices.say(if what ~= nil then string.format("%s: %s", Voice.who(player), string.lower(string.gsub(what, "_", " "))) else "Nothing said: " .. tostring(why))
end })
-- One after another, each with its number and name on the screen, so that somebody can write down which ones they like.
local TOUR: { any } = {
    "GREET_FRIENDLY", "THANKS_FRIENDLY", "THANKS_COMPLIMENT", "GENERIC_AGREE", "GENERIC_EXCITED", "GENERIC_IMPRESSED",
    "GENERIC_SHOCKED", "GENERIC_SHOCKED_HIGH", "VOCAL_FX_CONFUSED", "VOCAL_FX_SYMPATHIZE",
    "WHATEVER", "GENERIC_CURSE_HIGH", "VOCAL_FX_MOCK", "VOCAL_FX_ANNOYED",
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
}
local TOUR_EVERY, TOUR_LONGEST, TOUR_SKIP = 5.0, 12.0, 1.5 -- seconds: for one, at most while it is still heard, and for one that is not there
Settings.action({ tab = TAB, key = "voice_tour", label = "All of them, one by one", help = "About two and a half minutes. Its number and name are on the screen and in vise.log. Pick it again to stop.", closes = true, run = function()
    if tour ~= nil then
        tour = nil
        Notices.say("Stopped")
        return
    end
    tour = { n = 0, next = Game.now + 2.0, began = Game.now }
    Notices.say(string.format("%d of them, one by one. Stand still and listen", #TOUR))
end })

Events.on("tick", function()
    local t = tour
    if t == nil or Game.now < t.next then
        return
    end
    local player = you()
    if player == nil then
        tour = nil
        return
    elseif t.n > 0 and Game.now - t.began < TOUR_LONGEST and speaking(player) then
        return
    end
    t.n += 1
    t.began, t.next = Game.now, Game.now + TOUR_EVERY
    local kind = TOUR[t.n]
    if kind == nil then
        tour = nil
        Notices.say("That was all of them")
        return
    end
    local who = Voice.who(player)
    local name, answer = tostring(kind), "asked for"
    if type(kind) == "number" then
        name = "sound without words " .. kind
        if Host.has_native("AUDIO::PLAY_PAIN") then
            Host.log(string.format("voice: %d, %s", t.n, name)) -- before it, in case that is the last thing it does
            Game.call("AUDIO::PLAY_PAIN", "h,i32,f32,b->", player, kind, 100.0, false)
        else
            answer = "this VISE cannot do that"
        end
    elseif not Host.has_native("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE") then
        answer = "this VISE cannot do that"
    elseif has(player, kind) == false then
        answer = who .. " does not have it"
        t.next = Game.now + TOUR_SKIP
    else
        Host.log(string.format("voice: %d, %s", t.n, name))
        if Game.call("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", player, Voice.request(kind, who)) ~= true then
            answer = "the game did not say it"
        end
    end
    Notices.say(string.format("%d of %d, %s: %s%s", t.n, #TOUR, who, string.lower((string.gsub(name, "_", " "))), if answer == "asked for" then "" else " (" .. answer .. ")"))
end)

Settings.action({ tab = TAB, key = "voice_list", label = "Which lines are there", help = "Asks the game which of ours the one you play has. The answer is in vise.log.", closes = true, run = function()
    local player = you()
    if player == nil then
        return
    end
    local who = Voice.who(player)
    local seen: { [string]: boolean } = {}
    local there, missing = {}, {}
    for _, moment in ALL do
        for _, kind in kinds_of(moment, who) do
            if type(kind) == "string" and not seen[kind] then
                seen[kind] = true
                local answer = has(player, kind)
                if answer == nil then
                    Notices.say("This VISE cannot do that")
                    return
                end
                table.insert(if answer then there else missing, kind)
            end
        end
    end
    Host.log(string.format("voice: %s has %d: %s", who, #there, table.concat(there, ", ")))
    Host.log(string.format("voice: %s does not have %d: %s", who, #missing, table.concat(missing, ", ")))
    Notices.say(string.format("%s has %d of %d kinds of lines", who, #there, #there + #missing))
end })

return Voice
end

parts["quests/other_side"] = function()
return require("@/core/joined_missions")("quests/other_side")
end

parts["core/moves"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What the players of a co-op game do besides walking: the weapon in their hands, aiming, shooting, blows, jumps and ducking.
-- Channel 12, up to 10 times a second when something is new:
--   "<weapon> <marks> <shots> <blows> <jumps> <x> <y> <z> <ammo>", the marks are 1: aims, 2: ducks, 4: reloads, 8: tackles or wrestles somebody, 16: runs, 32: sprints, 64: climbs. The numbers only ever count up to
--   999, so a lost one doesn't matter. Then what they aim at, in centimetres. Ammo: -1 for a weapon without.
-- Their body here does the same, but does no harm with it: what a friend hits is told by their own game.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Zombies = require("@/core/zombies")

local CHANNEL = 12
local SAYS_EVERY = 0.1
local UNARMED = 0xA2719263
local FULL_AUTO = 0xC6EE6B4C -- a firing pattern of the game
local AIMS, DUCKS, RELOADS, GRIPS, RUNS, SPRINTS, CLIMBS = 1, 2, 4, 8, 16, 32, 64
local CLIMB_MOST = 4.0 -- seconds
local AIMS_AT = 60.0 -- metres ahead
local SHOT_EVERY, BLOW_EVERY = 0.09, 0.35 -- seconds between two that count
local BLOW_LASTS = 1.2 -- one that goes on for so long is the next one
local AIMS_ON, GUN_UP = 0.8, 1.5 -- seconds; a body takes that long to raise a gun, so it is never sooner told to stop
local Aim = require("@/core/joined_missions")("core/aim")
local FRESH = 1.0 -- seconds in which a new body is left alone: it may not have all its parts yet
local JUMP_TAKES, BLOW_TAKES, BLOW_REACHES = 0.8, 1.1, 3.0
local WEAPON_AGAIN = 2.0
local LOADS_FOR = 2.5
local COUNTS_EVERY = 0.5
local TELLS_EVERY = 30.0

type Doing = { weapon: number, marks: number, shots: number, blows: number, jumps: number, x: number, y: number, z: number, at: number, ammo: number }
type Shown = { ped: string, weapon: number, armed_at: number, ducks: boolean, shots: number, blows: number, jumps: number, busy_until: number, aimed_until: number, order: any, born: number, aimed: boolean, left: number, fired: boolean, count: { [string]: number }, next_tell: number, loads: boolean?, loads_until: number? }

local Moves = { on = false, echo = false, reloads = true, gaits = true, own_gun = true }
-- How a blow, a tackle and a throw look: core/shared_city. True: the body is doing it.
Moves.strike, Moves.grip, Moves.throw = nil :: any, nil :: any, nil :: any
Moves.of = {} :: { [number]: Doing } -- by slot
local shown: { [number]: Shown } = {}

-- You, for the others --------------------------------------------------------------------------------

local shots, blows, jumps = 0, 0, 0
local next_shot, next_blow, next_say = 0.0, 0.0, 0.0
local in_air, climbs, swings, swung_at = false, false, false, 0.0
local ammo, next_count, counted = -1, 0.0, 0

-- What is left for the weapon in your hands.
local function count_ammo(player: string, weapon: any)
    if Game.now < next_count and weapon == counted then
        return
    end
    next_count, counted, ammo = Game.now + COUNTS_EVERY, weapon, -1
    if type(weapon) == "number" and weapon ~= UNARMED and Game.call("WEAPON::IS_WEAPON_MELEE_WEAPON", "u32->b", weapon) ~= true then
        local kind = Game.call("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", player, weapon)
        local left = if type(kind) == "number" and kind ~= 0 then Game.call("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", player, kind) else nil
        ammo = if type(left) == "number" then math.clamp(left, 0, 9999) else -1
    end
end

local function whole(value: number): number
    return math.floor(value + 0.5)
end
local function one_more(count: number): number
    return (count + 1) % 1000
end

local function look_at_you(player: string)
    local rides = Game.in_vehicle(player)
    if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true and not rides and Game.now >= next_shot then
        shots, next_shot = one_more(shots), Game.now + SHOT_EVERY
    end
    -- -1 is any blow, 0 is none: that way none was ever told. Found by LuzLink (MIT, notice in core/car_looks).
    local now = not rides and Game.call("PED::IS_PED_PERFORMING_MELEE_ACTION", "h,i32,u32->b", player, -1, 0) == true
    if now and Game.now >= next_blow and (not swings or Game.now - swung_at >= BLOW_LASTS) then
        blows, next_blow, swung_at = one_more(blows), Game.now + BLOW_EVERY, Game.now
    end
    swings = now
    local up = not rides and (Game.call("PED::IS_PED_CLIMBING", "h->b", player) == true or Game.call("PED::IS_PED_VAULTING", "h->b", player) == true)
    local air = not rides and not up and Game.call("PED::IS_PED_JUMPING", "h->b", player) == true
    if air and not in_air and not climbs then
        jumps, next_say = one_more(jumps), 0.0 -- these are told at once
    elseif up ~= climbs then
        next_say = 0.0
    end
    in_air, climbs = air, up
    if Game.now < next_say then
        return
    end
    next_say = Game.now + SAYS_EVERY
    local weapon = if rides then nil else Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player)
    local marks, tx, ty, tz = 0, 0, 0, 0
    if not rides and not Game.dead(player) then
        if Game.call("PED::_IS_PED_AIMING", "h->b", player) == true or Game.now < next_shot + AIMS_ON then
            local x, y, z, fx, fy, fz = Game.line_of_sight()
            if x ~= nil then
                marks += AIMS
                tx, ty, tz = x + fx * AIMS_AT, y + fy * AIMS_AT, z + fz * AIMS_AT
            end
        end
        local ducks = Game.call("PED::IS_PED_DUCKING", "h->i32", player)
        if type(ducks) == "number" and ducks ~= 0 then
            marks += DUCKS
        end
        if Game.call("PED::IS_PED_RELOADING", "h->b", player) == true then
            marks += RELOADS
        end
        if Game.call("PED::GET_PED_IS_GRAPPLING", "h->b", player) == true then
            marks += GRIPS
        end
        if climbs then
            marks += CLIMBS
        elseif Game.call("TASK::IS_PED_SPRINTING", "h->b", player) == true then
            marks += SPRINTS
        elseif Game.call("TASK::IS_PED_RUNNING", "h->b", player) == true then
            marks += RUNS
        end
    end
    count_ammo(player, weapon)
    local text = string.format("%x %d %d %d %d %d %d %d %d", if type(weapon) == "number" then weapon else UNARMED, marks, shots, blows, jumps, whole(tx * 100), whole(ty * 100), whole(tz * 100), ammo)
    Coop.share(CHANNEL, text)
    if Moves.echo then -- the pretend friend, so that you can see it alone
        for slot in Coop.friends do
            Moves.hear(slot, text)
        end
    end
end

-- Them ------------------------------------------------------------------------------------------------

function Moves.hear(slot: number, text: string)
    local weapon, rest = string.match(text, "^(%x+) ([%d%- ]+)$")
    local v = {}
    for word in string.gmatch(rest or "", "%-?%d+") do
        table.insert(v, tonumber(word) :: number)
    end
    if weapon == nil or #weapon > 8 or (#v ~= 7 and #v ~= 8) then
        return
    end
    Moves.of[slot] = { weapon = tonumber(weapon, 16) :: number, marks = v[1], shots = v[2], blows = v[3], jumps = v[4], x = v[5] / 100, y = v[6] / 100, z = v[7] / 100, at = Game.now, ammo = v[8] or -1 }
end

local function new(ped: string, doing: Doing): Shown
    -- Nothing it does hurts anybody. Their own game says what they hit.
    Game.call("PED::_SET_TOTAL_PED_DAMAGE_MODIFIER", "h,f32->", ped, 0.0)
    Game.call("PED::SET_PED_TO_PLAYER_WEAPON_DAMAGE_MODIFIER", "h,f32->", ped, 0.0)
    return {
        ped = ped, weapon = UNARMED, armed_at = -math.huge, ducks = false, shots = doing.shots, blows = doing.blows, jumps = doing.jumps, busy_until = 0, aimed_until = 0, order = nil, born = Game.now,
        aimed = false, left = 0, fired = false, count = { shots = 0, fired = 0, blows = 0, hit = 0, jumps = 0 }, next_tell = Game.now + TELLS_EVERY,
    }
end

-- What they launch or throw would fly here a second time and do harm. Its explosion is told by core/blasts.
local FLIES = {}
for _, weapon in { 0x9C7767FE, 0x7115D13A, 0x1FEF3CBD, 0x5DDF8E20, 0x9A605B86, 0x82ACE2D4, 0xC24E18BF, 0x517AB3F0, 0x25EAE03C, 0x665A20B5, 0x300AEA9F, 0xC35C9BF1, 0x48281305, 0xB77A8708, 0x9BFBEA47 } do
    FLIES[weapon] = true
end

-- How its gun fires. First its own, which shows the flash and the kick: the ways that the game may know are tried one after another,
-- and the one after which it was seen to shoot stays. If none does it, bullets of ours from its hand, with a light. They are seen and
-- heard, and hurt nobody.
local TRIES = 3 -- shots of one way that nothing came of
local WAITS_FOR_AIM = 0.4 -- seconds that a shot may wait for the gun to come up
local FLASH_FOR = 0.06
local TRIGGER = "PED::_SHOOT_TRIGGER_AT_COORDS"
local WAYS: { { name: string, fire: (string, Doing) -> any } } = {
    { name = "trigger", fire = function(ped, d)
        return Game.call(TRIGGER, "h,v3,b,f32,i32,f32->h", ped, d.x, d.y, d.z, true, 0.0, 0, 0.0)
    end },
    { name = "trigger, more", fire = function(ped, d)
        return Game.call(TRIGGER, "h,v3,b,f32,i32,f32->h", ped, d.x, d.y, d.z, true, 1.0, 1, 1.0)
    end },
    { name = "order", fire = function(ped, d)
        return Game.call("TASK::_TASK_FORCE_SHOOT_AT_COORD_WHILE_AIMING", "h,v3,i32,u32,b->", ped, d.x, d.y, d.z, 150, FULL_AUTO, false)
    end },
}
local told_way = false
local way, quiet = 1, 0 -- the same for all friends, so that the next one doesn't lose its first shots again
function Moves.ways_again()
    way, quiet, told_way = 1, 0, false
end
local flashes: { { x: number, y: number, z: number, till: number } } = {}

local function own_bullet(s: any, slot: number, doing: Doing)
    local x, y, z = Game.position(s.ped)
    if x == nil or not Host.has_native("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS") then
        return
    end
    z += 0.6
    if s.hand == nil then
        s.hand = Game.call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,i32->i32", s.ped, Host.signed_hash("SKEL_R_Hand")) or -1
    end
    if s.hand >= 0 then
        local hx, hy, hz = Game.call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", s.ped, s.hand)
        if type(hx) == "number" and Game.distance(hx, hy, hz, x, y, z) < 1.5 then
            x, y, z = hx, hy, hz + 0.05
        end
    end
    local dx, dy, dz = doing.x - x, doing.y - y, doing.z - z
    local far = math.sqrt(dx * dx + dy * dy + dz * dz)
    if far < 2 then
        return
    end
    if s.count.own == nil then
        Host.step("step: bullets of our own for slot " .. slot)
    end
    s.count.own = (s.count.own or 0) + 1
    x, y, z = x + dx / far * 0.6, y + dy / far * 0.6, z + dz / far * 0.6
    table.insert(flashes, { x = x, y = y, z = z, till = Game.now + FLASH_FOR })
    Game.call("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b->", x, y, z, doing.x, doing.y, doing.z, 0, true, s.weapon, s.ped, true, -1.0, false)
end

local function draw_flashes()
    for i = #flashes, 1, -1 do
        local f = flashes[i]
        if Game.now > f.till then
            table.remove(flashes, i)
        else
            Game.call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", f.x, f.y, f.z, 255, 190, 90, 4.0, 14.0)
        end
    end
end

-- One shot after another, as quickly as they came.
local function fire(s: any, slot: number, doing: Doing)
    if s.left <= 0 or Game.now < (s.next_fire or 0) then
        return
    elseif FLIES[s.weapon] then
        s.left = 0
        return
    end
    s.waits = s.waits or Game.now
    local aiming = Game.call("PED::_IS_PED_AIMING", "h->b", s.ped) == true
    local own = Moves.own_gun and way <= #WAYS
    if own and aiming then
        if quiet >= TRIES and told_way then -- it has fired before, so it will again
            quiet = 0
        elseif quiet >= TRIES then
            Host.log("coop: a friend's gun stays quiet by way of: " .. WAYS[way].name)
            way, quiet = way + 1, 0
            return
        end
        quiet += 1
        Host.step("step: slot " .. slot .. " shoots, " .. WAYS[way].name)
        WAYS[way].fire(s.ped, doing)
    elseif own and Game.now - s.waits < WAITS_FOR_AIM then
        return
    else
        own_bullet(s, slot, doing)
    end
    s.left -= 1
    s.next_fire = Game.now + SHOT_EVERY
    if s.left <= 0 then
        s.waits = nil
    end
end

-- A gun comes some frames after it is given, so taking it into the hands right then can do nothing. And the game changes guns by itself.
local function in_hand(s: any, weapon: number)
    if Game.now < (s.hand_at or 0) or (s.hand_tries or 0) >= 8 or Game.in_vehicle(s.ped) then
        return
    end
    s.hand_at = Game.now + 1
    local held = Game.call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", s.ped)
    if held == weapon or weapon == 0 then
        s.hand_tries = 0
        return
    end
    s.hand_tries = (s.hand_tries or 0) + 1
    Host.log(string.format("coop: a friend's body holds 0x%08X, not 0x%08X, try %d", tonumber(held) or 0, weapon, s.hand_tries))
    if s.hand_tries % 3 == 0 and weapon ~= UNARMED then
        Host.give_weapon(s.ped, weapon)
    end
    Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", s.ped, weapon, true, 0, false, false, 0)
end

local function hold(s: Shown, weapon: number)
    Game.holds(weapon)
    if s.weapon == weapon then
        in_hand(s, weapon)
        return
    elseif Game.now - s.armed_at < WEAPON_AGAIN then
        return
    end
    s.armed_at, s.weapon, s.hand_at, s.hand_tries = Game.now, weapon, Game.now + 0.5, 0
    Host.step(string.format("step: a friend's body takes 0x%08X", weapon))
    if weapon ~= UNARMED then
        if Game.call("WEAPON::IS_WEAPON_VALID", "u32->b", weapon) ~= true or not Host.give_weapon(s.ped, weapon) then
            return
        end
        Game.call("WEAPON::SET_PED_INFINITE_AMMO", "h,b,u32->", s.ped, true, weapon)
        Game.call("WEAPON::_SET_PED_INFINITE_AMMO_CLIP", "h,b->", s.ped, true)
    end
    Game.call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", s.ped, weapon, true, 0, false, false, 0)
end

-- The magazine has to be empty, or the game sees no reason to load. SET_AMMO_IN_CLIP wants to know which weapon by its GUID, 16 bytes
-- at an address, not by its kind: that ended a game. After LuzLink's game.cpp (MIT, notice in core/car_looks).
local function load_again(s: any, slot: number)
    local guid = buffer.create(16)
    if Game.call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", s.ped, guid) ~= true or buffer.readstring(guid, 0, 16) == string.rep("\0", 16) then
        return
    end
    Host.step("step: slot " .. slot .. " loads")
    s.loads_until = Game.now + LOADS_FOR
    s.count.loads = (s.count.loads or 0) + 1
    Game.call("WEAPON::_SET_PED_INFINITE_AMMO_CLIP", "h,b->", s.ped, false)
    Game.call("WEAPON::SET_AMMO_IN_CLIP", "h,buf,i32->b", s.ped, guid, 0)
    Game.call("WEAPON::MAKE_PED_RELOAD", "h->b", s.ped)
end

-- Whom they are likely to be hitting: the closest zombie in front of them.
local function in_reach(ped: string, h: number): string?
    local x, y, z = Game.position(ped)
    local best, least = nil, BLOW_REACHES
    if x == nil then
        return nil
    end
    for _, one in Zombies.list do
        if Game.exists(one.ped) and not Game.dead(one.ped) then
            local tx, ty, tz = Game.position(one.ped)
            if tx ~= nil and math.abs(tz - z) < 2 then
                local dx, dy = tx - x, ty - y
                local off = math.sqrt(dx * dx + dy * dy)
                if off < least and (off < 1 or -math.sin(h) * dx + math.cos(h) * dy > 0) then
                    best, least = one.ped, off
                end
            end
        end
    end
    return best
end

-- How they go: 1 walks, 2 runs, 3 sprints, and whether they are off the ground by themselves. Nil: nothing is known of it.
function Moves.gait(slot: number): (number?, boolean)
    local doing = Moves.of[slot]
    if doing == nil or not Moves.on or not Moves.gaits or Game.now - doing.at > 6 then
        return nil, false
    end
    local how = doing.marks % 128 // RUNS
    return if how % 4 >= 2 then 3 elseif how % 2 == 1 then 2 else 1, how >= 4
end

-- Lets the body do what they do. True: it is busy with that, so don't send it anywhere now, only push it along.
function Moves.show(slot: number, ped: string, place: any): boolean
    local doing = Moves.of[slot]
    if doing == nil or not Moves.on then
        return false
    end
    local s = shown[slot]
    if s == nil or s.ped ~= ped then
        s = new(ped, doing)
        shown[slot] = s
    end
    if Game.now - s.born < FRESH then
        s.shots, s.blows, s.jumps = doing.shots, doing.blows, doing.jumps
        return false
    end
    hold(s, doing.weapon)
    local loads = doing.marks % 8 >= RELOADS
    if loads and not s.loads and Moves.reloads and s.loads_until == nil and s.weapon == doing.weapon and s.weapon ~= UNARMED and Game.now - s.armed_at > FRESH then
        load_again(s, slot)
    elseif s.loads_until ~= nil and Game.now >= s.loads_until then
        s.loads_until = nil
        Game.call("WEAPON::_SET_PED_INFINITE_AMMO_CLIP", "h,b->", ped, true)
    end
    s.loads = loads
    local ducks = doing.marks % 4 >= DUCKS
    if ducks ~= s.ducks then
        s.ducks = ducks
        Host.step("step: slot " .. slot .. " ducks or gets up")
        Game.call("TASK::TASK_SET_CROUCH_MOVEMENT", "h,i32,b->", ped, if ducks then 1 else 0, false)
    end
    if doing.jumps ~= s.jumps then
        s.jumps = doing.jumps
        s.count.jumps += 1
        s.busy_until = Game.now + JUMP_TAKES
        Host.step("step: slot " .. slot .. " jumps")
        Game.call("TASK::TASK_JUMP", "h,b->", ped, true)
    end
    if doing.blows ~= s.blows then
        s.blows = doing.blows
        s.count.blows += 1
        local target = in_reach(ped, place.h)
        s.count.hit += if target ~= nil then 1 else 0
        if Moves.strike ~= nil and Moves.strike(slot, ped, s.weapon ~= UNARMED, place, target) then
            s.busy_until = Game.now + BLOW_TAKES
        elseif target ~= nil then
            s.busy_until = Game.now + BLOW_TAKES
            Host.step("step: slot " .. slot .. " hits")
            Game.fight(ped, target)
        end
    end
    if doing.shots ~= s.shots then
        local more = (doing.shots - s.shots) % 1000
        if more > 500 then -- an older word, or counted anew
            more = 0
        end
        s.shots = doing.shots
        s.count.shots += more
        s.left = math.min(s.left + more, 5)
        local thrown = if FLIES[doing.weapon] then doing.weapon elseif FLIES[s.weapon] then s.weapon else nil
        if more > 0 and thrown ~= nil and Moves.throw ~= nil and Moves.throw(slot, ped, thrown, place, doing) then
            s.count.throws = (s.count.throws or 0) + 1
            s.busy_until, s.left = Game.now + BLOW_TAKES, 0
        end
    end
    if Moves.grip ~= nil and Moves.grip(slot, ped, doing.marks % 16 >= GRIPS and Game.now - doing.at < 3, place, in_reach) then
        s.order = nil
        return true
    end
    local up = doing.marks % 128 >= CLIMBS and Moves.gaits
    if up and not (s :: any).climbs then
        (s :: any).climbed_at = Game.now
        s.count.climbs = (s.count.climbs or 0) + 1
        Host.step("step: slot " .. slot .. " climbs")
        Game.call("TASK::TASK_CLIMB", "h,b->", ped, true)
    end
    (s :: any).climbs = up
    if up and Game.now - (s :: any).climbed_at < CLIMB_MOST or Game.now < s.busy_until then
        s.order = nil
        return true
    end
    if doing.marks % 2 == AIMS then
        s.aimed_until = Game.now + GUN_UP
    end
    local aims = Game.now < s.aimed_until and s.weapon ~= UNARMED
    if aims then
        if not s.aimed then
            Host.step("step: slot " .. slot .. " aims")
        end
        Aim.at(slot, s, place, doing)
        fire(s, slot, doing)
        local fires = Game.call("PED::IS_PED_SHOOTING", "h->b", ped) == true
        if fires then -- a machine gun goes on and on, so every look at it counts
            s.count.fired += if s.fired then 0 else 1
            if way <= #WAYS then
                if quiet > 0 and not told_way then
                    told_way = true
                    Host.log("coop: a friend's own gun fires, by way of: " .. WAYS[way].name)
                end
                quiet = 0
            end
        end
        s.fired = fires
    elseif s.aimed then
        s.left, s.order = 0, nil
        Game.call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
    end
    s.aimed = aims
    if Game.now >= s.next_tell then
        s.next_tell = Game.now + TELLS_EVERY
        local c = s.count
        if c.shots + c.blows + c.jumps > 0 then
            Host.log(string.format("coop: slot %d holds 0x%08X, %d shots told, %d seen, %d blows told, %d at somebody, %d jumps, %d times loaded, %d bullets of our own, %d thrown, %d climbs", slot, s.weapon, c.shots, c.fired, c.blows, c.hit, c.jumps, c.loads or 0, (c :: any).own or 0, c.throws or 0, c.climbs or 0))
        end
        s.count = { shots = 0, fired = 0, blows = 0, hit = 0, jumps = 0 }
    end
    return aims
end

Coop.on("state", function(slot: number, channel: number, text: string)
    if channel == CHANNEL and slot ~= Coop.slot then
        Moves.hear(slot, text)
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.moves) == "boolean" then
        Moves.on = options.moves
    end
    if type(options.reloads) == "boolean" then
        Moves.reloads = options.reloads
    end
    Moves.gaits, Moves.own_gun = options.gaits ~= false, options.own_gun ~= false
    Moves.echo = options.moves_echo == true
end)
Coop.on("over", function() -- or the numbers of the last game would count as something new in the next one
    table.clear(Moves.of)
    table.clear(shown)
end)
Coop.on("left", function(slot: number)
    Moves.of[slot], shown[slot] = nil, nil
end)
Events.on("tick", function()
    draw_flashes()
    if Moves.on and Coop.is_on() and next(Coop.friends) ~= nil then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            look_at_you(player)
        end
    end
end)

return Moves
end

parts["core/same_sky"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The host's time of day and weather, for everybody in a co-op game. Channel 13, from the host: "<minutes of the day> <weather>".
-- Whoever leaves gets their own time back, as late as it would be by now, and the game picks the weather again.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Outbreak = require("@/core/joined_2")("core/outbreak")

local CHANNEL = 13
local LOOKS_EVERY = 1.0
local MINUTE = 2.0 -- real seconds
local APART = 3 -- minutes that don't matter
local WEATHER_AGAIN = 15.0
local DAY = 1440

local Sky = { on = true }
local next_look, next_weather = 0.0, 0.0
local theirs: { minute: number, weather: number, at: number }? = nil
local mine: { minute: number, at: number }? = nil
local put = 0 -- the weather we made
Sky.same = false

local function minute_now(): number?
    local hours, minutes = Game.call("CLOCK::GET_CLOCK_HOURS", "->i32"), Game.call("CLOCK::GET_CLOCK_MINUTES", "->i32")
    return if type(hours) == "number" and type(minutes) == "number" then hours * 60 + minutes else nil
end
local function set(minute: number)
    minute = math.floor(minute) % DAY
    Game.call("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", minute // 60, minute % 60, 0, false)
end
local function apart(a: number, b: number): number
    local d = (a - b) % DAY
    return math.min(d, DAY - d)
end

local function own_again()
    if not Sky.same then
        return
    end
    Sky.same = false
    if mine ~= nil then
        set(mine.minute + (Game.now - mine.at) / MINUTE)
        mine = nil
    end
    if put ~= 0 then
        put = 0
        Game.call("MISC::CLEAR_OVERRIDE_WEATHER", "->")
        Game.call("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
        Game.call("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
    end
    Host.log("sky: your own time and weather are back")
end

Coop.on("state", function(slot: number, channel: number, text: string)
    if channel ~= CHANNEL or slot ~= 0 or Coop.state ~= "guest" then
        return
    end
    local minute, weather = string.match(text, "^(%d+) (%x+)$")
    if minute ~= nil and #weather <= 8 and (tonumber(minute) :: number) < DAY then
        theirs = { minute = tonumber(minute) :: number, weather = tonumber(weather, 16) :: number, at = Game.now }
    end
end)
Coop.on("bodies", function(options: any)
    if type(options.looks) == "boolean" then
        require("@/core/joined")("core/car_looks").on = options.looks
    end
    if type(options.sky) == "boolean" then
        Sky.on = options.sky
    end
end)
Coop.on("over", function()
    own_again()
    theirs = nil
end)
Events.on("tick", function()
    if Game.now < next_look or not Coop.is_on() then
        return
    end
    next_look = Game.now + LOOKS_EVERY
    local now = minute_now()
    if now == nil then
        return
    elseif Coop.state == "hosting" then
        if next(Coop.friends) ~= nil then
            local weather = Game.call("MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME", "->u32")
            Coop.share(CHANNEL, string.format("%d %x", now, if type(weather) == "number" then weather else 0))
        end
        return
    end
    -- A mode of your own, such as a quest, may need a time of its own.
    local own_mode = Outbreak.phase ~= "off" and not require("@/core/shared_city")("core/shared_city").runs()
    if theirs == nil or not Sky.on or own_mode then
        own_again()
        return
    end
    if not Sky.same then
        Sky.same, mine = true, { minute = now, at = Game.now }
        next_weather = 0
        Host.log("sky: the host's time and weather")
    end
    local want = theirs.minute + math.min((Game.now - theirs.at) / MINUTE, 60)
    if apart(now, want) > APART then
        set(want)
    end
    if theirs.weather ~= 0 and (theirs.weather ~= put or Game.now >= next_weather) then
        next_weather = Game.now + WEATHER_AGAIN
        put = theirs.weather
        if Game.call("MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME", "->u32") ~= put then
            Game.call("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", put, put, 1.0, true)
        end
    end
end)
Events.on("unload", own_again)

return Sky
end

parts["core/same_things"] = function()
-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What a mode of the host's puts in the world, such as planks, walls and machines, for everybody in a co-op game. An event for each
-- one, once it stands still: "obj <number> <model> <x> <y> <z> <three turns>", in centimetres and thousandths of a radian, and
-- "objgone <number>". What somebody wears or carries isn't told, and neither are pieces of zombies.

local Coop = require("@/core/joined_extras_2")("core/coop")
local Events = require("@/core/joined_base")("core/events")
local Game = require("@/core/joined_base")("core/game")
local Host = require("@/host")
local Objects = require("@/core/joined_2")("core/objects")

local LOOKS_EVERY, MAKES_EVERY = 1.0, 0.25 -- seconds
local MOST, AT_ONCE = 90, 6
local STILL = 0.03 -- metres
local REACH, GONE = 90.0, 130.0 -- metres
local FIND_FOR = 5.0

type Ours = { object: any, number: number?, x: number, y: number, z: number, still: boolean }
type Theirs = { number: number, model: string, x: number, y: number, z: number, turn: { number }, object: any, stands: boolean, next_try: number }

local Things = { on = true, told = 0, shown = 0 }
local ours: { [any]: Ours } = {}
local theirs: { [number]: Theirs } = {}
Things.theirs = theirs
local last_number, next_look, next_make = 0, 0.0, 0.0
local busy = false -- it is us who makes one

local function whole(value: number): number
    return math.floor(value + 0.5)
end

local create, remove = Objects.create, Objects.remove
function Objects.create(model: string, x: number, y: number, z: number): any
    local object = create(model, x, y, z)
    if not busy and string.sub(model, 1, 4) ~= "gto_" and string.find(model, "^[%w_]+$") ~= nil then
        ours[object] = { object = object, number = nil, x = x, y = y, z = -9999, still = false }
    end
    return object
end
function Objects.remove(object: any)
    local one = ours[object]
    if one ~= nil then
        ours[object] = nil
        if one.number ~= nil then
            Coop.tell(nil, "objgone " .. one.number)
        end
    end
    remove(object)
end

local function text_of(one: Ours, handle: string): string?
    local rx, ry, rz = Game.call("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", handle, 2)
    if type(rx) ~= "number" or type(ry) ~= "number" or type(rz) ~= "number" then
        return nil
    end
    return string.format("obj %d %s %d %d %d %d %d %d", one.number or 0, one.object.model, whole(one.x * 100), whole(one.y * 100), whole(one.z * 100), whole(rx * 1000), whole(ry * 1000), whole(rz * 1000))
end

local function look()
    local told, many = 0, 0
    for _, one in ours do
        many += if one.number ~= nil then 1 else 0
    end
    for object, one in table.clone(ours) do
        if object.hidden then -- an unseen thing for core/aim is nobody else's
            ours[object] = nil
            continue
        end
        local handle = object.handle
        if handle == nil then
            continue
        elseif not Game.exists(handle) then
            ours[object] = nil
            if one.number ~= nil then
                Coop.tell(nil, "objgone " .. one.number)
            end
            continue
        end
        local x, y, z = Game.position(handle)
        if x == nil or Game.call("ENTITY::IS_ENTITY_ATTACHED", "h->b", handle) == true then
            continue
        end
        local still = Game.distance(x, y, z, one.x, one.y, one.z) < STILL
        one.x, one.y, one.z = x, y, z
        if still and not one.still and told < AT_ONCE and (one.number ~= nil or many < MOST) then
            if one.number == nil then
                last_number += 1
                one.number = last_number
                many += 1
            end
            local text = text_of(one, handle)
            if text ~= nil then
                told += 1
                Things.told += 1
                one.still = true
                Coop.tell(nil, text)
            end
        elseif not still then
            one.still = false
        end
    end
end

local function put_away(one: Theirs)
    if one.object ~= nil then
        busy = true
        Objects.remove(one.object)
        busy = false
        one.object, one.stands = nil, false
    end
end
local function forget()
    for number, one in table.clone(theirs) do
        put_away(one)
        theirs[number] = nil
    end
    for _, one in ours do
        one.number, one.still = nil, false
    end
end

local function show(player: string)
    local x, y, z = Game.position(player)
    if x == nil then
        return
    end
    for _, one in theirs do
        local far = Game.distance(x, y, z, one.x, one.y, one.z)
        if one.object == nil then
            if far < REACH and Things.on and Game.now >= one.next_try and Game.now >= next_make then
                next_make, one.next_try = Game.now + MAKES_EVERY, Game.now + FIND_FOR * 4
                busy = true
                one.object = Objects.create(one.model, one.x, one.y, one.z)
                busy = false
            end
        elseif far > GONE or not Things.on then
            put_away(one)
            one.next_try = 0
        elseif not one.stands then
            one.object.handle = one.object.handle or Objects.find(one.object)
            local handle = one.object.handle
            if handle ~= nil and Game.exists(handle) then
                one.stands = true
                Things.shown += 1
                Game.call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", handle, true)
                Game.call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", handle, one.x, one.y, one.z, false, false, false, 0.0)
                Game.call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", handle, one.turn[1], one.turn[2], one.turn[3], 2, true)
            elseif Game.now - one.object.since > FIND_FOR then
                put_away(one)
            end
        end
    end
end

Coop.on("event", function(slot: number, text: string)
    if slot ~= 0 or Coop.state ~= "guest" then
        return
    end
    local gone = tonumber(string.match(text, "^objgone (%d+)$"))
    if gone ~= nil then
        if theirs[gone] ~= nil then
            put_away(theirs[gone])
            theirs[gone] = nil
        end
        return
    end
    local number, model, rest = string.match(text, "^obj (%d+) ([%w_]+) ([%d%- ]+)$")
    if number == nil then
        return
    end
    local v = {}
    for word in string.gmatch(rest :: string, "%-?%d+") do
        table.insert(v, tonumber(word) :: number)
    end
    local which = tonumber(number) :: number
    local many = 0
    for _ in theirs do
        many += 1
    end
    if #v ~= 6 or (theirs[which] == nil and many >= MOST) then
        return
    elseif theirs[which] ~= nil then
        put_away(theirs[which])
    end
    theirs[which] = { number = which, model = model :: string, x = v[1] / 100, y = v[2] / 100, z = v[3] / 100, turn = { v[4] / 1000, v[5] / 1000, v[6] / 1000 }, object = nil, stands = false, next_try = 0 }
end)
Coop.on("joined", function(slot: number)
    if Coop.state == "hosting" then
        for object, one in ours do
            local text = if one.number ~= nil and object.handle ~= nil and Game.exists(object.handle) then text_of(one, object.handle) else nil
            if text ~= nil then
                Coop.tell(slot, text)
            end
        end
    end
end)
Coop.on("ready", forget)
Coop.on("over", forget)
Coop.on("bodies", function(options: any)
    if type(options.things) == "boolean" and options.things ~= Things.on then
        Things.on = options.things
        Host.log("coop: what the host builds is " .. if Things.on then "shown" else "not shown")
    end
end)
Events.on("tick", function()
    if Coop.state == "hosting" then
        if next(Coop.friends) ~= nil and Game.now >= next_look then
            next_look = Game.now + LOOKS_EVERY
            look()
        end
    elseif next(theirs) ~= nil then
        local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
        if Game.exists(player) then
            show(player)
        end
    end
end)
Events.on("unload", forget)

return Things
end

return function(name: string): any
    local part = made[name]
    if part == nil then
        part = parts[name]()
        made[name] = part
        parts[name] = nil -- it ran, so what only that needed can go
    end
    return part
end

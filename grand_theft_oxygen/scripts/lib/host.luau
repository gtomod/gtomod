-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The only file that talks to VISE. The rest of the mod goes through here, so if VISE ever has to be
-- replaced, this file is what gets rewritten.

local WorldNav = require("world_nav")
local MenuBridge = require("menu_bridge")
local NpcDirector = require("npc_director")
local Keep = require("@/keep")

local Host = {}

local LONGEST = 235 -- VISE cuts a line in vise.log off after 256 characters
local LINES = 9 -- a frame. VISE drops whatever a script writes past 16, so the rest waits its turn

Host.logged = nil :: ((string, boolean) -> ())? -- told every line as well, for core/history.luau

-- The log of the co-op mod, a file of its own that also holds the last line before a crash. Only while that mod is here.
-- Host.step is for a line before something that could go wrong inside the game: it goes only there, and at once.
Host.coop_log = false
function Host.step(text: string)
    if Host.coop_log then
        pcall(vise.events.emit, "gto.coop", "log " .. (string.gsub(string.gsub(string.sub(text, 1, 800), '[^ -~]', "'"), '["\\]', "'")))
    end
end
local function for_coop(text: string)
    if Host.coop_log and (string.find(text, "^coop: ") or string.find(text, "^city: ") or string.find(text, "^clothes: ") or string.find(text, "^PROBLEM: ")) then
        Host.step(text)
    end
end

local later: { string } = {}
local written = 0

local function write(line: string)
    written += 1
    vise.log("gto: " .. line)
end

local function in_pieces(text: string): { string }
    local time = string.sub(Host.stamp(), -8) .. " "
    local pieces = {}
    while #text > LONGEST do
        local cut = LONGEST
        for i = LONGEST, LONGEST - 60, -1 do
            if string.sub(text, i, i) == " " then
                cut = i
                break
            end
        end
        table.insert(pieces, time .. string.sub(text, 1, cut))
        text = "... " .. string.sub(text, cut + 1)
    end
    table.insert(pieces, time .. text)
    return pieces
end

-- Writes to vise.log, with the time. What does not fit on one line goes on in the next, after three dots. Many
-- lines at once are spread over the next frames.
function Host.log(text: string)
    if Host.logged ~= nil then
        Host.logged(text, false)
    end
    for_coop(text)
    for _, line in in_pieces(text) do
        if written < LINES and #later == 0 then
            write(line)
        else
            table.insert(later, line)
        end
    end
end

local SAME = 3
local times: { [string]: number } = {}

-- The same for something that went wrong. It never waits behind other lines, and the same thing over and over
-- is written a few times only.
function Host.problem(text: string)
    local count = (times[text] or 0) + 1
    times[text] = count
    if count > SAME then
        return
    elseif count == SAME then
        text ..= " (again; no more lines about this)"
    end
    text = "PROBLEM: " .. text
    if Host.logged ~= nil then
        Host.logged(text, true)
    end
    for_coop(text)
    for _, line in in_pieces(text) do
        write(line)
    end
end

local bones_looked_for = false -- in this frame, see Host.new_worn_prop

-- Call at the start of every frame.
function Host.new_frame()
    bones_looked_for = false
    written = 0
    while written < LINES and #later > 0 do
        write(table.remove(later, 1) :: string)
    end
end

-- When things run ---------------------------------------------------------------------------------

-- VISE lets a function that runs every frame take 120,000 steps (calls and turns of a loop) at a time. One that takes
-- more, or that fails, is never called again, and no new one can be added while the game runs. So each of ours
-- has two spares. When one is stopped, the next takes over in the same frame: it calls `stopped`, and goes on
-- from the next frame.
local LIVES = 3

local function with_spares(add: ((any) -> ()) -> (), name: string, fn: (any) -> (), stopped: () -> ())
    local current = 1
    local inside = false -- still true when the next one runs: the last call never came to its end
    for life = 1, LIVES do
        add(function(value: any)
            if life == current + 1 and inside then
                current, inside = life, false
                Host.problem(string.format("VISE stopped the part '%s'. What happened is in the lines above. Going on, %d left", name, LIVES - life))
                inside = true
                stopped()
                inside = false
            elseif life == current then
                inside = true
                fn(value)
                inside = false
            end
        end)
    end
end

-- core/game.luau keeps what the game has answered until this is called: with true when a part of a frame begins, with false when it
-- is over, and with nothing when somebody may be gone or new.
function Host.moment(_on: boolean?) end

-- For what the parts below can leave to later in the same frame. One of these has no spare: when it is stopped, `later` stays full,
-- which is how the one that fills it finds out.
Host.later = {} :: { [number]: (() -> ())? }
Host.has_later = false
function Host.add_later(many: number)
    Host.has_later = true
    for i = 1, many do
        local ok = pcall(vise.on_tick, function()
            local fn = Host.later[i]
            Host.later[i] = nil
            if fn ~= nil then
                Host.moment(true)
                fn()
                Host.moment(false)
            end
        end)
        Host.has_later = Host.has_later and ok
    end
end

-- Two of these at most, with two for later: VISE takes 8 functions per script.
function Host.every_frame(name: string, fn: (number) -> (), stopped: () -> ())
    with_spares(vise.on_tick, name, function(dt: number)
        Host.moment(true)
        fn(dt)
        Host.moment(false)
    end, stopped)
end

function Host.on_draw(fn: () -> ())
    with_spares(vise.ui.on_hud, "text", fn, function() end)
end

-- Runs when the mod is reloaded or removed while the game goes on, not when the game closes.
local farewells: { () -> () } = {}
function Host.on_unload(fn: () -> (), whole: boolean?)
    if not whole then
        table.insert(farewells, fn)
    end
    vise.on_unload(function(reason: string)
        if reason ~= "shutdown" then
            fn()
        end
    end)
end

-- The same without leaving, for core/power.luau. Not the one of main.luau, `whole`, which is for the mod as a whole.
function Host.say_goodbye()
    for _, fn in farewells do
        local ok, problem = pcall(fn)
        if not ok then
            Host.problem("a part could not give back what it holds: " .. tostring(problem))
        end
    end
end

-- A plugin in this package. The two talk with words, over VISE's events. Nobody hears it when there is no plugin.
function Host.tell_plugin(name: string, text: string)
    pcall(vise.events.emit, name, text)
end

function Host.on_plugin(name: string, fn: (string) -> ())
    pcall(vise.events.on, name, function(text: any)
        if type(text) == "string" then
            fn(text)
        end
    end)
end

-- Another mod of ours, the same way but with tables.
function Host.tell_mod(name: string, what: { any })
    local ok, problem = pcall(vise.events.emit, name, what)
    if not ok then
        Host.problem(string.format("%s could not be told '%s': %s", name, tostring(what[1]), tostring(problem)))
    end
end

function Host.on_mod(name: string, fn: ({ any }) -> ())
    pcall(vise.events.on, name, function(what: any)
        if type(what) == "table" and type(what[1]) == "string" then
            fn(what)
        end
    end)
end

-- The game ----------------------------------------------------------------------------------------

function Host.game_ready(): boolean
    return vise.native.available()
end

-- Calls one of the game's own functions. Raises an error when the game does not have it.
-- core/game.luau wraps this; use that instead.
function Host.call_native(name: string, signature: string, ...: any): ...any
    return vise.native.call(name, signature, ...)
end

function Host.read_memory(address: number, size: number): buffer?
    return vise.memory.read(address, size)
end

-- The same through our co-op plugin, which is quick everywhere. VISE's own way took 17 ms for some places, each time.
-- Without that plugin, or when it doesn't answer at once, it is VISE's way.
local peeked: string? = nil
local peeks_left = 5 -- tries without an answer
Host.peeks = nil :: boolean? -- whether it works, once we know
Host.on_plugin("gto.coop.seen", function(text: string)
    peeked = text
end)
function Host.peek_again() -- the plugin has come, or is asked anew
    peeks_left, Host.peeks = 5, nil
end
function Host.peek(address: number, size: number): buffer?
    if Host.coop_log and peeks_left > 0 and address >= 0x10000 and address < 2 ^ 47 and size <= 1024 then
        peeked = nil
        pcall(vise.events.emit, "gto.coop", string.format("peek %.0f %d", address, size))
        local text = peeked
        if text ~= nil then
            Host.peeks, peeks_left = true, 5
            if #text ~= size * 2 then
                return nil
            end
            local b = buffer.create(size)
            local whole = size // 4 * 4
            for i = 0, whole - 1, 4 do
                buffer.writeu32(b, i, bit32.byteswap(tonumber(string.sub(text, i * 2 + 1, i * 2 + 8), 16) or 0))
            end
            for i = whole, size - 1 do
                buffer.writeu8(b, i, tonumber(string.sub(text, i * 2 + 1, i * 2 + 2), 16) or 0)
            end
            return b
        end
        peeks_left -= 1
        Host.peeks = false
    end
    return Host.read_memory(address, size)
end

-- The game's names for groups and settings (32 bits) and for models (64 bits).
function Host.hash(name: string): number
    return vise.joaat(name)
end

-- The same as a number with a sign, which is how some calls take it.
function Host.signed_hash(name: string): number
    local hash = vise.joaat(name)
    return if hash >= 2 ^ 31 then hash - 2 ^ 32 else hash
end

function Host.model_hash(name: string): any
    if string.find(name, "^0[xX]%x+$") ~= nil then
        return name -- it is one already, from another player's game
    end
    return vise.mm3_64(name)
end

-- Spawns characters while the game runs: spawn_async, untrack, tick and cleanup.
local spawners: { any } = {}
local MOST_KNOWN = 300
local known: { [string]: boolean }, in_order = {}, {} :: { string } -- who was handed out, by any of them
local function remember(ped: any)
    if type(ped) ~= "string" or known[ped] then
        return
    end
    known[ped] = true
    table.insert(in_order, ped)
    if #in_order > MOST_KNOWN then
        known[table.remove(in_order, 1) :: string] = nil
    end
end

function Host.new_spawner(): any
    local spawner = NpcDirector.Director.new({ default_cleanup_mode = "delete" })
    table.insert(spawners, spawner)
    local leaves_out = spawner._exclude_map
    if type(leaves_out) == "function" then
        spawner._exclude_map = function(self: any): any
            local all = leaves_out(self)
            for ped in known do
                all[ped] = true
            end
            return all
        end
    end
    for _, what in { "tick", "cleanup" } do
        local real = spawner[what]
        spawner[what] = function(...: any): ...any
            Host.moment()
            local answer = real(...)
            Host.moment()
            return answer
        end
    end
    local ask = spawner.spawn_async
    spawner.spawn_async = function(self: any, spec: any, done: any): any
        return ask(self, spec, done and function(...: any)
            Host.moment()
            remember((...))
            done(...)
        end)
    end
    return spawner
end

-- Whether somebody who was asked for is still on the way.
function Host.something_comes(): boolean
    for _, spawner in spawners do
        if type(spawner._pending) == "table" and #spawner._pending > 0 then
            return true
        end
    end
    return false
end

Host.POLICE_WEAPONS = NpcDirector.LOADOUTS.POLICE_OFFICER -- a `loadout` for spawn_async

-- The game draws a mark in the color of its style and does not let a script change that afterwards. So each color is a
-- style of our own, which VISE adds to the game's list. Without that, the game's style that comes closest.
type MarkColor = { name: string, rgb: number, stock: string }
Host.MARK_RED = { name = "red", rgb = 0xF0383C, stock = "blip_style_heat_vehicle" }
Host.MARK_YELLOW = { name = "yellow", rgb = 0xFFC61A, stock = "blip_style_objective" } -- pink
Host.MARK_WHITE = { name = "white", rgb = 0xFFFFFF, stock = "blip_style_temporary_vehicle" }
Host.MARK_GOAL = { name = "pink", rgb = 0xFF5FA8, stock = "blip_style_objective" }
Host.own_colors = true -- false: only the game's styles
Host.CIRCLE = "blip_style_objective" -- pink, and you can see the streets through it
Host.circle_style = Host.CIRCLE
-- What our own marks are built on. The first one looks like the game's destination and is called that on the map.
Host.PIN = "blip_style_waypoint"
local styles: { [string]: number } = {}
local refused: any = nil -- the part of VISE that said no

local function style_of(color: MarkColor): number
    local map = if type(vise.gameui) == "table" then vise.gameui.map else nil
    if Host.own_colors and refused ~= (map or false) then
        local known = styles[color.name]
        if known ~= nil then
            return known
        end
        local ok, style, why = false, nil, "this VISE has none"
        if type(map) == "table" and type(map.style_add) == "function" then
            ok, style, why = pcall(map.style_add, "gto_" .. color.name, { parent = vise.joaat(Host.PIN), sprite_color = color.rgb, frame_color = color.rgb })
        end
        if ok and type(style) == "number" and style ~= 0 then
            styles[color.name] = style
            Host.log("map: our own " .. color.name)
            return style
        end
        refused = map or false
        Host.log("map: no colors of our own, so the game's: " .. tostring(if ok then why else style or why))
    end
    return vise.joaat(color.stock)
end

local function in_color(opts: any): any
    if type(opts) ~= "table" or type(opts.color) ~= "table" then
        return opts
    end
    local with = table.clone(opts)
    with.style, with.color = style_of(opts.color), nil
    return with
end

local MARK_EVERY = 0.2 -- seconds between moves of the marks that follow somebody

local function place_of(entity: string): (number?, number, number)
    if type(entity) ~= "string" or #entity ~= 16 then
        return nil, 0, 0
    end
    local there, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", entity)
    if not there or exists ~= true then
        return nil, 0, 0
    end
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", entity, true)
    if not ok or type(x) ~= "number" then
        return nil, 0, 0
    end
    return x, y, z
end

-- Whether this VISE has it.
function Host.has_native(name: string): boolean
    local ok, there = pcall(vise.native.resolve, name)
    return ok and there ~= nil
end

-- Goes up when a story save is loaded. Nil when this VISE does not count them.
function Host.save_number(): number?
    local ok, number = pcall(vise.gameui.save_get, "Grand Theft Oxygen")
    return if ok and type(number) == "number" then number else nil
end

-- The phone's home screen. The game fills it as the phone comes out, so an app shows up the next time. Returns a number
-- to ask with, or nil and why not.
function Host.phone_app(name: string, label: string, picture: string): (number?, string?)
    local ui = vise.gameui
    if type(ui) ~= "table" or type(ui.phone) ~= "table" or type(ui.picture_load) ~= "function" or type(ui.phone.app_poll) ~= "function" then
        return nil, "this VISE has no phone"
    end
    local ok, key, why = pcall(ui.picture_load, picture)
    if not ok or type(key) ~= "string" then
        return nil, "no icon: " .. tostring(if ok then why else key)
    end
    local added, id, problem = pcall(ui.phone.app_add, name, label, key)
    if not added or type(id) ~= "number" or id == 0 then
        return nil, tostring(if added then problem else id)
    end
    return id, nil
end

-- A picture of ours, as the game knows it: 16 hexadecimal digits. Nil when it cannot be loaded.
function Host.load_picture(file: string): string?
    local ui = vise.gameui
    if type(ui) ~= "table" or type(ui.picture_load) ~= "function" then
        return nil
    end
    local ok, key = pcall(ui.picture_load, file)
    local digits = if ok and type(key) == "string" then string.match(key, "^0x(%x+)$") else nil
    return if digits ~= nil and #digits <= 16 then string.rep("0", 16 - #digits) .. digits else nil
end

-- True when it is gone. While the game still shows it, it stays.
function Host.drop_picture(key: string): boolean
    local ui = vise.gameui
    if type(ui) ~= "table" or type(ui.picture_release) ~= "function" then
        return false
    end
    local ok, gone = pcall(ui.picture_release, "0x" .. key)
    return ok and gone == true
end

-- Asks the phone something. Nothing when this VISE has none.
local function ask_phone(what: string, ...: any): any
    local ui = vise.gameui
    if type(ui) ~= "table" or type(ui.phone) ~= "table" or type(ui.phone[what]) ~= "function" then
        return nil
    end
    local ok, answer = pcall(ui.phone[what], ...)
    return if ok then answer else nil
end

function Host.remove_phone_app(id: number)
    ask_phone("app_remove", id)
end

-- True once for every time somebody opened it.
function Host.phone_app_opened(id: number): boolean
    return ask_phone("app_poll", id) == id
end

-- Whether the app is the one picked on the phone's home screen right now.
function Host.phone_app_picked(id: number): boolean
    local state = ask_phone("screen_state")
    return type(state) == "table" and state.home_active == true and state.focused_app_id == id
end

-- Keeps the phone's home screen from turning its pages while our app is over it.
function Host.claim_phone(id: number, on: boolean)
    ask_phone("overlay_set", id, on, "GTO")
end

Host.phone_has_keys = false -- while our app is open on it
function Host.phone_is_out(): boolean
    return ask_phone("is_open") == true
end

-- Marks on the minimap: add_entity_blip, remove_blip, tick and cleanup.
local trackers: { any } = {}
Host.sign = nil :: ((string, any) -> any)? -- quests/icons.luau: what a mark for somebody with a name looks like
Host.name_mark = nil :: any
-- With `own` friends in a co-op game don't get to see them (core/team).
Host.pins = {} :: { { [number]: any } }
function Host.new_map_marks(own: boolean?): any
    local mine: { [number]: any } = {}
    if not own then
        table.insert(Host.pins, mine)
    end
    local tracker = WorldNav.BlipTracker.new()
    table.insert(trackers, tracker)
    local plain = tracker.add_coord_blip
    local function pin(self: any, x: number, y: number, z: number, opts: any): any
        if type(opts) ~= "table" or opts.who == nil or Host.sign == nil then
            local id = plain(self, x, y, z, opts)
            if id ~= nil then
                mine[id] = { x = x, y = y, z = z, opts = opts }
            end
            return id
        end
        local id = plain(self, x, y, z, Host.sign(opts.who, opts))
        if id ~= nil then
            mine[id] = { x = x, y = y, z = z, opts = opts }
            Host.name_mark(id, opts.who)
        end
        return id
    end
    tracker.add_coord_blip = function(self: any, x: number, y: number, z: number, opts: any)
        local id = pin(self, x, y, z, in_color(opts))
        if id ~= nil and mine[id] ~= nil then
            mine[id].color = if type(opts) == "table" and type(opts.color) == "table" then opts.color.name else nil
        end
        return id
    end
    -- The game makes no mark for a person when a script asks for one: MAP::BLIP_ADD_FOR_ENTITY gave nothing, every time.
    -- So theirs is one for a place, and it is moved after them.
    local followed: { [number]: string } = {}
    local moves_at = 0.0
    tracker.add_entity_blip = function(self: any, entity: string, opts: any)
        local x, y, z = place_of(entity)
        if x == nil then
            return nil
        end
        local with = in_color(if type(opts) == "table" then table.clone(opts) else {})
        with.follows = entity -- only for our own checks
        local id = pin(self, x, y, z, with)
        if id ~= nil then
            followed[id] = entity
        end
        return id
    end
    local remove, tick, cleanup = tracker.remove_blip, tracker.tick, tracker.cleanup
    tracker.remove_blip = function(self: any, id: number)
        followed[id], mine[id] = nil, nil
        return remove(self, id)
    end
    tracker.cleanup = function(self: any)
        table.clear(followed)
        table.clear(mine)
        return cleanup(self)
    end
    local moved = tracker.set_blip_coords
    tracker.set_blip_coords = function(self: any, id: number, x: number, y: number, z: number)
        local one = mine[id]
        if one ~= nil then
            one.x, one.y, one.z = x, y, z
        end
        return moved(self, id, x, y, z)
    end
    tracker.tick = function(self: any)
        local now = Host.seconds() or moves_at
        if now >= moves_at or moves_at - now > MARK_EVERY then
            moves_at = now + MARK_EVERY
            for id, entity in followed do
                local x, y, z = place_of(entity)
                if x ~= nil then
                    self:set_blip_coords(id, x, y, z)
                end
            end
        end
        return tick(self)
    end
    -- A circle is drawn in the color of the game's own style, also when a style of ours is built on that. So all circles
    -- have the one the player picked, whatever `color` says.
    local ring = tracker.add_radius_blip
    tracker.add_radius_blip = function(self: any, x: number, y: number, z: number, radius: number, opts: any)
        local with = if type(opts) == "table" then table.clone(opts) else {}
        with.style, with.color = vise.joaat(Host.circle_style), nil
        local id = ring(self, x, y, z, radius, with)
        if id ~= nil then
            mine[id] = { x = x, y = y, z = z, radius = radius, opts = {} }
        end
        return id
    end
    return tracker
end

-- Something worn on the head: update(dt, wanted, ped), is_worn and remove. Raises an error when this
-- VISE does not have it. The spec is explained at the top of VISE's body_prop.luau.
--
-- It starts by going through every bone of the body, twice, which is about 20,000 steps each time. Ten zombies
-- doing that in the same frame made VISE stop the whole mod. So only one a frame gets to do it; the others
-- are sent away with an error, and Host.update_worn_prop tries again in the next frame.
local NOT_NOW = "not now"

-- How a head sits on a body that stands straight: the body's own place and axes, seen from the head's bone, the middle
-- of the first few people it was read from. A hat goes on by this, also on somebody who leans over just then, and stays
-- with the head. Kept in the store by bone, which is one number for all men and one for all women.
local REST = "gto_head_rest_"
local PEOPLE = 5
local rests: { [number]: { any } } = {}
local NOWHERE = { o = { 0, 0, 0 }, m = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } } }

local function times(a: any, b: any): any
    local out = {}
    for row = 1, 3 do
        out[row] = {}
        for column = 1, #b[1] do
            out[row][column] = a[row][1] * b[1][column] + a[row][2] * b[2][column] + a[row][3] * b[3][column]
        end
    end
    return out
end

local function on_the_head(prop: any, bone: number, is_straight: () -> boolean)
    local where, axes = prop:target(NOWHERE)
    prop.kept_place = function(): (any, any)
        local n = vise.storage.get(REST .. bone)
        if type(n) ~= "table" or #n ~= 12 then
            return nil, nil
        end
        local m = { { n[4], n[5], n[6] }, { n[7], n[8], n[9] }, { n[10], n[11], n[12] } }
        local at = times(m, { { where[1] }, { where[2] }, { where[3] } })
        return { n[1] + at[1][1], n[2] + at[2][1], n[3] + at[3][1] }, times(m, axes)
    end
    prop.keep = function(self: any)
        self.kept = true
        if not is_straight() then
            return
        end
        local back = { { axes[1][1], axes[2][1], axes[3][1] }, { axes[1][2], axes[2][2], axes[3][2] }, { axes[1][3], axes[2][3], axes[3][3] } }
        local m = times(self.loc, back)
        local at = times(m, { { where[1] }, { where[2] }, { where[3] } })
        local list = rests[bone] or {}
        rests[bone] = list
        table.insert(list, { off = { self.off_b[1] - at[1][1], self.off_b[2] - at[2][1], self.off_b[3] - at[3][1] }, loc = m })
        if #list == PEOPLE then
            local o, turned = require("body_prop")._math.middle_of(list)
            Host.save(REST .. bone, { o[1], o[2], o[3], turned[1][1], turned[1][2], turned[1][3], turned[2][1], turned[2][2], turned[2][3], turned[3][1], turned[3][2], turned[3][3] })
            Host.log(string.format("worn: how bone %d sits in a body is known now, from %d people", bone, PEOPLE))
        end
    end
end

-- With `spec.body`, which gives the body's own place and axes in the world, it is lined up with those, whichever way the
-- game thinks that somebody faces. Its place is measured anew each time and never kept.
--
-- The game does not hand over what it makes. VISE only takes an object that is within a hand's width and says that it has
-- the model that was asked for. A model of our own may say otherwise, so here the game's own search is enough.
local NEAR_ENOUGH, TELL_AFTER = 0.3, 1.5 -- metres and seconds
local taken: { [string]: any } = {} -- by object: what wears it

local function closest(at: any, radius: number, model: string, mission: boolean): string?
    local ok, handle = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", at[1], at[2], at[3], radius, model, 0, mission)
    if not ok or type(handle) ~= "string" or not vise.native.handle_valid(handle) then
        return nil
    end
    local fine, there = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    return if fine and there == true then handle else nil
end

-- For the log, when an object does not turn up: what the game says about it.
local function searched(at: any, model: string): string
    local words = {}
    for _, radius in { 0.1, NEAR_ENOUGH, 3.0 } do
        for _, mission in { true, false } do
            local handle = closest(at, radius, model, mission)
            local ok, is = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", handle or "")
            table.insert(words, string.format("%.1f m %s: %s", radius, if mission then "ours" else "any", if handle == nil then "none" else "one of " .. tostring(ok and is)))
        end
    end
    local donor = closest(at, 3.0, vise.mm3_64("prop_am_camera_action_01a"), false) -- what our models are built from
    return "asked for " .. tostring(model) .. ", " .. table.concat(words, ", ") .. (if donor ~= nil then ", but there is one of what it was built from" else "")
end

local function on_the_body(prop: any, body: () -> any?, own_frame: boolean?)
    local find, hold, told = prop.find, prop.hold, false
    prop.find = function(self: any, at: any, radius: number, model: string?): string?
        local handle = find(self, at, radius, model)
        if handle ~= nil or radius > NEAR_ENOUGH then
            return handle
        end
        for _, mission in { true, false } do
            handle = closest(at, NEAR_ENOUGH, model or self.model, mission)
            if handle ~= nil and (taken[handle] == nil or taken[handle] == self) then
                return handle
            end
        end
        if not told and self.stage == "spawning" and self.spawned_s > TELL_AFTER then
            told = true
            self.say("it does not turn up: " .. searched(at, model or self.model))
        end
        return nil
    end
    prop.hold = function(self: any, handle: string?)
        if self.obj ~= nil then
            taken[self.obj] = nil
        end
        if handle ~= nil then
            taken[handle] = self
        end
        hold(self, handle)
    end
    -- It is lined up with bones, so it does not matter whether the body stands still, only that it is not thrown about.
    prop.standing_still = function(self: any, ped: string): boolean
        local ok, speed = self:call("ENTITY::GET_ENTITY_SPEED", "h->f32", ped)
        return ok and type(speed) == "number" and speed < 2.5
    end
    local frame = prop.frame
    prop.frame = function(self: any, entity: string): any?
        return if entity == self.ped then body() else frame(self, entity)
    end
    -- By how the bone sits in a body that stands straight, where that is known (core/rests). Asked once for each object.
    prop.sparing, prop.own_frame = true, own_frame
    prop.kept_place = function(): (any, any)
        if prop.own_frame and prop.rest_for ~= nil and prop.fit ~= nil then
            local rest = prop.rest_for()
            if rest ~= nil then
                return prop:target(rest)
            end
        end
        if Host.rest_of == nil or prop.own_frame or prop.fit == nil or prop.rest_asked == prop.obj then
            return nil, nil
        end
        prop.rest_asked, prop.at_rest = prop.obj, false
        local rest = Host.rest_of(prop.ped, prop.bone, frame(prop, prop.obj), body())
        if rest == nil then
            return nil, nil
        end
        prop.at_rest = true
        return prop:target(rest)
    end
    prop.keep = function(self: any)
        self.kept = true
    end
end

-- For one with `spec.body` that is worn: how many metres and degrees it is from where it should be, or nil.
function Host.worn_off(prop: any): (number?, number?)
    if prop.stage ~= "worn" or type(prop.frame) ~= "function" or prop.obj == nil then
        return nil, nil
    end
    local now, body = prop:frame(prop.obj), prop:frame(prop.ped)
    if now == nil or body == nil then
        return nil, nil
    end
    local where, axes = prop:target(body)
    local same = 0.0
    for row = 1, 3 do
        for column = 1, 3 do
            same += now.m[row][column] * axes[row][column]
        end
    end
    local x, y, z = now.o[1] - where[1], now.o[2] - where[2], now.o[3] - where[3]
    return math.sqrt(x * x + y * y + z * z), math.deg(math.acos(math.clamp((same - 1) / 2, -1, 1)))
end

-- For the same: where it is on its bone, and where it would be when it was lined up with the body as that is now. Nil when this
-- VISE does not tell.
function Host.worn_places(prop: any): (any, any)
    if prop.stage ~= "worn" or prop.obj == nil or prop.off_b == nil or prop.loc == nil or type(prop.look_from) ~= "function" or type(prop.pin_at) ~= "function" then
        return nil, nil
    end
    local now, body = prop:frame(prop.obj), prop:frame(prop.ped)
    if now == nil or body == nil then
        return nil, nil
    end
    local off, loc = prop.off_b, prop.loc
    local back = { { loc[1][1], loc[2][1], loc[3][1] }, { loc[1][2], loc[2][2], loc[3][2] }, { loc[1][3], loc[2][3], loc[3][3] } }
    local m = times(now.m, back) -- the bone itself, from the one thing on it whose place is known
    local at = times(m, { { off[1] }, { off[2] }, { off[3] } })
    local to_off, to_loc = prop:look_from({ o = { now.o[1] - at[1][1], now.o[2] - at[2][1], now.o[3] - at[3][1] }, m = m }, body)
    return { off = off, loc = loc }, { off = to_off, loc = to_loc }
end

-- Moves it along between two such places, `t` from 0 to 1.
function Host.wear_between(prop: any, from: any, to: any, t: number)
    local off, loc = {}, {}
    for i = 1, 3 do
        off[i] = from.off[i] + (to.off[i] - from.off[i]) * t
        loc[i] = {}
        for k = 1, 3 do
            loc[i][k] = from.loc[i][k] + (to.loc[i][k] - from.loc[i][k]) * t
        end
    end
    local at, turned = require("body_prop")._math.middle_of({ { off = off, loc = loc } })
    prop:pin_at(at, turned)
end

-- Puts it on again from the start, on this bone.
function Host.wear_again(prop: any, bone: number?)
    prop.bone = bone or prop.bone
    prop.looks, prop.look_s, prop.kept, prop.rest_asked = {}, 0, false, nil
    if prop:pin({ 0, 0, 0 }, { 0, 0, 0 }, 2) then
        prop.stage = "zero"
    end
end

-- With `spec.head` it goes on that bone, which need not be the head, and `spec.is_straight` tells whether the body stands straight now.
Host.rest_of = nil :: any -- set by core/rests

function Host.new_worn_prop(spec: any): any
    local prop = require("body_prop").new(spec)
    prop.only_worn = true
    for _, model in spec.models do
        local ours = false
        for _, start in Host.ONLY_WORN do
            ours = ours or string.find(model, start) ~= nil
        end
        prop.only_worn = prop.only_worn and ours
    end
    local drop = prop.drop
    if type(drop) == "function" then
        prop.drop = function(self: any, handle: string)
            Host.worn_deleted += 1
            drop(self, handle)
        end
    end
    if spec.head ~= nil and type(prop.target) == "function" then
        prop.want_bone = spec.head
        on_the_head(prop, spec.head, spec.is_straight)
    elseif spec.body ~= nil then
        on_the_body(prop, spec.body, spec.own_frame) -- own_frame: `body` gives something else than the trunk
    end
    local pick = prop.pick_bone
    if type(pick) == "function" then
        prop.pick_bone = function(self: any, ...: any): ...any
            if bones_looked_for then
                self.bone_fresh = false -- it notes that it has looked before it looks
                error(NOT_NOW, 0)
            end
            bones_looked_for = true
            return pick(self, ...)
        end
    end
    return prop
end

-- For anything else that goes through all the bones of a body: false when somebody has in this frame.
function Host.may_search_bones(): boolean
    if bones_looked_for then
        return false
    end
    bones_looked_for = true
    return true
end

-- Whether nothing that was asked for can still come. VISE forgets a request after 300 seconds by itself.
function Host.is_tidy(prop: any): boolean
    return (type(prop.asked) ~= "table" or #prop.asked == 0) and (type(prop.leftover) ~= "table" or #prop.leftover == 0)
end

-- Call every frame. False when it broke, and why. A wound that is on hangs there by itself, so it is only looked after a few times a second.
local CARE_EVERY = 0.25
local let_go = 0
Host.worn_asked, Host.worn_deleted = 0, 0 -- for the log. Those that go with their body are in neither.

-- What was asked for and comes when nobody wants it any more falls to the street at once. VISE looks for it once a second and only
-- 10 cm around where it was asked for, so it was never found and stayed in the game for good. So it is looked for in every frame,
-- and what slipped through all the same is looked for further around. Only models that nothing but bodies wear: a hat may be a
-- thing that belongs in the street.
local FELL_WITHIN, FELL_AFTER, FELL_EVERY = 3.0, 1.0, 1.0 -- metres, seconds
Host.ONLY_WORN = { "^gto_torn_", "^gto_belly_", "^gto_bone_", "^gto_gut_link", "^gto_chest_hole" }
local open_asks: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any -- of those that still want what they asked for
Host.worn_found = 0

local function is_open(prop: any): boolean
    return type(prop.asked) == "table" and #prop.asked > 0
end

local function look_where_it_fell(prop: any)
    if not prop.only_worn or (prop.clock or 0) < (prop.fell_at or 0) then
        return
    end
    prop.fell_at = prop.clock + FELL_EVERY
    for i = #prop.asked, 1, -1 do
        local ask, taken = prop.asked[i], prop.clock - prop.asked[i].t < FELL_AFTER
        for other in open_asks do -- it may be somebody else's, who has yet to find it
            if other ~= prop and not taken then
                for _, their in other.asked do
                    taken = taken or their.model == ask.model and math.abs(their.at[1] - ask.at[1]) + math.abs(their.at[2] - ask.at[2]) < 3 * FELL_WITHIN
                end
            end
        end
        local handle = if taken then nil else prop:find(ask.at, FELL_WITHIN, ask.model)
        if handle ~= nil and handle ~= prop.obj then
            prop:drop(handle)
            table.remove(prop.asked, i)
            Host.worn_found += 1
            if Host.worn_found <= 20 then
                Host.log(string.format("wounds: one that came too late had fallen down, taken away (%d so far)", Host.worn_found))
            end
        end
    end
end

function Host.update_worn_prop(prop: any, dt: number, wanted: boolean, ped: string): (boolean, string?)
    local open = is_open(prop)
    local spare = open and (not wanted or prop.obj ~= nil)
    if wanted and prop.sparing and prop.stage == "worn" and prop.kept and prop.ped == ped and not open then
        prop.owed = (prop.owed or 0) + dt
        if prop.owed < CARE_EVERY then
            return true, nil
        end
        dt, prop.owed = prop.owed, 0
        if not prop.watched and prop.obj ~= nil and type(prop.attached) == "function" and prop:exists(prop.obj) and not prop:attached(prop.obj, ped) then
            prop:pin_at(prop.off_b, prop.loc) -- the game let go of it, as it does when a limb comes off
            let_go += 1
            if let_go <= 10 then
                Host.log("wounds: the game let go of one that was on, so it is put on again")
            end
        end
    end
    local had, was = prop.obj, prop.stage
    if spare and type(prop.since_sweep) == "number" and (type(prop.leftover) ~= "table" or #prop.leftover == 0) then -- a second between two tries to delete
        prop.since_sweep = math.huge -- VISE looks right now, not once a second
    end
    local fine, problem = pcall(prop.update, prop, dt, wanted, ped)
    if spare and is_open(prop) then
        pcall(look_where_it_fell, prop)
    end
    open_asks[prop] = if wanted and prop.obj == nil and is_open(prop) then true else nil
    if was == "none" and prop.stage == "spawning" then
        Host.worn_asked += 1
    end
    if prop.obj ~= had then
        Host.moment()
    end
    if fine or problem == NOT_NOW then
        return true, nil
    end
    return false, tostring(problem)
end

-- "Press this button" on someone, with our own words. Nil when this VISE cannot.
local has_prompts, Prompts = pcall(require, "prompt_helpers")

function Host.new_prompt(ped: string, words: string): (number?, string?)
    if not has_prompts then
        return nil, "this VISE has no prompts"
    end
    local id, problem = Prompts.on(ped, words, 0, 0, 0.6)
    if problem ~= nil then
        Host.log("prompt: " .. tostring(problem))
    end
    return id, problem
end

-- The same at a place in the world.
function Host.has_place_prompts(): boolean
    return has_prompts and type(Prompts.at) == "function"
end

function Host.new_prompt_at(x: number, y: number, z: number, words: string): (number?, string?)
    if not has_prompts or type(Prompts.at) ~= "function" then
        return nil, "this VISE has no prompts for a place"
    end
    return Prompts.at(x, y, z, words)
end

-- Other words on it. False when that did not work.
function Host.prompt_text(id: number, words: string): boolean
    return type(Prompts.set_text) == "function" and Prompts.set_text(id, words) == true
end

-- One on the screen, wherever you look. Nil and why not when this VISE has none.
function Host.new_screen_prompt(words: string): (number?, string?)
    local ui = vise.gameui
    if type(ui) ~= "table" or type(ui.prompt) ~= "function" or type(ui.prompt_pressed) ~= "function" or type(ui.prompt_hide) ~= "function" then
        return nil, "this VISE has no prompts on the screen"
    end
    local ok, id, why = pcall(ui.prompt, words)
    if not ok or type(id) ~= "number" or id == 0 then
        return nil, tostring(if ok then why else id)
    end
    return id, nil
end

function Host.screen_prompt_pressed(id: number): boolean
    local ok, yes = pcall((vise.gameui :: any).prompt_pressed, id)
    return ok and yes == true
end

function Host.hide_screen_prompt(id: number)
    pcall((vise.gameui :: any).prompt_hide, id)
end

function Host.prompt_pressed(id: number): boolean
    return Prompts.pressed(id)
end

function Host.prompt_exists(id: number): boolean
    return Prompts.exists(id)
end

function Host.remove_prompt(id: number)
    Prompts.remove(id)
end

-- Puts a weapon in someone's hands. It arrives a few frames later. False when the game refused.
function Host.give_weapon(ped: string, weapon: number): boolean
    local ok, taken = pcall(vise.native.call, "VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", ped, weapon, 1)
    if not ok then
        Host.problem("could not give a weapon: " .. tostring(taken))
    end
    return ok and taken == 1
end

-- Our own plugin (native/gto-leans.c) bends bodies without VISE's poses, which VISE refuses as soon as another mod has got to the
-- game's pose before it. It is asked as soon as you stand in the city: it looks through the whole game then, which can halt it for
-- a sixth of a second, and nobody should notice that in a fight.
local LEANS, LEANS_SAYS = "gto.leans", "gto.leans.says"
local KINDS = { back = 0, neck = 1, aside = 2, jaw = 3, size = 4 }
local WAITS = 100 -- times asked without an answer until there is no such plugin
local leans: string? = nil
local waited = 0

Host.on_plugin(LEANS_SAYS, function(text: string)
    if text ~= leans then
        Host.log("bodies: our plugin says " .. text)
    end
    leans = text
end)

function Host.ask_leans()
    if leans == nil then
        leans = "asked"
        Host.tell_plugin(LEANS, "hello")
    end
end

-- The back or the neck forward, the neck to the right ("aside") or the jaw open by so many degrees, or the head so many times its
-- size, for a moment. True when it was done, nil while nobody knows yet whether it can be, and false when it can't.
local function lean(ped: string, what: string, much: number, ms: number): boolean?
    Host.ask_leans()
    if leans == "ready 1" then
        local hex = string.gsub(ped, ".", function(c)
            return string.format("%02x", string.byte(c))
        end)
        Host.tell_plugin(LEANS, string.format("set %s %d %d %d", hex, KINDS[what], math.round(much * 100), ms))
        return true
    elseif leans == "asked" and waited < WAITS then
        waited += 1
        return nil
    end
    return false
end

-- The same, with VISE when our plugin can't.
function Host.lean(ped: string, what: string, much: number, ms: number, with_vise: () -> (boolean, string?)): (boolean, string?)
    local done = lean(ped, what, much, ms)
    if done == true then
        return true, nil
    end
    local fine, problem = with_vise()
    return fine or done == nil, if done == nil then nil else problem
end

-- Holds a bone of somebody for a moment, as VISE's pose.set. 0.9.8 finds bones by their names only with the whole handle. Older ones
-- know nothing but its first half, as a number written out.
local function set_pose(ped: string, bone: string, how: any): (boolean, string?, boolean?)
    local ok, done, why = pcall(vise.anim.pose.set, ped, bone, how)
    if not ok then
        local handle = buffer.fromstring(ped)
        ok, done, why = pcall(vise.anim.pose.set, string.format("0x%08X%08X", buffer.readu32(handle, 4), buffer.readu32(handle, 0)), bone, how)
    end
    if ok and done == true then
        return true, nil
    end
    return false, tostring(if ok then why else done), not ok -- the last: it never will, whoever it is
end

-- Turns a bone this many degrees around its own axes, on top of what it is doing, for a moment. A body has one such
-- change at a time. False when it did not work; with a reason when it never will.
function Host.bend(ped: string, bone: string, x: number, y: number, z: number, ms: number): (boolean, string?)
    if vise.anim == nil or vise.anim.pose == nil then
        return false, "this VISE has no poses"
    end
    local turn = math.sqrt(x * x + y * y + z * z)
    if turn < 0.01 then
        return true, nil
    end
    local half = math.rad(turn) / 2
    local part = math.sin(half) / turn
    local fine, why, never = set_pose(ped, bone, { rot = { x = x * part, y = y * part, z = z * part, w = math.cos(half) }, additive = true, ttl = ms })
    return fine, if never then why else nil
end

-- The same for a turn about any line of its own, and for several bones. Angles in radians.
function Host.bend_about(ped: string, bones: { [string]: { line: { number }, angle: number } }, ms: number): (boolean, string?)
    if vise.anim == nil or vise.anim.pose == nil then
        return false, "this VISE has no poses"
    end
    for bone, turn in bones do
        local s = math.sin(turn.angle / 2)
        local fine, why = set_pose(ped, bone, { rot = { x = turn.line[1] * s, y = turn.line[2] * s, z = turn.line[3] * s, w = math.cos(turn.angle / 2) }, additive = true, ttl = ms })
        if not fine then
            return false, bone .. ": " .. tostring(why)
        end
    end
    return true, nil
end

-- The game's own movements, by the name of their file and of the clip in it. True once the file is loaded; ask again
-- until it is. Nil when this game does not have it.
function Host.clips_ready(file: string): boolean?
    if vise.anim == nil or vise.anim.play == nil then
        return nil
    end
    local ok, there = pcall(vise.anim.dict_exists, file)
    if not ok or there ~= true then
        return nil
    end
    pcall(vise.anim.request_dict, file)
    local fine, loaded = pcall(vise.anim.has_dict_loaded, file)
    return fine and loaded == true
end

function Host.drop_clips(file: string)
    if vise.anim ~= nil and vise.anim.release_dict ~= nil then
        pcall(vise.anim.release_dict, file)
    end
end

-- Has somebody do a movement. False and why when it did not work.
-- Once, and then it is over: a clip that kept its last frame could leave somebody standing there for good.
function Host.play_clip(ped: string, file: string, clip: string, blend_in: number, blend_out: number): (boolean, string?)
    local ok, result = pcall(vise.anim.play, ped, file, clip, { loop = false, hold_last_frame = false, blend_in = blend_in, blend_out = blend_out, rate = 1, upper_body = false, secondary = false, timeout = 5 })
    if not ok then
        return false, tostring(result)
    end
    local status = if type(result) == "table" then result.status else tostring(result)
    return status == "playing" or status == "queued", status
end

-- Has somebody do a movement as slowly as the game can, over and over, looking at nothing. Only for those nobody sees whole.
function Host.hold_clip(ped: string, file: string, clip: string): (boolean, string?)
    local ok, result = pcall(vise.anim.play, ped, file, clip, { loop = true, hold_last_frame = false, blend_in = 0.01, blend_out = 0.01, start_phase = 0.3, rate = 0.05, block_ik = true, ik_flags = 15, upper_body = false, secondary = false, timeout = 1 })
    if not ok then
        return false, tostring(result)
    end
    local status = if type(result) == "table" then result.status else tostring(result)
    return status == "playing" or status == "queued", status
end

-- Has somebody do a movement over and over until they are told something else.
function Host.loop_clip(ped: string, file: string, clip: string): (boolean, string?)
    local ok, result = pcall(vise.anim.play, ped, file, clip, { loop = true, hold_last_frame = false, blend_in = 0.2, blend_out = 0.2, start_phase = math.random() * 0.4 + 0.01, rate = 1, upper_body = false, secondary = false, timeout = 5 })
    if not ok then
        return false, tostring(result)
    end
    local status = if type(result) == "table" then result.status else tostring(result)
    return status == "playing" or status == "queued", status
end

function Host.clip_plays(ped: string, file: string, clip: string): boolean
    local ok, plays = pcall(vise.anim.is_playing, ped, file, clip, 3)
    return ok and plays == true
end

function Host.stop_clip(ped: string, file: string, clip: string, blend: number)
    pcall(vise.anim.stop, ped, file, clip, blend)
end

-- Makes someone's head this many times its size for a moment, so it has to be called again and again. False
-- when this VISE cannot, and why.
function Host.swell_head(ped: string, size: number, ms: number): (boolean, string?)
    return Host.lean(ped, "size", size, ms, function()
        if vise.anim == nil or vise.anim.pose == nil then
            return false, "this VISE has no poses"
        end
        return set_pose(ped, "skel_head", { scale = size, ttl = ms })
    end)
end

-- Sound ------------------------------------------------------------------------------------------

-- Once VISE has been told where your ears are, every sound has a place. The ones that should be the same wherever you
-- stand then have to be at your ears, and to come along with them.
local ears = { x = 0.0, y = 0.0, z = 0.0 }
local at_ears: { number } = {}
local placed: { number } = {}

local function still_playing(list: { number })
    for i = #list, 1, -1 do
        local ok, on = pcall(vise.audio.playing, list[i])
        if not ok or on ~= true then
            table.remove(list, i)
        end
    end
end

-- Call every frame. It only does something while a sound from Host.play_at is playing.
function Host.keep_ears()
    if #placed == 0 then
        return
    end
    still_playing(placed)
    still_playing(at_ears)
    local fine, x, y, z = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local turned, _, _, heading = pcall(vise.native.call, "CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if not fine or not turned or type(x) ~= "number" or type(heading) ~= "number" then
        return
    end
    ears.x, ears.y, ears.z = x, y, z
    pcall(vise.audio.listener, x, y, z, heading)
    for _, id in at_ears do
        pcall(vise.audio.move, id, x, y, z)
    end
end

local told: { [string]: boolean } = {}

-- One line in the log for every file, the first time: whether VISE played it, and how loud.
local function tell_first(path: string, played: boolean, volume: number)
    local name = string.match(path, "([^/]+)$") or path
    if not told[name] then
        told[name] = true
        Host.log(string.format("sound: %s %s, loudness %.2f", name, if played then "plays" else "does not play", volume))
    end
end

-- Plays a .wav from the package's assets, the same wherever you stand. False when it could not. Also returns its id.
function Host.play_sound(path: string, volume: number): (boolean, number?)
    local ok, id = pcall(vise.audio.play_at, path, ears.x, ears.y, ears.z, { volume = volume })
    if ok and id ~= nil then
        still_playing(at_ears)
        table.insert(at_ears, id)
    end
    tell_first(path, ok and id ~= nil, volume)
    return ok and id ~= nil, if ok then id else nil
end

-- Plays one at a place in the world: full volume up to `near` metres, nothing from `far`. Also returns what Host.move_sound
-- needs, when it has a place.
function Host.play_at(path: string, x: number, y: number, z: number, near: number, far: number, volume: number): (boolean, number?)
    if vise.audio.listener == nil then
        local away = math.sqrt((x - ears.x) ^ 2 + (y - ears.y) ^ 2 + (z - ears.z) ^ 2)
        return away < far and (Host.play_sound(path, volume * (1 - away / far))), nil
    end
    table.insert(placed, 0) -- so that the ears are where you are before it starts
    Host.keep_ears()
    local ok, id = pcall(vise.audio.play_at, path, x, y, z, { near = near, far = far, volume = volume })
    tell_first(path, ok and id ~= nil, volume)
    if ok and id ~= nil then
        table.insert(placed, id)
        return true, id
    end
    return false, nil
end

-- Takes a sound from Host.play_at along to another place.
function Host.move_sound(id: number, x: number, y: number, z: number)
    pcall(vise.audio.move, id, x, y, z)
end

function Host.stop_sound(id: number)
    pcall(vise.audio.stop, id)
end

-- Silences all that still plays.
function Host.hush()
    for _, list in { placed, at_ears } do
        for _, id in list do
            Host.stop_sound(id)
        end
        table.clear(list)
    end
end

-- Reads a sound without letting it be heard. The first time a file is opened can hold the game up for a tenth of a second.
function Host.read_sound(path: string)
    local ok, id = pcall(vise.audio.play_at, path, 0, 0, 0, { volume = 0 })
    if ok and id ~= nil then
        Host.stop_sound(id)
    end
end

function Host.sound_plays(id: number): boolean
    local ok, on = pcall(vise.audio.playing, id)
    return ok and on == true
end

-- Saved values and keys ---------------------------------------------------------------------------

function Host.load(key: string): any
    return Keep.load(key)
end

-- How the game counts the turn of something that is attached: this many for one radian. The worn props measure it.
function Host.attach_unit(): number
    local fit = vise.storage.get("body_prop_fit")
    return if type(fit) == "string" and string.find(fit, "deg", 1, true) ~= nil then 180 / math.pi else 1
end

-- Returns false when it was not saved. How it is kept, and what goes first when there is no room: keep.luau.
function Host.save(key: string, value: any): boolean
    return Keep.save(key, value)
end

Host.short_keys = Keep.short_keys

-- Every frame: writes what was saved since the last one.
Host.flush = Keep.flush

Host.asked = false -- a key or button that we look for was pressed; ui/notices.luau takes it back
local function noted(pressed: boolean): boolean
    Host.asked = Host.asked or pressed
    return pressed
end

function Host.key_pressed(key: string): boolean
    return noted(vise.input.just_pressed(key))
end

-- Some runners pass the arrow keys on as a D-pad too, and then one press would count twice, as two different things.
local function from_arrows(button: string): boolean
    local arrow = string.match(button, "^DPAD_(%a+)$")
    return arrow ~= nil and (vise.input.is_down(arrow) == true or vise.input.just_pressed(arrow) == true)
end

-- The same for a controller, with names such as "RB" and "DPAD_UP".
function Host.button_pressed(button: string): boolean
    return noted(vise.input.pad_just_pressed(button) == true and not from_arrows(button))
end

-- Only when VISE is sure. A runner can pass one off as an Xbox controller, and then this is false.
function Host.has_playstation_pad(): boolean
    local kind = if vise.input.pad_type ~= nil then vise.input.pad_type() else nil
    return kind == "dualsense" or kind == "dualshock"
end

function Host.has_xbox_pad(): boolean
    return vise.input.pad_type ~= nil and vise.input.pad_type() == "xbox"
end

-- What VISE knows of the controller, for the log.
function Host.controller(): string
    local words = {}
    for _, what in { "pad_connected", "pad_backend", "pad_type" } do
        local ask = (vise.input :: any)[what]
        local ok, answer = pcall(function()
            return if ask ~= nil then ask() else "not known"
        end)
        table.insert(words, what .. " " .. (if ok then tostring(answer) else "failed"))
    end
    return table.concat(words, ", ")
end

-- True for as long as it is held down.
function Host.key_held(key: string): boolean
    return vise.input.is_down(key) == true
end

function Host.button_held(button: string): boolean
    return vise.input.pad_is_down(button) == true and not from_arrows(button)
end

-- A stick, from -1 to 1: "LX", "LY", "RX" or "RY".
function Host.stick(axis: string): number
    local value = vise.input.pad_axis(axis)
    return if type(value) == "number" then value else 0
end

-- The time outside the game, in seconds since 1970, or nil when this VISE does not say.
function Host.clock(): number?
    if vise.time == nil then
        return nil
    end
    local ok, now = pcall(vise.time.now)
    return if ok and type(now) == "number" then now else nil
end

-- That time as words such as "May 7", the same everywhere in the world.
function Host.date(time: number): string
    local ok, words = pcall(vise.time.date, "!%b %d", time)
    return if ok and type(words) == "string" then words else "today"
end

-- The time on the clock of this computer, with the year first.
function Host.stamp(): string
    if vise.time == nil then
        return "no clock"
    end
    local ok, words = pcall(vise.time.date, "%Y-%m-%d %H:%M:%S")
    return if ok and type(words) == "string" then words else "no clock"
end

-- The version of VISE, as words.
function Host.vise_version(): string
    local ok, about = pcall(vise.version)
    return if ok and type(about) == "table" then tostring(about.version) else "unknown"
end

-- For the log: how many people and marks on the map are ours, and how many people, vehicles and objects the game has in
-- all, where this VISE can tell. Only from a tick.
function Host.counts(): { [string]: number }
    local out: { [string]: number } = { ours = 0, marks = 0 }
    for name, list in { ours = spawners, marks = trackers } do
        for _, one in list do
            local ok, many = pcall(one.count, one)
            out[name] += if ok and type(many) == "number" then many else 0
        end
    end
    for kind, name in { [0] = "people", [1] = "vehicles", [2] = "objects" } do
        local ok, many = pcall(vise.native.call, "VISE::_POOL_GET_COUNT", "i32->i32", kind)
        if ok and type(many) == "number" then
            out[name] = many
        end
    end
    return out
end

-- Whether VISE can say which car it has made.
local tracks: boolean? = nil
function Host.can_track(): boolean
    if tracks == nil then
        local all = true
        for _, name in { "VISE::_CREATE_VEHICLE_TRACKED", "VISE::_CREATE_RESULT", "VISE::_CREATE_RELEASE" } do
            local ok, there = pcall(vise.native.resolve, name)
            all = all and ok and there ~= nil
        end
        tracks = all
        Host.log(if all then "cars: VISE says which one it made" else "cars: VISE doesn't say which one it made, so they are looked for")
    end
    return tracks == true
end

-- What the scripts have cost since they were loaded: ticks and milliseconds of each, and the memory in KB. Ours too.
type Cost = { name: string, ticks: number, total_ms: number, memory_kb: number }
function Host.costs(): { Cost }
    local ok, about = pcall(function()
        return vise.perf.stats().scripts
    end)
    return if ok and type(about) == "table" then about else {}
end

-- Seconds of real time from some moment on, also while the game itself is slowed down.
function Host.seconds(): number?
    return if vise.time ~= nil and vise.time.clock ~= nil then vise.time.clock() else nil
end

-- Drawing -----------------------------------------------------------------------------------------

-- Simple text and boxes, for a screen that is 1080 high, from the top left: they grow with the screen, as the cards do.
-- Only from Host.on_draw or the "draw" event.
local SMALL = 13 -- the size of VISE's own text

local function grown(): number
    local ok, _, high = pcall(vise.ui.viewport_size)
    return if ok and type(high) == "number" and high > 0 then high / 1080 else 1
end

-- How wide the screen is on that scale.
function Host.screen_width(): number
    local ok, wide = pcall(vise.ui.viewport_size)
    return if ok and type(wide) == "number" and wide > 0 then wide / grown() else 1920
end

-- How wide a line of this size is.
function Host.text_width(text: string, size: number): number
    local scale = grown()
    local ok, wide = pcall(vise.ui.measure_text_px, text, size * scale, 1)
    return if ok and type(wide) == "number" and wide > 0 then wide / scale else #text * size * 0.56
end

function Host.text(x: number, y: number, text: string, color: { number }, size: number?)
    local scale = grown()
    local r, g, b = color[1] / 255, color[2] / 255, color[3] / 255
    local ok, drawn = pcall(vise.ui.draw_text_px, x * scale, y * scale, text, (size or SMALL) * scale, r, g, b, 1.0, 1)
    if not ok or drawn ~= true then
        vise.ui.draw_text(x * scale, y * scale, text, r, g, b, 1.0)
    end
end

function Host.box(x: number, y: number, w: number, h: number, color: { number }, round: number)
    local scale = grown()
    vise.ui.draw_rect(x * scale, y * scale, w * scale, h * scale, color[1] / 255, color[2] / 255, color[3] / 255, 1.0, round * scale)
end

-- What the settings screen is drawn with, or nil when this VISE does not have it.
local has_kit, kit = pcall(require, "ui_kit")
if not has_kit then
    Host.problem("ui_kit is missing, so there is no settings panel: " .. tostring(kit))
end
Host.screens = (if has_kit then kit else nil) :: any

-- The page in the VISE Menu.
function Host.new_menu(): any
    return MenuBridge.new()
end

-- Last, because it writes to the log, and before anything asks for a saved value. The mod starts without them if it has to.
local fine, trouble = pcall(Keep.start, vise.storage, Host.log)
if not fine then
    Host.log("the saved values could not be read: " .. tostring(trouble))
end

return Host

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Where your bullets really landed on a zombie. For limbs.luau in the add-ons, which needs the exact spot.
--
-- What bullets.luau goes by is the line you look along. That is right when you aim, but not from the hip at somebody a
-- step away, nor for a shotgun, whose pellets spread and throw the body before anybody can look. The game itself keeps
-- the places for one frame, so it is asked for them. Where it does not say, the line you look along still counts.
--
-- Fires "landed" with the zombie and what was hit, or with nothing hit and true for the head by that line. What was hit
-- is worked out right away, because a body moves on until the event comes.

local Bodies = require("@/core/body_parts")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Rules = require("@/core/rules")
local Zombies = require("@/core/zombies")

local AFTER = 0.3 -- seconds from the shot in which a bullet lands
local WAIT = 0.1 -- and in which the game's word is waited for
local SAME = 0.15 -- the line you look along says nothing new this soon after the game's word
local NEAR = 1.4 -- metres from the middle of a body to a spot on it
local LOGGED = 40
local WIDER = 1.8 -- how much thicker a part is taken to be when a bullet landed on somebody but in none of them
local LINE_WIDER = 1.3 -- the same for the line you look along
local WATCHED, BESIDE, FURTHEST = 2, 1.0, 60 -- how many you look at, and metres from the line you look along, and along it
local BODY: Hit = { limb = nil, piece = 0 }
local SEARCHED = 2 -- bodies in one frame that are gone over piece by piece; for the others the line you look along counts

type Spot = Bodies.Spot
type Hit = Bodies.Hit
type Ball = Bodies.Ball
type Limb = Bodies.Limb
type Aimed = { ped: string, hit: Hit, at: number }
type Was = { ped: string, balls: { Ball } }
type Guess = { z: any, ped: string, head: boolean, hit: Hit, at: number }

local cfg = Rules.values
local guesses: { [any]: Guess } = {} -- by zombie
local aimed: { [any]: Aimed } = {} -- what the line you look along went through in your last shot
local told: { [any]: number } = {} -- when the game last said something about it
local until_at = -math.huge
local lines = 0
local searched = 0 -- in this frame
local was: { [any]: Was } = {} -- where the parts of those you look at were in the frame before
local place = buffer.create(16)

local function note(text: string)
    lines += 1
    if lines <= LOGGED then
        Host.log("landed: " .. text)
    end
end

-- Where your last bullet landed, on whatever that was. The game says so in the frame in which it does.
local function last_place(player: string): Spot?
    buffer.fill(place, 0, 0)
    if Game.call("WEAPON::GET_PED_LAST_WEAPON_IMPACT_COORD", "h,buf->b", player, place) ~= true then
        return nil
    end
    local x, y, z = buffer.readf32(place, 0), buffer.readf32(place, 4), buffer.readf32(place, 8)
    return if x == 0 and y == 0 and z == 0 then nil else { x = x, y = y, z = z }
end

local function in_ball(x: number, y: number, z: number, radius: number): boolean
    return Game.call("MISC::HAS_BULLET_IMPACTED_IN_AREA", "v3,f32,b,b->b", x, y, z, radius, true, false) == true
end

-- Which of these balls a bullet landed in.
local function touched(balls: { Ball }, wider: number): { Ball }
    local list = {}
    for _, ball in balls do
        if in_ball(ball.x, ball.y, ball.z, if ball.limb ~= nil then ball.radius * wider else ball.radius) then
            table.insert(list, ball)
        end
    end
    return list
end

-- Of what was touched, the one part that was touched most. Nothing when one landed in the body itself.
local function most_touched(list: { Ball }): Hit?
    local times: { [Limb]: number } = {}
    local best: Ball? = nil
    for _, ball in list do
        local limb = ball.limb
        if limb == nil then
            return nil
        end
        times[limb] = (times[limb] or 0) + 1
        if best == nil or times[limb] > times[best.limb :: Limb] then
            best = ball
        end
    end
    return if best ~= nil then { limb = best.limb, piece = best.piece } else nil
end

-- What the line you look along went through, by where the parts were just before the shot: a shotgun throws a body in the
-- same moment. Nothing when it passes by.
local function on_line(balls: { Ball }): Hit?
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    if cx == nil then
        return nil
    end
    local best: Ball?, nearest = nil, LINE_WIDER
    for _, ball in balls do
        local along = (ball.x - cx) * dx + (ball.y - cy) * dy + (ball.z - cz) * dz
        local off = Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, ball.x, ball.y, ball.z) / ball.radius
        if along > 0 and off < nearest then
            best, nearest = ball, off
        end
    end
    return if best ~= nil then { limb = best.limb, piece = best.piece } else nil
end

-- What bullets hit that landed on this one, when the game does not say where the last one did. That is what you aimed at.
-- When you aimed at nothing, the game is asked piece by piece. It is not exact: a shot in an ankle came back as one in the
-- body too.
local function search(z: any, bullets: number): ({ Hit }, string)
    local line = aimed[z]
    if line ~= nil and line.ped == z.ped and Game.now - line.at < WAIT then
        return { line.hit }, "by the line you look along"
    end
    local hits: { Hit } = {}
    local found: { [Limb]: boolean } = {}
    local now = touched(Bodies.balls(z.ped), 1)
    local trunk = false
    for _, ball in now do
        local limb = ball.limb
        if limb == nil then
            trunk = true
        elseif not found[limb] then
            local hit = Bodies.hit_at(z.ped, ball)
            if hit.limb ~= nil then
                found[hit.limb] = true
                table.insert(hits, hit)
                if bullets <= 1 then
                    break -- one bullet hits one thing
                end
            end
        end
    end
    if #hits > 0 then
        return hits, "by its parts"
    elseif trunk then
        return { BODY }, "by its parts"
    end
    local before = was[z]
    local hit = nil
    if before ~= nil and before.ped == z.ped then
        local then_ = touched(before.balls, 1)
        hit = most_touched(then_)
        if hit ~= nil then
            return { hit }, "by where its parts were"
        elseif #then_ > 0 then
            return { BODY }, "by where its parts were"
        end
    end
    hit = most_touched(touched(if before ~= nil then before.balls else Bodies.balls(z.ped), WIDER))
    return { hit or BODY }, if hit ~= nil then "close by" else "nowhere in it"
end

-- What has landed on this one in this frame.
local function look(z: any, last: Spot?): { Hit }?
    local count = Game.call("MISC::_GET_NUMBER_OF_BULLETS_IMPACTED_ENTITY", "h,b,b->i32", z.ped, true, false)
    local bullets = if type(count) == "number" then count else 0
    local hits: { Hit } = {}
    local how = "last place known"
    if last ~= nil then
        local x, y, height = Game.position(z.ped)
        if x ~= nil and Game.distance(x, y, height, last.x, last.y, last.z) < NEAR then
            local hit = Bodies.hit_at(z.ped, last)
            if bullets > 0 or hit.limb ~= nil then
                table.insert(hits, hit)
            end
        end
    end
    if bullets == 0 and #hits == 0 then
        return nil
    elseif bullets > 1 or #hits == 0 then -- a shotgun, or the last bullet went elsewhere: ask piece by piece
        if searched >= SEARCHED then
            return if #hits > 0 then hits else nil
        end
        searched += 1
        local more, by = search(z, bullets)
        how = if #hits > 0 then how .. " and " .. by else by
        for _, hit in more do
            table.insert(hits, hit)
        end
    end
    local names = {}
    for _, hit in hits do
        table.insert(names, if hit.limb ~= nil then hit.limb.name .. " " .. hit.piece else "body")
    end
    note(string.format("%d on one, %s: %s", bullets, how, table.concat(names, ", ")))
    return hits
end

local function wanted(z: any): boolean
    return z.gruesome and Game.exists(z.ped) and Bodies.may_break(z)
end

-- Remembers where the parts of those are that you look at: the nearest two around the middle of the screen.
local function remember()
    local cx, cy, cz, dx, dy, dz = Game.line_of_sight()
    local near: { { z: any, along: number } } = {}
    if cx ~= nil then
        for _, z in Zombies.list do
            local x, y, height = nil, 0.0, 0.0
            if z.gruesome and Game.exists(z.ped) then
                x, y, height = Game.position(z.ped)
            end
            if x ~= nil then
                local along = (x - cx) * dx + (y - cy) * dy + (height - cz) * dz
                if along > 0 and along < FURTHEST and Game.distance(cx + dx * along, cy + dy * along, cz + dz * along, x, y, height) < BESIDE + along * 0.02 then
                    table.insert(near, { z = z, along = along })
                end
            end
        end
    end
    table.sort(near, function(a, b)
        return a.along < b.along
    end)
    table.clear(was)
    for i = 1, math.min(WATCHED, #near) do
        local z = near[i].z
        if Bodies.may_break(z) then
            was[z] = { ped = z.ped, balls = Bodies.balls(z.ped) }
        end
    end
end

Events.on("struck", function(z, head, x, y, height)
    if not cfg.limbs or not wanted(z) then
        return
    end
    if guesses[z] == nil and Game.now - (told[z] or -math.huge) > SAME then
        guesses[z] = { z = z, ped = z.ped, head = head, hit = Bodies.hit_at(z.ped, { x = x, y = y, z = height }), at = Game.now }
    end
end)

Events.on("tick", function()
    if not cfg.limbs or cfg.blood ~= "Gory" or #Zombies.list == 0 then
        table.clear(guesses)
        table.clear(was)
        return
    end
    local player = Game.call("PLAYER::PLAYER_PED_ID", "->h")
    if not Game.exists(player) then
        return
    end
    if Game.call("PED::IS_PED_SHOOTING", "h->b", player) == true then
        until_at = Game.now + AFTER
        for z, before in was do
            local hit = if before.ped == z.ped then on_line(before.balls) else nil
            aimed[z] = if hit ~= nil then { ped = z.ped, hit = hit, at = Game.now } else nil
        end
    end
    if Game.now < until_at then
        local last = last_place(player)
        searched = 0
        for _, z in table.clone(Zombies.list) do
            local hits = if wanted(z) then look(z, last) else nil
            if hits ~= nil then
                -- The head is the other way round: what kills is decided by the line you look along, so that says it.
                local guess = guesses[z]
                local head = guess ~= nil and guess.head
                guesses[z] = nil
                told[z] = Game.now
                Events.fire("landed", z, if head then {} else hits, head)
            end
        end
    end
    remember()
    for z, guess in guesses do
        if Game.now - guess.at >= WAIT then
            guesses[z] = nil
            if guess.ped == z.ped and Game.exists(z.ped) then
                Events.fire("landed", z, if guess.head then {} else { guess.hit }, guess.head)
            end
        end
    end
end)

local function forget(z: any)
    guesses[z], aimed[z], told[z], was[z] = nil, nil, nil, nil
end
Events.on("died", forget)
Events.on("removed", forget)
Events.on("started", function()
    lines = 0
end)
Events.on("ended", function()
    table.clear(guesses)
    table.clear(aimed)
    table.clear(told)
    table.clear(was)
end)

return true

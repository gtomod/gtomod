-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Up to four games that hear each other: who is there, and words between them. What the words mean is up to whoever sends
-- them; Grand Theft Oxygen shows the others with it, and its modes can use it for whatever they share. The network itself is in
-- our plugin, gto-coop.asi. Nothing goes out and no port is open until somebody hosts or joins.
--
-- Two ways to send:
--   Link.share(channel, text)  how something is now. Only the newest one counts, so one that gets lost doesn't matter. Whoever
--                              joins later gets the newest of every channel at once, and so knows how a running game stands.
--   Link.tell(slot, text)      something that happened. Arrives once and in order. Without a slot it goes to everybody.
--
-- Slot 0 is the one who hosts. Texts are plain letters and numbers, up to 900 of them, without " and \.
-- Channel 0 is where a player is, 1 to 15 are free.

local Host = require("@/host")
local Meeting = require("@/meeting")
local Version = require("@/version")

local PLUGIN, SAYS = "gto.coop", "gto.coop.says"
local ANSWERS_IN = 3.0 -- seconds for the plugin
local ALL = 255
local WHY = {
    version = "They have another version of the mod",
    full = "That game is full",
    ["no answer"] = "Nobody answered. Are they hosting, with the port open in their router? They can also give you a code of 7 digits",
    house = "No answer. For LAN both PCs need the same network, and no VPN. Not in one home? Host: Internet or Cloudflare",
    closed = "The game was closed",
    no = "The host said no this time",
    out = "The host has sent you out of the game",
    code = "What you copied has no invite code in it. Copy it again",
    port = "The port is in use by another program",
    windows = "Windows gave no network",
    practice = "The pretend friend could not join",
    reply = "That is a reply code. It goes to the one who hosts",
    nobody = "No answer from outside. Is this PC online? Then try again",
    changes = "Your router uses another port for everybody, so this way can't work. Let your friend host",
    busy = "Still busy with the last try. Try again in a few seconds",
    digits = "No game has these digits now. Ask your friend for the ones they see at this moment",
    guesses = "Too many wrong codes. Try again in 10 minutes",
    meeting = "The meeting server didn't answer. Ask your friend for the long code: Connection help",
    recording = "There is no recording yet",
    replay = "The recording is over",
    plugin = "gto-coop.asi isn't loaded, so there is no playing together",
}

local NO_WAY = {
    none = "Your router didn't answer. END, Play, Co-op, Connection help: Try without the router",
    refused = "Your router won't open the way. END, Play, Co-op, Connection help: Try without the router",
    shared = "There is a second router before the internet. END, Play, Co-op, Connection help: Try without the router",
    nobody = WHY.nobody,
    changes = WHY.changes,
    busy = WHY.busy,
    windows = WHY.windows,
}

local NOT_ROUTER: { [string]: boolean } = { nobody = true, changes = true, busy = true, windows = true }

type Friend = { slot: number, name: string, newest: { [number]: string } }

local Link = {}

Link.now = 0.0 -- seconds
Link.state = "off" -- "asking" (the plugin), "joining", "hosting" or "guest"
Link.slot = 0 -- ours
Link.code = "" -- to invite others with
Link.digits = "" -- the short code, from the meeting server
Link.short = true -- the setting: use that server
Link.seeks = false -- the digits are on their way
Link.friends = {} :: { [number]: Friend }
Link.problem = "" -- why it ended
Link.friend = "" -- the saved friend we are joining
Link.lets_in = false -- hosting for real friends, not just the pretend one
Link.house = false -- the code we join with is for the same house
Link.invites = false -- the code works for friends now
Link.replies = false -- the code asks for a reply code
Link.reply = false -- ours is copied, and has to go to the host
Link.again = true -- the setting: look for the host again when the connection drops
Link.lost = false -- doing that
Link.stays = true -- the setting: friends stay in while a game stands still
Link.records = false -- the setting: friends' moves go into a file, see Link.record
Link.replays = false -- playing one of those
Link.asks = 1 -- the setting: whom the host is asked about before they come in. 0 nobody, 1 new ones, 2 everybody
Link.doors = {} :: { { id: number, name: string } } -- who waits for that now
Link.held = false -- we wait for it
Link.no_way = "" -- why friends can't get in from the internet

local handlers: { [string]: { (...any) -> () } } = {}
local finding, asking = false, false -- our address, and the router
local late = "" -- why it didn't work, until the digits are here or not
local wish = "" -- what to tell the plugin once it has answered
local asked_at = 0.0
local shared: { [number]: string } = {}
local heard: { string } = {} -- what the plugin said since the last frame

-- "joined" (slot, name), "left" (slot), "state" (slot, channel, text), "event" (slot, text), "ready", "over" (why),
-- "knows" (slot, key: they came in with it), "key" (slot, key), "kept" (whether for the same house, code), "id" (a random one),
-- "bot" (which, text), "code" (friends can come in with it), "around" (the same, but it needs a reply), "reply" (that is copied, for the host), "knocks"
-- "newest" (the version on GitHub, or "-"), "hosts" (a number that Link.look was given, their version),
-- "waits" (name) and "went" for somebody at the door, "held" when that is us,
-- and "no reply" (what the host copied was one, or not), "lost" (looking for the host again), "closed" (why they can't), "copied" and "named" (text)
function Link.on(what: string, fn: (...any) -> ())
    handlers[what] = handlers[what] or {}
    table.insert(handlers[what], fn)
end

local function fire(what: string, ...: any)
    for _, fn in handlers[what] or {} do
        local ok, problem = pcall(fn, ...)
        if not ok then
            Host.problem(string.format("'%s' failed: %s", what, tostring(problem)))
        end
    end
end

local function plain(text: string): string
    return (string.gsub(text, '[^ -~]', "?"):gsub('["\\]', "'"))
end

function Link.is_on(): boolean
    return Link.state == "hosting" or Link.state == "guest"
end

-- Whether this game is the one that runs what is shared, such as the zombies. Also when you play alone.
function Link.leads(): boolean
    return Link.state ~= "guest" and Link.state ~= "joining"
end

local function over(why: string)
    if Link.state == "off" then
        return
    end
    Link.state, Link.code, wish = "off", "", ""
    Link.digits, Link.seeks = "", false
    Link.invites, Link.no_way, Link.replies, Link.reply, Link.lost = false, "", false, false, false
    if Link.friend ~= "" and (why == "no answer" or why == "house") then
        Link.problem = Link.friend .. " didn't answer. If they are hosting, ask them for a new code"
    else
        Link.problem = WHY[why] or why
    end
    Link.friend, Link.lets_in, Link.replays = "", false, false
    Link.held = false
    table.clear(Link.doors)
    table.clear(shared)
    for slot in Link.friends do
        Link.friends[slot] = nil
        fire("left", slot)
    end
    Host.log("over, " .. why)
    fire("over", Link.problem)
end

local function start(text: string)
    if Link.state ~= "off" then
        Link.leave()
    end
    Link.state, Link.problem, wish, asked_at = "asking", "", text, Link.now
    table.clear(heard)
    Host.tell(PLUGIN, "hello")
end

local function who(name: string): string
    return string.format("%d%s %s", Version.number, Version.letter, plain(name))
end

-- With port 0 only this PC can join, for the pretend friend.
function Link.host(port: number, name: string)
    start(string.format("host %d %s", port, who(name)))
    Link.lets_in = port ~= 0
end

-- Whether there are codes of 7 digits.
function Link.has_digits(): boolean
    return Link.short and Meeting.server ~= ""
end

-- Asks the router to let friends in from the internet. "code" or "closed" follows.
-- With `find` the port counts as open: the code is made at once, with the address that two services see, whatever the router says.
function Link.open(find: boolean)
    Link.invites, Link.no_way, Link.replies = false, "", false
    finding, asking = find, true
    if find then
        Host.tell(PLUGIN, "find")
    end
    Host.tell(PLUGIN, "open")
end

-- The second choice: 7 digits from the meeting server, for friends who can't get in with the code. "digits" or "no digits" follows.
function Link.short_code()
    if Link.has_digits() then
        Link.seeks, Link.replies = true, false
        Host.tell(PLUGIN, "digits")
        Host.tell(PLUGIN, "find")
    end
end

-- Without the router: a code that asks for a reply. "around" or "closed" follows. And the reply that has been copied.
function Link.around()
    Link.no_way, Link.invites = "", false
    finding, asking = false, false
    Link.digits, Link.seeks = "", false
    Host.tell(PLUGIN, "around")
end
function Link.take_reply()
    Host.tell(PLUGIN, "reply")
end

-- The same when the port is forwarded by hand: with the internet address of this home, if it has been copied. Else that is asked for.
function Link.open_by_hand()
    Host.tell(PLUGIN, "address")
end

function Link.copy(long: boolean?)
    Host.tell(PLUGIN, if long then "copy long" else "copy")
end

-- What has been copied, as a name. "named" follows.
function Link.copied_name()
    Host.tell(PLUGIN, "name")
end

-- With "-" for the code the one that has been copied. `friend` is the name of a saved one.
function Link.join(code: string, name: string, friend: string?)
    local version = who(name)
    local at = string.find(version, " ") :: number
    start(string.format("join %s %s%s", string.sub(version, 1, at - 1), string.gsub(plain(code), " ", ""), string.sub(version, at)))
    Link.friend = friend or ""
end

-- For lib/friends.luau. While hosting: this key may come in, or with nil none; and makes one for somebody who is in. As a guest:
-- turns a key into a code for the host we are with.
function Link.may_join(key: string?)
    Host.tell(PLUGIN, "friend " .. (key or "-"))
end
function Link.make_key(slot: number)
    Host.tell(PLUGIN, "remember " .. slot)
end
function Link.make_id()
    Host.tell(PLUGIN, "id")
end
function Link.keep(key: string)
    Host.tell(PLUGIN, "keep " .. key)
end

-- Who knocks waits until the host has answered. Also in the middle of a game.
function Link.ask_first(whom: number)
    if Link.asks ~= whom then
        Link.asks = whom
        Host.tell(PLUGIN, "asks " .. whom)
    end
end
function Link.answer(at: number, yes: boolean)
    local one = table.remove(Link.doors, at)
    if one ~= nil then
        Host.log(if yes then "the host lets somebody in" else "the host says no to somebody")
        Host.tell(PLUGIN, (if yes then "let " else "deny ") .. one.id)
        fire("went")
    end
end
-- Out at once. They only come back when the host says yes.
function Link.send_out(slot: number)
    if Link.state == "hosting" and Link.friends[slot] ~= nil then
        Host.log("the host sends slot " .. slot .. " out")
        Host.tell(PLUGIN, "out " .. slot)
    end
end

-- Also in the middle of a game.
function Link.record(on: boolean)
    if Link.records ~= on then
        Link.records = on
        if Link.is_on() and not Link.replays then
            Host.tell(PLUGIN, if on then "record on" else "record off")
        end
    end
end

-- Whether we stay in touch with the others while our own game stands still, as in the pause menu. Also in the middle of a game.
function Link.stay(on: boolean)
    if Link.stays ~= on then
        Link.stays = on
        Host.tell(PLUGIN, if on then "pauses on" else "pauses off")
    end
end

-- The newest recording again, as if those friends were here. Without any network. `turned`: a game you hosted, the way a friend had it.
function Link.replay(turned: boolean?)
    start(if turned then "replay friend" else "replay")
    Link.replays = true
end

-- One question to GitHub. "newest" follows, once per game.
function Link.ask_newest()
    Host.tell(PLUGIN, "newest")
end

-- Asks whether the saved friend with this code hosts now. "hosts" follows if so. Without one: no more of that.
function Link.look(which: number?, code: string?)
    Host.tell(PLUGIN, if which ~= nil then string.format("look %d %s", which, code or "") else "look")
end

function Link.leave()
    if Link.state ~= "off" then
        Host.tell(PLUGIN, "stop")
        over("left")
        Link.problem = ""
    end
end

-- Somebody who isn't real joins your game, over the network of this PC.
function Link.practice()
    Host.tell(PLUGIN, "practice")
end

-- What the bots say and do, in the words of native/coop_bots.h. "bot" (which, text) is what they hear.
function Link.bot(text: string)
    if Link.state == "hosting" then
        Host.tell(PLUGIN, "bot " .. plain(text))
    end
end

-- The pretend friend stays where it is, or goes where you went.
function Link.mate_waits(on: boolean)
    Host.tell(PLUGIN, if on then "mate waits" else "mate follows")
end

-- To try things on: so many of 100 packets get lost, the others are this much late.
function Link.spoil(lost: number, late: number)
    Host.tell(PLUGIN, string.format("bad %d %d", lost, late))
end

function Link.share(channel: number, text: string)
    if shared[channel] ~= text then
        shared[channel] = text
        if Link.is_on() then
            Host.tell(PLUGIN, string.format("state %d %s", channel, plain(text)))
        end
    end
end

function Link.tell(slot: number?, text: string)
    if Link.is_on() then
        Host.tell(PLUGIN, string.format("event %d %s", slot or ALL, plain(text)))
    end
end

local function share_all()
    for channel, text in shared do
        Host.tell(PLUGIN, string.format("state %d %s", channel, plain(text)))
    end
end

local hear: (text: string) -> ()
function hear(text: string)
    local what, rest = string.match(text, "^(%S+) ?(.*)$")
    if what == "named" then
        fire("named", rest)
        return
    elseif what == "newest" then
        fire("newest", rest)
        return
    elseif what == "hosts" then
        local which, version = string.match(rest, "^(%d+) ?(.*)$")
        if which ~= nil and Link.state == "off" then
            fire("hosts", tonumber(which), version)
        end
        return
    elseif what == nil or Link.state == "off" then
        return
    end
    if Link.state == "asking" then
        if what == "ready" then
            Link.state = if string.sub(wish, 1, 4) == "host" or string.sub(wish, 1, 6) == "replay" then "asking" else "joining"
            Host.log("the plugin answers, " .. rest)
            local ask = wish
            wish = ""
            Host.tell(PLUGIN, "meet " .. if Link.has_digits() then Meeting.server else "-")
            Host.tell(PLUGIN, if Link.stays then "pauses on" else "pauses off")
            Host.tell(PLUGIN, "asks " .. Link.asks)
            Host.tell(PLUGIN, if Link.records then "record on" else "record off")
            Host.tell(PLUGIN, ask)
        elseif what == "hosting" then
            Link.state, Link.slot, Link.code = "hosting", 0, if rest == "here" then "" else rest
            Host.log("hosting") -- the code stays out of the log, which people post
            share_all()
            fire("ready")
        elseif what == "failed" or what == "over" then
            over(rest)
        elseif what == "in" and Link.replays then -- recorded as a guest
            Link.state = "joining"
            hear(text)
        end
        return
    end
    local slot, more = string.match(rest, "^(%d+) ?(.*)$")
    local from = tonumber(slot)
    if what == "bot" then
        fire("bot", from, more)
    elseif what == "over" or what == "failed" then
        if rest == "no answer" and Link.house then
            over("house")
        elseif rest == "practice" then
            Host.problem("" .. WHY.practice)
        else
            over(rest)
        end
    elseif what == "trying" then
        Link.house = rest == "house"
        Host.log("joining with a code for the " .. (if Link.house then "same house" else "internet"))
        fire("trying")
    elseif what == "code" then
        Link.code, Link.invites, Link.no_way, Link.replies = rest, true, "", false
        Host.log("open to the internet")
        fire("code")
    elseif what == "digits" then
        Link.digits, Link.seeks, Link.invites, Link.no_way = string.sub(rest, 1, 3) .. " " .. string.sub(rest, 4), false, true, ""
        Host.log("friends can come in with 7 digits")
        fire("digits")
    elseif what == "around" then
        Link.invites, Link.no_way, Link.replies = true, "", true
        Host.log("open without the router, with a reply code")
        fire("around")
    elseif what == "reply" then
        Link.reply = true
        Host.log("waiting for the host to take our reply code")
        fire("reply")
    elseif what == "held" then
        Link.held = true
        Host.log("the host is asked whether we may come in")
        fire("held")
    elseif what == "waits" and from ~= nil then
        table.insert(Link.doors, { id = from, name = string.sub(plain(more), 1, 24) })
        Host.log("somebody waits at the door")
        fire("waits", more)
    elseif what == "went" and from ~= nil then
        for i, one in Link.doors do
            if one.id == from then
                table.remove(Link.doors, i)
                fire("went")
                break
            end
        end
    elseif what == "knocks" then
        fire("knocks")
    elseif what == "no" and rest == "digits" then
        Link.seeks = false
        Host.log("the meeting server gave no digits")
        if late ~= "" and not Link.invites and not finding and not asking then
            Link.no_way = late
            fire("closed", late)
        end
        fire("no digits")
    elseif what == "no" and rest == "reply" then
        fire("no reply")
    elseif what == "lost" then
        if not Link.again then
            Host.tell(PLUGIN, "stop")
            over("closed")
            return
        end
        Host.log("the connection dropped, looking for the host again")
        for one in table.clone(Link.friends) do
            Link.friends[one] = nil
            fire("left", one)
        end
        Link.state, Link.lost = "joining", true
        fire("lost")
    elseif what == "closed" then
        Host.log("not open to the internet, " .. rest)
        if NOT_ROUTER[rest] then
            finding = false
        else
            asking = false
        end
        late = NO_WAY[rest] or rest
        if Link.invites or finding or asking or Link.seeks then -- there is a code, or there may be one yet
            return
        end
        Link.no_way = NO_WAY[rest] or rest
        fire("closed", Link.no_way)
    elseif what == "kept" then
        local where, code = string.match(rest, "^(%l+) (%S+)$")
        if code ~= nil then
            fire("kept", where == "house", code)
        end
    elseif what == "id" then
        fire("id", rest)
    elseif what == "copied" then
        fire("copied")
    elseif what == "full" then
        Host.problem("too much to send at once, something was left out")
    elseif from == nil then
        return
    elseif what == "in" then
        Link.state, Link.slot = "guest", from
        Link.lost, Link.reply, Link.held = false, false, false
        Host.log("in, slot " .. slot)
        Link.friend = ""
        share_all()
        fire("ready")
    elseif what == "knows" or what == "key" then
        fire(what, from, more)
    elseif what == "joined" then
        Link.friends[from] = { slot = from, name = more, newest = {} }
        Host.log("slot " .. slot .. " is here")
        fire("joined", from, more)
    elseif what == "left" then
        if Link.friends[from] ~= nil then
            Link.friends[from] = nil
            Host.log("slot " .. slot .. " has left")
            fire("left", from)
        end
    elseif what == "event" then
        fire("event", from, more)
    elseif what == "state" then
        local channel, how = string.match(more, "^(%d+) ?(.*)$")
        local friend = Link.friends[from]
        if friend ~= nil and channel ~= nil then
            friend.newest[tonumber(channel) :: number] = how
            fire("state", from, tonumber(channel), how)
        end
    end
end

-- It speaks whenever its frame comes, and what we do then may not be done outside of ours. So it waits here.
Host.hear(SAYS, function(text: any)
    if type(text) == "string" and #heard < 2000 and (Link.state ~= "off" or string.sub(text, 1, 6) == "named " or string.sub(text, 1, 7) == "newest " or string.sub(text, 1, 6) == "hosts ") then
        table.insert(heard, text)
    end
end)

function Link.tick()
    if #heard > 0 then
        local now = heard
        heard = {}
        for _, text in now do
            hear(text)
        end
    end
    if Link.state == "asking" and wish ~= "" and Link.now - asked_at > ANSWERS_IN then
        over("plugin")
    end
end

return Link

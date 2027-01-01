-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Friends you have played with, so that nobody needs a new code the next time. Kept on this PC only, in VISE's storage for this
-- mod, and never in the log. Both sides must want it.
--
-- The host gives everybody who comes in a key of their own, which stays good until either of the two forgets the other. The guest
-- keeps it together with the address that just worked. When that address changes, a new code brings a new key and replaces the
-- old one. Two words go between the games for it:
--   guest to host   "friends me <id>"          who is asking. The id is a random one and says nothing about anybody
--   host to guest   "friends key <key> <id>"   not when they came in with one that is still good

local Host = require("@/host")
local Link = require("@/link")

local MOST = 8
local SLOT = "coop_friend_"

export type Known = {
    id: string,
    name: string,
    code: string, -- to join them, "" when only they can join us
    house: boolean, -- that code only works in the same house
    key: string, -- they join us with it, "" when only we can join them
}

local Friends = {}

Friends.MOST = MOST
Friends.list = {} :: { Known } -- the one you played with last comes first
Friends.wanted = false -- the setting
Friends.on_saved = nil :: ((name: string) -> ())?

local me = ""
local by_slot: { [number]: string } = {} -- ids of those who are in our game now, by slot
local waits: { [number]: string } = {} -- ids of those for whom a key is being made
local host_id = "" -- of the one whose game we are in

local function is_id(text: any): boolean
    return type(text) == "string" and string.match(text, "^%w%w%w%w%w%w%w%w$") ~= nil
end
local is_key = is_id

local function load()
    local kept_me = Host.load("coop_me")
    me = if is_id(kept_me) then kept_me else ""
    for i = 1, MOST do
        local kept = Host.load(SLOT .. i)
        if type(kept) == "string" then
            local id, where, code, key, name = string.match(kept, "^(%w+) (%l+) (%S+) (%S+) (.+)$")
            if is_id(id) then
                table.insert(Friends.list, { id = id, name = name, code = if code == "-" then "" else code, house = where == "house", key = if is_key(key) then key else "" })
            end
        end
    end
end
load()

local function save()
    for i = 1, MOST do
        local f = Friends.list[i]
        Host.save(SLOT .. i, if f == nil then "" else string.format("%s %s %s %s %s", f.id, if f.house then "house" else "internet", if f.code == "" then "-" else f.code, if f.key == "" then "-" else f.key, f.name))
    end
end

-- Tells the plugin who may come in without a code.
function Friends.use()
    if Link.state == "hosting" then
        Link.may_join(nil)
        for _, f in if Friends.wanted then Friends.list else {} do
            if f.key ~= "" then
                Link.may_join(f.key)
            end
        end
    end
end

function Friends.find(id: string): Known?
    for _, f in Friends.list do
        if f.id == id then
            return f
        end
    end
    return nil
end

local function met(id: string, name: string): Known
    local f = Friends.find(id)
    if f == nil then
        f = { id = id, name = name, code = "", house = false, key = "" }
    else
        table.remove(Friends.list, table.find(Friends.list, f) :: number)
    end
    local one = f :: Known
    one.name = name
    table.insert(Friends.list, 1, one)
    while #Friends.list > MOST do
        table.remove(Friends.list)
    end
    return one
end

function Friends.forget(id: string)
    local f = Friends.find(id)
    if f ~= nil then
        table.remove(Friends.list, table.find(Friends.list, f) :: number)
        save()
        Friends.use()
        Host.log("a friend is forgotten")
    end
end

function Friends.forget_all()
    table.clear(Friends.list)
    save()
    Friends.use()
    Host.log("all friends are forgotten")
end

-- What to call them on a list: most people never pick a name, so those with the same one get a number.
function Friends.called(at: number): string
    local f = Friends.list[at]
    if f == nil then
        return ""
    end
    local same, which = 0, 0
    for i, other in Friends.list do
        if other.name == f.name then
            same += 1
            which = if i == at then same else which
        end
    end
    return if same > 1 then string.format("%s (%d)", f.name, which) else f.name
end

local function greet()
    if Friends.wanted and me ~= "" and Link.state == "guest" and Link.friends[0] ~= nil then
        Link.tell(0, "friends me " .. me)
    end
end

-- The plugin has good random numbers; ours could be the same on two PCs.
Link.on("ready", function()
    host_id = ""
    if me == "" then
        Link.make_id()
    end
end)
Link.on("id", function(id: string)
    if me == "" and is_id(id) then
        me = id
        Host.save("coop_me", me)
        greet()
    end
end)

-- Somebody came in with a key of ours. "joined" follows.
Link.on("knows", function(slot: number, key: string)
    for _, f in Friends.list do
        if f.key == key then
            by_slot[slot] = f.id
        end
    end
end)

Link.on("joined", function(slot: number, name: string)
    if Link.state == "guest" then
        if slot == 0 then
            greet()
        end
    elseif by_slot[slot] ~= nil then
        met(by_slot[slot], name)
        save()
    end
end)

Link.on("left", function(slot: number)
    by_slot[slot], waits[slot] = nil, nil
end)

-- True when the word was one of ours, which nobody else needs to hear.
function Friends.hear(slot: number, text: string): boolean
    if string.sub(text, 1, 8) ~= "friends " then
        return false
    end
    local words = string.split(text, " ")
    if not Friends.wanted then
        return true
    elseif words[2] == "me" and is_id(words[3]) and words[3] ~= me and me ~= "" and Link.state == "hosting" and Link.lets_in and by_slot[slot] == nil and waits[slot] == nil then
        waits[slot] = words[3]
        Link.make_key(slot)
    elseif words[2] == "key" and slot == 0 and Link.state == "guest" and is_key(words[3]) and is_id(words[4]) then
        host_id = words[4]
        Link.keep(words[3])
    end
    return true
end

Link.on("key", function(slot: number, key: string)
    local id, friend = waits[slot], Link.friends[slot]
    waits[slot] = nil
    if id == nil or friend == nil or not is_key(key) then
        return
    end
    by_slot[slot] = id
    met(id, friend.name).key = key
    save()
    Friends.use()
    Link.tell(slot, string.format("friends key %s %s", key, me))
    Host.log("slot " .. slot .. " can come back without a code")
end)

Link.on("kept", function(house: boolean, code: string)
    local friend = Link.friends[0]
    if host_id == "" or friend == nil then
        return
    end
    local f = met(host_id, friend.name)
    f.code, f.house = code, house
    save()
    Host.log("the host is saved, to join again without a code")
    if Friends.on_saved ~= nil then
        Friends.on_saved(friend.name)
    end
end)

return Friends

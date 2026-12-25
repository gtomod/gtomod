-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Add-on: when a game of ours kills you, the hospital still sends its bill, out of the money of your story. This gives
-- back what went missing between your last moments and the time you are up again, once, and never more than that.

local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined")("outbreak")
local Settings = require("@/core/settings")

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

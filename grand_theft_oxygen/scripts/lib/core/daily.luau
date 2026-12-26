-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The daily challenge: one mode with a goofy and a realistic mutator, worked out from the date, so that everyone in
-- the world plays the same one without anything going over the internet. A new one starts at midnight UTC.

local Events = require("@/core/events")
local Host = require("@/host")
local Mutators = require("@/core/mutators")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/joined_2")("core/outbreak")
local Score = require("@/core/joined_2")("core/score")
local Settings = require("@/core/settings")

local TAB = "Daily"
local DAY = 86400 -- seconds
local STAYS = 45.0 -- seconds the card stays up, for a screenshot
local YOURS = { Colors = true, Display = true, Keys = true, Options = true, Unlocks = true } -- tabs that are left the way you have them
local ALSO_YOURS = { look = true, marks = true }
local NOT_YOURS = { friend = true }

export type Challenge = {
    day: number, -- days since 1970
    mode: string,
    mutators: { { mutator: Mutators.Mutator, value: any } },
}

local Daily = {}

Daily.playing = nil :: Challenge?

local over: Challenge? = nil -- the one that has just ended, until its card is made
local last_card: any = nil

-- Numbers that look random, but are the same everywhere for the same day.
local function dice(day: number): (number) -> number
    local state = (day * 7919 + 104729) % 2147483647
    local function roll(sides: number): number
        state = state * 48271 % 2147483647
        return math.floor(state / 2147483647 * sides) + 1
    end
    for _ = 1, 4 do
        roll(2)
    end
    return roll
end

local function goes_with(m: Mutators.Mutator, mode: any, other: Mutators.Mutator?): boolean
    if type(mode.daily) == "table" and table.find(mode.daily, m.key) == nil then
        return false
    elseif m.daily_in ~= nil and table.find(m.daily_in, mode.name) == nil then
        return false
    end
    return other == nil or m.not_with ~= other.key and other.not_with ~= m.key
end

-- What there is to play on a day.
function Daily.challenge(day: number): Challenge?
    local roll = dice(day)
    local modes = {}
    for _, mode in Outbreak.modes do
        if mode.daily ~= false then
            table.insert(modes, mode)
        end
    end
    if #modes == 0 then
        return nil
    end
    local mode = modes[roll(#modes)]
    local picked = {}
    for _, set in { "Goofy", "Realistic" } do
        local fits = {}
        for _, m in Mutators.list do
            if m.set == set and goes_with(m, mode, if #picked > 0 then picked[1].mutator else nil) then
                table.insert(fits, m)
            end
        end
        if #fits > 0 then
            local m = fits[roll(#fits)]
            local options = if m.options ~= nil then m.options() else nil
            table.insert(picked, { mutator = m, value = if options ~= nil then options[1 + roll(#options - 1)] else true })
        end
    end
    return { day = day, mode = mode.name, mutators = picked }
end

local function today(): number?
    local now = Host.clock()
    return if now ~= nil then now // DAY else nil
end

local function title(entry: any): string
    return if entry.mutator.options ~= nil then entry.mutator.name .. " " .. entry.value else entry.mutator.name
end

-- The best score of a day, and how many days in a row you have played, that one included.
local function saved(day: number): (number, number)
    local words = Host.load("daily")
    if type(words) ~= "string" then
        return 0, 0
    end
    local on, best, streak = string.match(words, "^(%d+) (%d+) (%d+)$")
    if on == nil then
        return 0, 0
    elseif tonumber(on) == day then
        return tonumber(best) :: number, tonumber(streak) :: number
    end
    return 0, if tonumber(on) == day - 1 then tonumber(streak) :: number else 0
end

local function days(count: number): string
    return if count == 1 then "1 day" else string.format("%d days", count)
end

local function release()
    if Daily.playing ~= nil then
        over = Daily.playing
        Daily.playing = nil
        Settings.fix({})
    end
end

function Daily.play()
    if Outbreak.phase ~= "off" then
        Notices.say("End this one first")
        return
    end
    local day = today()
    local challenge = if day ~= nil then Daily.challenge(day) else nil
    if challenge == nil then
        Notices.say("There is no challenge, because the date is missing")
        return
    end
    local values: { [string]: any } = {}
    for _, item in Settings.items do
        if item.default ~= nil and (NOT_YOURS[item.key] or not (YOURS[item.tab] or ALSO_YOURS[item.key])) then
            values[item.key] = item.default
        end
    end
    values.mode = challenge.mode
    values.fog = "Off" -- it comes when it likes, which would not be the same for everyone
    values.color_power = 0 -- the colors are yours to pick, so they may not change the odds
    for _, entry in challenge.mutators do
        values[Mutators.setting(entry.mutator)] = entry.value
    end
    over = nil
    Daily.playing = challenge
    Settings.fix(values)
    Outbreak.toggle()
end

-- The card to share: the day, what was on, the score, and the first few numbers of the mode's own card.
local function make_card(challenge: Challenge, result: any)
    local before, streak = saved(challenge.day)
    if before == 0 then
        streak += 1 -- the first one today
    end
    local score = math.floor(Score.last)
    local best = math.max(before, score)
    if score > 0 then
        Host.save("daily", string.format("%d %d %d", challenge.day, best, streak))
    end
    local stats: { any } = { { "Score", score } }
    for _, entry in challenge.mutators do
        table.insert(stats, { entry.mutator.set, title(entry) })
    end
    table.insert(stats, { "Days in a row", if score > 0 then streak else math.max(streak - 1, 0) })
    for _, stat in result.stats do
        if #stats < 8 and stat[1] ~= "Score" and stat[1] ~= "Points earned" then
            table.insert(stats, stat)
        end
    end
    result.title = challenge.mode
    result.line = "The same for everyone. Can you beat it?"
    result.stats = stats
    result.best = tostring(best)
    result.best_label = "Your best today: "
    result.new_best = score > before
    result.uncounted = false
    result.tag = "DAILY CHALLENGE  " .. string.upper(Host.date(challenge.day * DAY))
    result.stays = STAYS
    last_card = result
    Host.log(string.format("daily challenge: day %d, %s, score %d", challenge.day, challenge.mode, score))
end

Events.on("tick", function()
    if Outbreak.phase == "off" then
        release() -- also when it never got going
    end
end)
Events.on("starting", function()
    over = nil
end)
Events.on("ended", release)
Events.on("result", function(result)
    if over ~= nil then
        make_card(over, result)
        over = nil
    end
end)
Events.on("unload", release)

local function live(key: string, label: string, help: string, text: (Challenge) -> string)
    Settings.info({
        tab = TAB,
        key = key,
        label = label,
        help = help,
        has_help = true,
        text = function()
            local day = today()
            local challenge = if day ~= nil then Daily.challenge(day) else nil
            return if challenge ~= nil then text(challenge) else "-"
        end,
    })
end

Settings.action({
    tab = TAB,
    key = "play_daily",
    label = "Play today's challenge",
    help = "Everyone in the world gets the same one, with the same numbers. Your own settings come back afterwards.",
    run = Daily.play,
    closes = true,
})
live("daily_mode", "Today", "The mode. A new challenge starts at midnight UTC.", function(challenge)
    return challenge.mode
end)
for i, set in { "Goofy", "Realistic" } do
    live("daily_twist_" .. i, set, "What is different about it today. Try it yourself under " .. set .. ".", function(challenge)
        for _, entry in challenge.mutators do
            if entry.mutator.set == set then
                return title(entry)
            end
        end
        return "Nothing"
    end)
end
live("daily_best", "Your best today", "Play as often as you like. The best one counts.", function(challenge)
    return tostring((saved(challenge.day)))
end)
live("daily_streak", "Days in a row", "Play at least once a day to keep it going.", function(challenge)
    local _, streak = saved(challenge.day)
    return days(streak)
end)
live("daily_next", "Next one in", "They change at midnight UTC.", function()
    local left = DAY - (Host.clock() :: number) % DAY
    return string.format("%d h %02d min", left // 3600, left % 3600 // 60)
end)
Settings.action({
    tab = TAB,
    key = "daily_card",
    label = "Show my card again",
    help = "The one from your last try since the game started. Take a screenshot to share it.",
    run = function()
        if last_card == nil then
            Notices.say("Play today's challenge first")
        else
            last_card.again = true
            Events.fire("show_card", last_card)
        end
    end,
    closes = true,
})

return Daily

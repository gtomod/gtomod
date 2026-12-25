-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- What you have to do to win. A mode says it with `goal`, and it shows large when the mode begins. A mode that goes on
-- after you have won calls Goal.win, and you pick whether you take the win or play on.

local Cue = require("@/ui/cue")
local Events = require("@/core/events")
local Game = require("@/core/game")
local Host = require("@/host")
local Notices = require("@/ui/notices")
local Outbreak = require("@/core/outbreak")
local Score = require("@/core/score")
local Settings = require("@/core/settings")
local Shop = require("@/ui/shop")

local ASK_ME, PLAY_ON, END_IT = "Ask me", "Play on", "End it"
local SAYS_AFTER = 1.0 -- seconds after the start
local SAYS_BY = 20.0 -- seconds; Outbreak only knows its goal once somebody has turned
local ASKS_AFTER = 3.0 -- seconds after the win, so that you see it first
local ENDS_AFTER = 4.0

Settings.switch({ tab = "Options", key = "goal_words", label = "Tell me the goal", help = "What you have to do to win, in large letters when a mode starts.", default = true })
Settings.choice({ tab = "Options", key = "after_win", label = "After a win", help = "In Rounds and as the zombie, you can keep playing for a better score.", default = ASK_ME, options = { ASK_ME, PLAY_ON, END_IT } })

local cfg = Settings.values
local Goal = {}

Goal.won = false -- in this game
Goal.won_at = "" -- how long that took

local says_at = math.huge
local asks_at, ends_at = math.huge, math.huge
local waiting = false -- for your answer
local why, on_take = "", nil :: (() -> ())?

-- True from the win until you have picked what comes next. Nothing should run out in the meantime.
function Goal.holding(): boolean
    return asks_at < math.huge or ends_at < math.huge or waiting
end

local function reset()
    if waiting then
        Shop.close()
    end
    says_at, asks_at, ends_at, waiting = math.huge, math.huge, math.huge, false
    on_take = nil
end

local function play_on()
    asks_at, waiting = math.huge, false
    Notices.say("You have won. Now see how far you get")
    Host.log("goal: playing on")
end

local function take()
    local fn = on_take
    reset()
    Host.log("goal: taking the win")
    if fn ~= nil then
        fn()
    end
end

-- Call when the goal is reached. Only the first time in a game counts. `key` is what unlocks.luau goes by, `words` what
-- you did, such as "Round 10 survived", and `finish` ends the mode as a win.
function Goal.win(key: string, words: string, finish: () -> ())
    if Goal.won then
        return
    end
    Goal.won, Goal.won_at = true, Score.time()
    why, on_take = words, finish
    Host.log(string.format("goal: won after %s, %s", Goal.won_at, words))
    Score.did(key)
    Cue.show("YOU WIN!", words, true, nil)
    if cfg.after_win == END_IT then
        ends_at = Game.now + ENDS_AFTER
    elseif cfg.after_win == ASK_ME then
        asks_at = Game.now + ASKS_AFTER
    else
        play_on()
    end
end

local function ask()
    asks_at = math.huge
    waiting = Shop.open({
        title = "You win!",
        fresh = true,
        items = {
            { name = "Play on", help = why .. ". Keep going for a better score. The win stays yours" },
            { name = "Take the win", help = why .. ". End it here, with your scorecard", take = true },
        },
        price = function()
            return ""
        end,
        buy = function(item)
            if item.take then
                take()
            else
                Shop.close()
                play_on()
            end
            return ""
        end,
    })
    if not waiting then
        play_on()
    end
end

Events.on("starting", function()
    reset()
    Goal.won, Goal.won_at = false, ""
end)
Events.on("started", function()
    if not Score.practice then -- a question or a stage is on the screen in a test run
        says_at = Game.now + SAYS_AFTER
    end
end)
Events.on("ended", reset)
Events.on("unload", reset)

Events.on("tick", function()
    if Outbreak.phase == "off" then
        return
    end
    if Game.now >= says_at and (Outbreak.phase ~= "searching" or Game.now >= says_at + SAYS_BY) then
        says_at = math.huge
        local mode = Outbreak.mode :: any
        local words = if mode ~= nil and mode.goal ~= nil and cfg.goal_words then mode.goal() else nil
        if words ~= nil then
            Cue.show("HOW TO WIN", words, true, nil)
        end
    end
    if Game.now >= ends_at then
        take()
    elseif Game.now >= asks_at then
        ask()
    elseif waiting and not Shop.is_open() then
        play_on() -- closed without an answer
    end
end)

return Goal

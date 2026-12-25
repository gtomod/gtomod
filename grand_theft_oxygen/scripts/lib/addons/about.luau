-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Who made this and where to find us, under Options, About. A game can't open a link, so they are short enough to type.

local Makers = require("@/makers")
local Settings = require("@/core/settings")

local LINES = {
    { "Made by", Makers },
    { "Discord", "discord.gg/hfgmspRxZB", "Tell us what broke and what you want next. Type it in your browser." },
    { "TikTok", "tiktok.com/@gtomod", "Our clips. Type it in your browser." },
    { "Version", require("@/version").number .. " (alpha 1.0)" },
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

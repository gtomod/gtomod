-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the add-ons that load, in this order. Take a line out to switch one off.
--
-- To add one, put its file in the addons folder and give it a line here. docs/ADDONS.md in the
-- project shows how to write one. An add-on that breaks is named in vise.log and skipped; the rest
-- of the mod carries on.

return {
    { name = "Kill limit", load = function() return require("@/addons/kill_limit") end },
    { name = "Stale air", load = function() return require("@/addons/stale_air") end },
    { name = "Nights", load = function() return require("@/core/joined_extras")("addons/nights") end },
    { name = "Noise", load = function() return require("@/core/joined_extras")("addons/noise") end },
    { name = "Fog", load = function() return require("@/core/joined_extras")("addons/fog") end },
    { name = "Windows", load = function() return require("@/addons/windows") end },
    { name = "Silly heads", load = function() return require("@/addons/silly_heads") end },
    { name = "Sick skin", load = function() return require("@/addons/sick_skin") end },
    { name = "Breath", load = function() return require("@/addons/breath") end },
    { name = "Runners' screams", load = function() return require("@/addons/scream") end },
    { name = "Tackles", load = function() return require("@/addons/tackles") end },
    { name = "Getting up", load = function() return require("@/addons/get_up") end },
    { name = "Bodies", load = function() return require("@/addons/bodies") end },
    { name = "Struggle sign", load = function() return require("@/addons/struggle_sign") end },
    { name = "Zombie voices", load = function() return require("@/addons/voices") end },
    { name = "Coughs", load = function() return require("@/core/joined_extras")("addons/coughs") end },
    { name = "Rising tip", load = function() return require("@/core/joined_extras")("addons/rising_tip") end },
    { name = "Bullets", load = function() return require("@/addons/bullets") end },
    { name = "Blood", load = function() return require("@/core/blood") end },
    { name = "Limbs", load = function() return require("@/addons/limbs") end },
    { name = "Guts", load = function() return require("@/addons/guts") end },
    { name = "Powers", load = function() return require("@/addons/powers") end },
    { name = "Police", load = function() return require("@/addons/police") end },
    { name = "Criminal profile", load = function() return require("@/addons/profile") end },
    { name = "Police radio", load = function() return require("@/addons/radio") end },
    { name = "Outbreak area", load = function() return require("@/addons/outbreak_area") end },
    { name = "Loaded message", load = function() return require("@/core/joined_extras")("addons/loaded_message") end },
    { name = "Missing characters note", load = function() return require("@/core/joined_extras")("addons/missing_note") end },
    { name = "Scorecards", load = function() return require("@/addons/scorecard") end },
    { name = "Health bars", load = function() return require("@/addons/health_bars") end },
    { name = "Map marks", load = function() return require("@/core/joined_extras")("addons/map_marks") end },
    { name = "Zombie finder", load = function() return require("@/core/joined_extras")("addons/finder") end },
    { name = "Hospital bill", load = function() return require("@/core/joined_extras")("addons/hospital_bill") end },
    { name = "God mode note", load = function() return require("@/core/joined_extras")("addons/god_mode_note") end },
    { name = "Krabby Karen", load = function() return require("@/addons/karen") end },
    { name = "Mutators", load = function() return require("@/core/mutators") end },
    { name = "Daily challenge", load = function() return require("@/core/daily") end },
    { name = "Photo mode", load = function() return require("@/core/photo") end },
    { name = "Unlocks", load = function() return require("@/core/joined_extras")("addons/unlocks") end },
    { name = "About", load = function() return require("@/core/joined_extras")("addons/about") end },
    { name = "Wardrobe", load = function() return require("@/core/joined_extras")("addons/wardrobe") end },
    { name = "Home", load = function() return require("@/core/joined_extras")("addons/home") end },
    { name = "Phone", load = function() return require("@/core/joined_extras")("addons/phone") end },
    { name = "Friends", load = function() return require("@/addons/friends") end },
}

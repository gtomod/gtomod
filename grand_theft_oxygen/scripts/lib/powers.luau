-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Grand Theft Oxygen: the special powers an evolved zombie can have. A kind picks one by its name here,
-- with `power` in kinds.luau.
--
-- To add one, put its file in the powers folder and give it a line here. What the file returns:
--
--   label     what the settings and the message call it
--   sound     a file in assets/sounds, played as the warning starts
--   reach     metres; it starts when its victim is this close
--   warn      seconds of warning, standing still
--   lasts     seconds it goes on for after that
--   rest      optional: seconds until it can do it again, whatever the settings say
--   needs     optional: "zombies" when it does something to those, so that the testing mode brings some; the
--             others get people to use it on
--   stopped   optional: why it cannot be used now, as text for the screen, or nil
--   warning   optional: (use, dt), every frame of the warning
--   start     optional: (use), as the warning ends
--   frame     optional: (use, into, dt), every frame while it lasts; return true to end it early
--
-- `use` has the zombie `z`, its `target`, where it stands (x, y, height), the way it faces (dx, dy), and
-- use.near(metres), use.hurt(ped, damage), use.throw(ped, x, y, up) and use.rest(seconds), for a longer rest. addons/powers.luau does the rest.

return {
    { name = "fire_burp", load = function() return require("@/core/joined_tricks")("powers/fire_burp") end },
    { name = "water_burst", load = function() return require("@/core/joined_tricks")("powers/water_burst") end },
    { name = "dust_cloud", load = function() return require("@/core/joined_tricks")("powers/dust_cloud") end },
    { name = "belly_bounce", load = function() return require("@/core/joined_tricks")("powers/belly_bounce") end },
    { name = "road_rage", load = function() return require("@/core/joined_tricks")("powers/road_rage") end },
    { name = "whistle", load = function() return require("@/core/joined_tricks")("powers/whistle") end },
    { name = "stomp", load = function() return require("@/core/joined_tricks")("powers/stomp") end },
    { name = "belly_slide", load = function() return require("@/core/joined_tricks")("powers/belly_slide") end },
}

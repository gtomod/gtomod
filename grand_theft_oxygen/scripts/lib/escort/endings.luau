-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The ways to get the cure into the air, easiest first. Each one is a file in this folder.
--
-- To add one, put its file here and give it a line. The file returns a table:
--
--   name, help  for the list you pick from
--   level       "Easy" and so on
--   bonus       points for pulling it off
--   start       (lab, player): when it is picked; `lab` has x, y and z. Return false when it cannot be done here
--   tick        (player), four times a second; return "done", or "failed" to fall back on the first one
--   died        (zombie, cause) (optional)
--   stop        however it ended (optional)
--   todo        () a few words for the scorecard
--   stat        () a line for it: { "Tank", "40%" }

return {
    require("@/escort/rooftop"),
    require("@/escort/crop_duster"),
    require("@/escort/factory"),
}

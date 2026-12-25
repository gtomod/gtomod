-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Everything the mod draws over the game goes through here, so that photo mode can clear it all away.

local Host = require("@/host")

local Stage = {}

Stage.clear = false -- true: nothing but the game itself, and what is part of the scene
Stage.card_ends = 0 -- how far down a card at the top left reaches, so that others stay below it. 0: there is none

-- Runs every frame while there is something to draw on. Only when Host.screens is there.
function Stage.hud(draw: () -> ())
    Host.screens.hud(function()
        if not Stage.clear then
            draw()
        end
    end)
end

return Stage

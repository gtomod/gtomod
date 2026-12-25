-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Words that must not run into what stands next to them.

local Host = require("@/host")

local UI = Host.screens

local Fit = {}

-- The size at which this text is no wider than the room there is, and never more than `size`.
-- The second is how wide the text comes out.
function Fit.size(text: string, size: number, face: string, room: number): (number, number)
    local wide = UI.draw.measure(text, size, face)
    if wide <= room then
        return size, wide
    end
    local fits = math.max(1, math.floor(size * room / wide))
    return fits, UI.draw.measure(text, fits, face)
end

return Fit

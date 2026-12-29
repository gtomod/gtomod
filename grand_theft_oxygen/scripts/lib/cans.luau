-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- The power-up cans that zombies leave behind in Rounds. To add one, give it a line here and say what it does in
-- core/drops.luau.
--
-- `lasts` is the setting with its seconds, for those that go on for a while.

return {
    { key = "can_oxygen", name = "Pure Oxygen", color = { 150, 240, 255 }, help = "A blast of clean air drops every zombie near you, for no points, and takes some of your infection." },
    { key = "can_glass", name = "Glass Lungs", color = { 236, 110, 235 }, lasts = "glass_seconds", help = "Any hit of yours kills for a while. Bosses only feel it more." },
    { key = "can_double", name = "Double Bubble", color = { 255, 201, 60 }, lasts = "double_seconds", help = "Kills are worth twice the points for a while." },
    { key = "can_refill", name = "Refill", color = { 255, 140, 60 }, help = "Tops up the ammo of the guns you have used, and those from Bob." },
    { key = "can_wind", name = "Second Wind", color = { 120, 232, 96 }, help = "All your health back, a full focus meter, and less infection." },
}

-- Grand Theft Oxygen, by The GTO Team. See the terms in LICENSE.
--
-- Bob the Dealer: who he is and what he sells. Everything about him is changed here, his name included.
--
-- He uses the character saved in VicePeds under his name (" Real" after it for the Base look). Until
-- that is installed, one of the game's own people stands in.
--
-- Each thing he sells needs a name, a price in points and a help text, and does one of two things.
--
-- `weapon` hands over one of the game's weapons. While the game goes on, its hits on zombies also do any of:
--   damage   this much extra health per hit
--   splash   this much damage to the other zombies within `reach` metres
--   knock    true: knocks the zombie over
--   slow     true: the zombie reels for a moment
-- `gun` says that it comes with ammo.
--
-- `group` is the page of the shop it is on, in the order in which they first come up here. Seven or eight on a page fit.
--
-- `rises` makes the price go up every round. Everything else gets dearer from round 6 on. Vending machines sell water
-- and food at the same price.
--
-- Only use weapons from VISE's own list (weapon_catalog.hpp of its menu), never a guessed number.
--
-- `does` runs a service from core/gear.luau: "ammo", "water", "food", "medicine",
-- "adrenaline", "armor", "plugs", "fan" or "breath".

return {
    name = "Bob the Dealer",
    stand_ins = { "s_m_x_aa_dockworker_00", "s_m_x_aa_constructionworker_00" },

    -- For when he comes along with you, which has to be unlocked.
    says = {
        idle = { "I do discounts for friends. Not today, though", "This raincoat? Zombies hate yellow. Probably", "You break it, you bought it", "I used to sell timeshares. This is nicer" },
        ride = { "Nice wheels. I'll give you forty bucks" },
        bitten = { "Hey! No free samples!", "That's coming out of somebody's deposit!" },
        down = { "All sales are final", "Tell them I was a good dealer" },
        up = { "Back in business", "I owe you one. Don't write that down" },
    },

    sells = {
        { group = "Guns", name = "Ammo", price = 300, does = "ammo", help = "Fills up the gun in your hands." },
        { group = "Guns", name = "Slightly Used Pistol", price = 500, weapon = 0x5875B5DC, gun = true, damage = 10, help = "One previous owner. He won't be needing it." },
        { group = "Guns", name = "Grandpa's Revolver", price = 700, weapon = 0x63900E61, gun = true, damage = 35, help = "Six shots, and each of them means it." },
        { group = "Guns", name = "The Loud One", price = 800, weapon = 0x29EB8AE0, gun = true, damage = 45, help = "The biggest pistol Bob could find. Says sorry to nobody." },
        { group = "Guns", name = "Spray and Pray SMG", price = 1500, weapon = 0x9B877501, gun = true, damage = 8, help = "Small, fast and not very picky." },
        { group = "Guns", name = "Brain Freeze SMG", price = 1800, weapon = 0x3B209582, gun = true, damage = 20, slow = true, help = "Every bullet slows them right down." },
        { group = "Guns", name = "Bullet Blender SMG", price = 2000, weapon = 0x78F78BAD, gun = true, damage = 25, help = "For when the line at Bob's gets too long." },
        { group = "Guns", name = "Deep Breath Shotgun", price = 2500, weapon = 0x73C0E6BD, gun = true, damage = 80, splash = 90, reach = 5, help = "Blasts clean air. Hits the whole pack, not just the one in front." },
        { group = "Guns", name = "Neighborhood Watch Rifle", price = 3000, weapon = 0x298D4E30, gun = true, damage = 45, help = "An assault rifle. The neighborhood has changed." },
        { group = "Guns", name = "Long Distance Breakup", price = 3500, weapon = 0x2F824957, gun = true, damage = 300, knock = true, help = "A sniper rifle. It's not you, it's them." },
        { group = "Health", name = "Bottle of Water", price = 150, does = "water", rises = true, help = "Fills up part of your focus. The price goes up every round." },
        { group = "Health", name = "Gas Station Burrito", price = 250, does = "food", rises = true, help = "Gives you back some health. Best not to ask how old it is. The price goes up every round." },
        { group = "Health", name = "Medication", price = 600, does = "medicine", help = "All of your health back. Bob is not a doctor." },
        { group = "Health", name = "Adrenaline", price = 750, does = "adrenaline", help = "For when it gets tight. Full focus, and for a while you never tire, no zombie can hold you and bites do half the damage." },
        { group = "Gear", name = "Body Armor", price = 2000, does = "armor", help = "Takes three quarters of the damage from zombies and half of the infection, until it is worn out. Buy it again to patch it up." },
        { group = "Gear", name = "Nose Plugs", price = 1000, does = "plugs", help = "They infect you half as much, and bites do half the damage, until the game is over." },
        { group = "Gear", name = "Dirt Nap Shovel", price = 800, weapon = 0xFB1F3128, damage = 90, knock = true, help = "One good swing puts any zombie on its back." },
        { group = "Gear", name = "Mint Condition Bat", price = 1200, weapon = 0xA856495A, damage = 70, splash = 60, reach = 3.5, help = "Every hit lets out a cloud of fresh mint. Zombies hate mint." },
        { group = "Gear", name = "Beach Fan", price = 500, does = "fan", help = "Stands where you put it down and blows clean air for 45 seconds. Zombies near it wither, and it drains your infection." },
        { group = "Gear", name = "Big Breath", price = 3000, does = "breath", help = "One huge gulp of pure oxygen. Every zombie near you drops, for no points." },
    },

    -- What he sells for good, for Bob Bucks, which every mode earns. A line needs a `key` that something in the mod asks
    -- for with Upgrades.level, a `mark` (one letter of its own, for the save; never change it), and the price of each level.
    --   each    what one level adds, in percent, or in points for "credit"
    --   starts  true: it is something you begin a game with
    --   gives   the gun for each level, one of those above
    keeps = {
        { key = "skin", mark = "s", name = "Thick Skin", prices = { 200, 400, 800 }, each = 10, help = "Zombies hurt you 10% less with every level." },
        { key = "stomach", mark = "i", name = "Strong Stomach", prices = { 250, 500, 1000 }, each = 8, help = "Hits infect you 8% less with every level. Years of gas station burritos." },
        { key = "shoes", mark = "r", name = "Good Sneakers", prices = { 300 }, help = "You never run out of breath in a game. Box not included." },
        { key = "can", mark = "c", name = "Emergency Can", prices = { 400, 1200 }, help = "Opens by itself when it is nearly over: half your health, and less infection. Once a game with every level." },
        { key = "gun", mark = "g", name = "Hand-Me-Down Gun", prices = { 150, 450, 900 }, starts = true, gives = { 0x5875B5DC, 0x9B877501, 0x73C0E6BD }, help = "Every game begins with a gun: the pistol, then the Spray and Pray SMG, then the Deep Breath Shotgun." },
        { key = "vest", mark = "v", name = "Hand-Me-Down Vest", prices = { 200, 400, 800 }, starts = true, help = "Every game begins with body armor: a third of it with every level." },
        { key = "credit", mark = "p", name = "Store Credit", prices = { 100, 200, 400, 800 }, each = 250, starts = true, help = "Rounds begins with 250 points more for every level." },
        { key = "discount", mark = "d", name = "Regular's Discount", prices = { 250, 500, 1000 }, each = 5, help = "Everything Bob sells for points costs 5% less with every level." },
        { key = "pantry", mark = "h", name = "Full Pantry", prices = { 150, 300, 600 }, starts = true, help = "More in your stash at every new base and new chapter in Holdout." },
    },
}

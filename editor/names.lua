-- The disc's names for what a card's numbers mean, as mod.json and the FM Editor write them.
local names = {
    types = {
        [0] = "Dragon", "Spellcaster", "Zombie", "Warrior", "Beast-Warrior", "Beast", "Winged Beast", "Fiend",
        "Fairy", "Insect", "Dinosaur", "Reptile", "Fish", "Sea Serpent", "Machine", "Thunder", "Aqua", "Pyro",
        "Rock", "Plant", "Magic", "Trap", "Ritual", "Equip",
    },
    attributes = {[0] = "Light", "Dark", "Earth", "Water", "Fire", "Wind"},
    stars = {
        [0] = "None", "Mars", "Jupiter", "Saturn", "Uranus", "Pluto", "Neptune", "Mercury", "Sun", "Moon", "Venus",
    },
    -- A card's frame: what the screen says, and what mod.json and the FM Editor write ("frame", cards.c frame_names).
    frames = {[0] = "By its type", "Gold (monster)", "Green (magic)", "Pink (trap)", "Blue (ritual)", "Purple", "Orange",
              "Its type's, never orange"},
    frame_words = {"Monster", "Magic", "Trap", "Ritual", "Purple", "Orange", "Type"},
    frame_colors = {"Gold", "Green", "Pink", "Blue"}, -- the first four by their color
    first_magic = 20, -- the types from here on are no monster's
    trap_type = 21,
    -- The traps that destroy an attacker, House of Adhesive Tape (681) to Widespread Ruin, by the highest ATK each stops on
    -- the disc (tables.c trap_threshold).
    attack_traps = {[681] = 500, [682] = 1000, [683] = 1500, [684] = 2000, [685] = 3000, [686] = 25500},
    equip_points = {[657] = 1000, default = 500}, -- what an equip adds on the disc: Megamorph, and every other
    equip_type = 23,  -- the type of an equip card
}
return names

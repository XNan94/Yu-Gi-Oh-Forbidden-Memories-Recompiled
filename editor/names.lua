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
    equip_type = 23,  -- the type of an equip card
}
return names

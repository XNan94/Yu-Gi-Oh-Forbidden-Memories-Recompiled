-- The game's numbers a mod may change: the mod's "limits" and the like, as src/pc/cards/tables.c reads them (read_limits,
-- read_values, read_life_points, read_chest_overflow, read_trap_thresholds, read_equip_default). What each is, its bounds, and
-- how one is read from a member of mod.json and put into it, the rest of the member as the file has it.
--
-- A field is {label =, path = where it is, game = the number with no mod, low =, high =, hint =}; `strict`: the game leaves a
-- number past the most out, where it holds the others at it; `from`: the paths that decide when this one says nothing, in turn.
-- A step of a path is a member's name, {card = n} or {duelist = n}: a member whose name names it, however it is written.
local Numbers = {}
local STAT, LIFE, CHIPS = 65535, 65535, 99999999

local START, STATS = {"limits", "life_points", "start"}, {"limits", "stats"}
local function limit(label, key, game, low, high, hint, more)
    local field = {label = label, path = type(key) == "table" and key or {"limits", key}, game = game, low = low, high = high, hint = hint}
    for name, value in pairs(more or {}) do field[name] = value end
    return field
end
local function within(section, name) return {"limits", section, name} end

local function prizes()
    local out = {}
    for i, rank in ipairs({"S", "A", "B", "C", "D"}) do
        out[i] = limit("Starchips for " .. rank, within("starchip_prize", rank), 6 - i, 0, 1000, "A win of that rank gives")
    end
    return out
end

local function traps(project)
    local out = {}
    for card = 681, 686 do
        if project:disc(card) and project:disc(card).name then
            out[#out + 1] = {label = project:disc(card).name, path = {"trap_thresholds", {card = card}}, strict = true,
                             game = project.names.attack_traps[card], low = 0, high = STAT, hint = "The highest ATK it stops"}
        end
    end
    return out
end

-- A duelist's own LP, after "all" of them: what a duel with it starts with, on your side and on its.
local function duelists(project)
    local out = {}
    local function add(name, who)
        for _, side in ipairs({"opponent", "player"}) do
            local field = limit(name .. (side == "player" and ": your LP" or ": its LP"),
                                {"limits", "life_points", "duelists", {duelist = who}, side}, 8000, 1, LIFE,
                                "What that duel starts with", {from = {within("life_points", side), START}})
            if who ~= "all" then table.insert(field.from, 1, {"limits", "life_points", "duelists", {duelist = "all"}, side}) end
            out[#out + 1] = field
        end
    end
    add("Every duelist", "all")
    for _, who in ipairs(project:opponent_list()) do add(project:opponent_name(who), who) end
    return out
end

Numbers.GROUPS = {
    {title = "Duel", fields = {
        limit("Starting LP", START, 8000, 1, LIFE, "Both sides, against the computer"),
        limit("Your starting LP", within("life_points", "player"), 8000, 1, LIFE, "Yours alone", {from = {START}}),
        limit("The computer's LP", within("life_points", "opponent"), 8000, 1, LIFE, "Its alone", {from = {START}}),
        limit("LP cap", within("life_points", "max"), nil, 1, LIFE, "Healing stops here; nothing said, at the start's"),
        limit("ATK and DEF cap", STATS, 9999, 0, STAT, "With every bonus"),
        limit("ATK cap", "attack", 9999, 0, STAT, "ATK alone", {from = {STATS}}),
        limit("DEF cap", "defense", 9999, 0, STAT, "DEF alone", {from = {STATS}}),
    }},
    {title = "LP by duelist", fields = duelists},
    {title = "Cards", fields = {
        limit("Swords of Revealing Light", "swords_turns", 3, 1, 9, "Turns with no attack"),
        limit("Crush Card", "crush_card", 1500, 0, STAT, "Destroys from this ATK up"),
        limit("Spellbinding Circle", "spellbinding_circle", 500, 0, 9999, "ATK and DEF taken off"),
        limit("Shadow Spell", "shadow_spell", 1000, 0, 9999, "ATK and DEF taken off"),
        {label = "Every equip adds", path = {"equip_bonus_default"}, game = 500, low = -32767, high = 32767, strict = true,
         hint = "Those with no bonus of their own; the game's Megamorph adds 1000"},
    }},
    {title = "Attack traps", fields = traps},
    {title = "Deck and chest", fields = {
        limit("Copies in a deck", "deck_copies", 3, 1, 40, "Build Deck allows"),
        limit("Copies in the chest", "chest", 250, 1, 255, "Kept of each card", {from = {{"chest_overflow", "limit"}}}),
        {label = "Starchips past them", path = {"chest_overflow", "starchips"}, game = 0, low = 0, high = 999999, strict = true,
         hint = "What each card won past those is worth"},
    }},
    {title = "Rewards", fields = {
        prizes()[1], prizes()[2], prizes()[3], prizes()[4], prizes()[5],
        limit("A new game's starchips", "new_game_starchips", 0, 0, CHIPS, "A new save has"),
        limit("Most starchips", "starchips", 999999, 0, CHIPS, "The save holds"),
        limit("Cards a win deals", "card_drops", nil, 1, 99, "In place of the player's Game > Card drops", {strict = true}),
    }},
    {title = "Rank", fields = {
        limit("Score at the start", within("rank_score", "start"), 50, 0, 99, "Below 50 is TEC", {strict = true}),
        limit("A win by Exodia", within("rank_score", "exodia"), 40, -99, 99, "Added to the score", {strict = true}),
        limit("A win by an empty deck", within("rank_score", "deck_out"), -40, -99, 99, "Added to the score", {strict = true}),
    }},
    {title = "Two players, records", fields = {
        limit("Starting LP", within("two_player", "start"), 8000, 1, LIFE, "The choice starts at"),
        limit("Most LP", within("two_player", "max"), 8000, 1, LIFE, "The highest to pick"),
        limit("LP step", within("two_player", "step"), 500, 1, LIFE, "Each press"),
        limit("Free Duel record", "free_duel_record", 999, 1, 32767, "Most wins and losses kept"),
        limit("Two player record", "two_player_record", 9999, 1, 65535, "Most wins and losses kept"),
    }},
}

function Numbers.fields(project, group)
    local fields = Numbers.GROUPS[group].fields
    return type(fields) == "function" and fields(project) or fields
end

local function is_object(value)
    local meta = type(value) == "table" and getmetatable(value)
    return type(value) == "table" and not (type(meta) == "table" and meta.__list)
end
local function letters(text) return (tostring(text):lower():gsub("[^a-z0-9]", "")) end

local function names_it(project, name, step)
    if step.card then return project:number_of(name) == step.card end
    if step.duelist == "all" then return letters(name) == "all" end
    return letters(name) ~= "all" and project:opponent_of(name) == step.duelist
end

-- The names of `t` that a step means, in the file's order: the game reads them all, and the last one that counts decides.
local function names_of(project, t, step)
    if type(step) == "string" then return t[step] ~= nil and {step} or {} end
    local out = {}
    for _, member in ipairs(project:members_in_order(t)) do
        if names_it(project, member[1], step) then out[#out + 1] = member[1] end
    end
    return out
end

-- A value that is a number where the game takes an object too: "life_points" is its "start", and a duelist's is its own LP.
local function short_for(path, depth)
    if path[depth] == "life_points" then return "start" end
    if type(path[depth]) == "table" and path[depth].duelist then return "opponent" end
end

local function taken(field, value)
    if math.type(value) ~= "integer" or value < field.low then return nil end
    if value <= field.high then return value end
    return not field.strict and field.high or nil
end

local function read(project, field, path, value, depth)
    if depth > #path then return taken(field, value) end
    if math.type(value) == "integer" and depth > 1 then
        return short_for(path, depth - 1) == path[depth] and taken(field, value) or nil
    end
    if not is_object(value) then return nil end
    local out
    for _, name in ipairs(names_of(project, value, path[depth])) do out = read(project, field, path, value[name], depth + 1) or out end
    return out
end

-- "chest_overflow" is taken whole or not at all (read_chest_overflow): one wrong member and the game uses neither.
local function refused(project, path)
    local chest = path[1] == "chest_overflow" and project:member("chest_overflow")
    if not is_object(chest) then return false end
    local copies, chips = chest.limit, chest.starchips
    return copies ~= nil and not (math.type(copies) == "integer" and copies >= 1 and copies <= 255) or
        chips ~= nil and not (math.type(chips) == "integer" and chips >= 0 and chips <= 999999)
end

-- The number a field has in the mod, and whether the mod says it there; nil and false where the game has none of its own.
function Numbers.get(project, field)
    local value = not refused(project, field.path) and read(project, field, field.path, project:member(field.path[1]), 2) or nil
    if value then return value, true end
    for _, path in ipairs(field.from or {}) do
        value = not refused(project, path) and read(project, field, path, project:member(path[1]), 2) or nil
        if value then return value, false end
    end
    return field.game, false
end

-- What a duel with that opponent starts with on a side ("player", "opponent"), where nothing closer to it says: its own LP, those
-- of "all", the side's and the start's (Tables_StartingLifePoints).
function Numbers.starting_life(project, who, side)
    local function of(duelist) return {"limits", "life_points", "duelists", {duelist = duelist}, side} end
    local from = {of("all"), within("life_points", side), START}
    return (Numbers.get(project, {path = of(who or "all"), game = 8000, low = 1, high = LIFE, from = from}))
end

local function name_for(project, step)
    if type(step) == "string" then return step end
    if step.card then return project:disc(step.card).name end
    return type(step.duelist) == "number" and project:stock_name(step.duelist) or step.duelist -- "all", or an identity
end

-- `value` with the field's number put in, or taken out (nil): a new value, nil when nothing is left of it.
local function change(project, path, value, depth, number)
    if depth > #path then return number end
    local short = short_for(path, depth - 1)
    if math.type(value) == "integer" and short then
        if path[depth] == short then return number end
        if number == nil then return value end
        value = setmetatable({[short] = value}, {__order = {short}})
    elseif not is_object(value) then
        if number == nil then return value end
        value = {}
    end
    local meta, out, order = getmetatable(value) or {}, {}, {}
    for _, name in ipairs(meta.__order or {}) do order[#order + 1] = name end
    for name, each in pairs(value) do out[name] = each end
    local names = names_of(project, value, path[depth])
    if number == nil then
        for _, name in ipairs(names) do out[name] = change(project, path, value[name], depth + 1, nil) end
    else
        local name = names[#names] or name_for(project, path[depth])
        if out[name] == nil then order[#order + 1] = name end
        out[name] = change(project, path, out[name], depth + 1, number)
    end
    -- The later values of a name written twice go with the change: the last one would decide.
    local again
    for at, each in pairs(meta.__again or {}) do
        local changed = false
        for _, name in ipairs(names) do changed = changed or meta.__order[at] == name end
        if not changed then
            again = again or {}
            again[at] = each
        end
    end
    if next(out) == nil then return nil end
    if short and next(out) == short and next(out, short) == nil and math.type(out[short]) == "integer" then return out[short] end
    return setmetatable(out, {__order = order, __null = meta.__null, __again = again})
end

-- Puts a number in the mod, or takes the mod's own out (nil).
function Numbers.set(project, field, number)
    if number then number = math.max(field.low, math.min(number, field.high)) end
    project:set_member(field.path[1], change(project, field.path, project:member(field.path[1]), 2, number))
end

return Numbers

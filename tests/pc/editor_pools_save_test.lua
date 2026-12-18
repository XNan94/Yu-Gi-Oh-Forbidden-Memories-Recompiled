-- The Drops and Decks tabs, end to end (tests/pc/editor_pools_save_test.c): random mod.json files, each opened by the
-- editor's project.lua, edited as the screen does, saved through the real C writer, and read again.
--
-- What the game makes of a file is worked out here from its text alone, by a reading of the rules of its own
-- (src/pc/cards/tables.c read_pool_table, read_pool, read_deck_entry, read_fixed_deck, apply and Tables_Scale;
-- duelists.c Duelists_Named): nothing of project.lua's is used for it.
--
--     memories_editor_pools_save_test editor/ tests/pc/editor_pools_save_test.lua [mods] [seed]
local folder, mods, first_seed = ...
local Project = dofile(folder .. "project.lua")
local Names = dofile(folder .. "names.lua")
local Pools = dofile(folder .. "pools.lua")
local MODS, SEED = tonumber(mods) or 150, tonumber(first_seed) or 1
local POOLS = {"pow", "bcd", "tec", "deck"}
local OPPONENTS = {1, 2, 3, 4} -- the ones the files and the edits are about; "all" reaches every one

-- --- JSON, in the file's order ---------------------------------------------
--
-- A value is {kind, value}: "object" has {{name, value}, ...} and "list" {value, ...}.

local function parse(text)
    local at = 1
    local value
    local function skip() at = text:find("[^ \t\r\n]", at) or #text + 1 end
    local function take(what)
        skip()
        assert(text:sub(at, at + #what - 1) == what, "JSON: " .. what .. " at " .. at .. " of " .. text)
        at = at + #what
    end
    local function next_is(what) skip() return text:sub(at, at + #what - 1) == what end
    local function quoted()
        take('"')
        local from = at
        at = text:find('"', at, true) + 1 -- the files here have no escapes
        return text:sub(from, at - 2)
    end
    function value()
        if next_is("{") or next_is("[") then
            local object = next_is("{")
            local close, out = object and "}" or "]", {}
            at = at + 1
            while not next_is(close) do
                if #out > 0 then take(",") end
                if object then
                    local name = quoted()
                    take(":")
                    out[#out + 1] = {name, value()}
                else
                    out[#out + 1] = value()
                end
            end
            take(close)
            return {object and "object" or "list", out}
        elseif next_is('"') then
            return {"text", quoted()}
        end
        for _, word in ipairs({"true", "false", "null"}) do
            if next_is(word) then take(word) return {word} end
        end
        local number = text:match("^-?%d+", at)
        assert(number, "JSON: a value at " .. at .. " of " .. text)
        at = at + #number
        return {"number", tonumber(number)}
    end
    return value()
end

-- A value as text, to compare two: every member, in its order.
local function canon(value)
    local kind, inner, out = value[1], value[2], {}
    if kind == "object" then
        for i, member in ipairs(inner) do out[i] = string.format("%q:", member[1]) .. canon(member[2]) end
        return "{" .. table.concat(out, ",") .. "}"
    elseif kind == "list" then
        for i, each in ipairs(inner) do out[i] = canon(each) end
        return "[" .. table.concat(out, ",") .. "]"
    end
    return kind .. ":" .. tostring(inner)
end

local function member(object, name) -- the first of the name (Json_Member)
    if not object or object[1] ~= "object" then return nil end
    for _, each in ipairs(object[2]) do if each[1] == name then return each[2] end end
    return nil
end

local function is_true(value) return value ~= nil and (value[1] == "true" or (value[1] == "number" and value[2] ~= 0)) end

-- --- the game's reading of a file ------------------------------------------

local function letters(text) return (text:lower():gsub("[^a-z0-9]", "")) end
local function is_all(name) return letters(name) == "all" end

local function opponent_named(name)
    if name:match("^%d+$") then
        local id = tonumber(name)
        return id >= 1 and id <= yfm.pools.count and id or nil
    end
    for id = 1, yfm.pools.count do
        if letters(yfm.pools.names[id]) == letters(name) then return id end
    end
    return nil
end

local SPELLINGS = {pow = "pow", sapow = "pow", bcd = "bcd", tec = "tec", satec = "tec"}
local function pool_named(name) return SPELLINGS[letters(name)] end

local function card_named(name) -- the harness's Cards_Named: "Card N" or the number
    local id = tonumber(name:match("^%d+$") or name:match("^Card (%d+)$"))
    return id and id >= 1 and id <= yfm.cards.count and id or nil
end

local function scale(weights, chosen, target)
    local sum, given, shares = 0, 0, {}
    for card in pairs(chosen) do sum = sum + (weights[card] or 0) end
    if sum == 0 then return target == 0 end
    for card in pairs(chosen) do
        if (weights[card] or 0) > 0 then
            local part = weights[card] * target
            weights[card] = part // sum
            given = given + weights[card]
            shares[#shares + 1] = {part % sum, card}
        end
    end
    table.sort(shares, function(a, b) if a[1] ~= b[1] then return a[1] > b[1] end return a[2] < b[2] end)
    for _, share in ipairs(shares) do
        if given >= target then break end
        weights[share[2]] = weights[share[2]] + 1
        given = given + 1
    end
    return true
end

local function applied(before, cards, replace, deck) -- the pool after an edit, or nil when the game refuses it
    local weights, listed, others, given, rest, out, count = {}, {}, {}, 0, 0, {}, 0
    if not replace then for card, weight in pairs(before) do weights[card] = weight end end
    for card, weight in pairs(cards) do weights[card], listed[card] = weight, true end
    for card, weight in pairs(weights) do
        if listed[card] then given = given + weight else others[card], rest = true, rest + weight end
    end
    if given >= 2048 or rest == 0 then
        for card in pairs(others) do weights[card] = nil end
        if not scale(weights, listed, 2048) or given == 0 then return nil end
    elseif not scale(weights, others, 2048 - given) then
        return nil
    end
    for card, weight in pairs(weights) do if weight ~= 0 then out[card], count = weight, count + 1 end end
    if deck and count < 14 then return nil end
    return out
end

local function read_pool(body) -- {cards, replace}, nil when the game takes nothing of it
    if body[1] ~= "object" then return nil end
    local cards, replace = {}, is_true(member(body, "replace"))
    for _, each in ipairs(body[2]) do
        local id = each[1] ~= "replace" and each[1] ~= "fixed" and card_named(each[1])
        if id and each[2][1] == "number" and each[2][2] >= 0 then cards[id] = math.min(each[2][2], 0xFFFF) end
    end
    if next(cards) == nil and not replace then return nil end
    return {cards, replace}
end

local function read_fixed(entry) -- its copies by card, nil when it is not 40
    local cards, total = {}, 0
    for _, each in ipairs(entry[2]) do
        local id = each[1] ~= "replace" and each[1] ~= "fixed" and card_named(each[1])
        if id and each[2][1] == "number" and each[2][2] >= 0 and each[2][2] <= 40 then
            total = total + each[2][2]
            if each[2][2] > 0 then cards[id] = (cards[id] or 0) + each[2][2] end
        end
    end
    return total == 40 and cards or nil
end

-- The pool the game deals an opponent, and whether that is a fixed deck; `others` leaves the opponent's own entries out.
local function game_pool(file, opponent, pool, others)
    local deck = pool == "deck"
    local now, fixed = yfm.pools.disc(opponent, pool), nil
    local table_ = member(file, deck and "decks" or "drops")
    local function apply(body)
        local edit = read_pool(body)
        if not edit then return end
        now = applied(now, edit[1], edit[2], deck) or now
    end
    for _, entry in ipairs(table_ and table_[2] or {}) do
        local all = is_all(entry[1])
        if (all or (opponent_named(entry[1]) == opponent and not others)) and entry[2][1] == "object" then
            if deck then
                local flag = member(entry[2], "fixed")
                if flag and flag[1] ~= "true" and flag[1] ~= "false" and flag[1] ~= "number" then -- left out
                elseif is_true(flag) then fixed = read_fixed(entry[2]) or fixed
                else apply(entry[2]) end
            else
                for _, each in ipairs(entry[2][2]) do if pool_named(each[1]) == pool then apply(each[2]) end end
            end
        end
    end
    return fixed or now, fixed ~= nil
end

-- --- random files -----------------------------------------------------------

local state
local function random(n) -- 1 to n
    state = (state * 48271) % 0x7FFFFFFF
    return state % n + 1
end
local function chance(percent) return random(100) <= percent end
local function pick(list) return list[random(#list)] end

local function card_text(opponent, pool)
    local id
    if chance(60) then
        local disc = {}
        for card in pairs(yfm.pools.disc(opponent, pool)) do disc[#disc + 1] = card end
        table.sort(disc)
        id = pick(disc)
    else
        id = random(722)
    end
    return id ~= 14 and chance(50) and "Card " .. id or tostring(id) -- 14 has 13's name in this disc
end

local function weight_text()
    if chance(5) then return pick({"-5", '"30"', "null", "true", "70000", "[4]"}) end
    return tostring(pick({0, 1, random(50), random(400), random(400), random(2048), 3000}))
end

local function body_text(opponent, pool)
    if chance(4) then return pick({"5", "null", '"x"', "[1, 2]", "{}"}) end
    local out = {}
    for _ = 1, random(4) do out[#out + 1] = string.format('"%s": %s', card_text(opponent, pool), weight_text()) end
    if chance(15) then out[#out + 1] = string.format('"New Card": %d', random(300)) end
    if chance(20) then
        table.insert(out, random(#out + 1), '"replace": ' .. pick({"true", "true", "true", "false", "1", "0", "null", '"true"'}))
    end
    if pool == "deck" and chance(40) then -- enough cards to be a deck of its own
        for i = 1, 14 + random(4) do out[#out + 1] = string.format('"%d": %d', 40 * i + random(30), random(200)) end
    end
    if pool == "deck" and chance(10) then out[#out + 1] = '"fixed": ' .. pick({"false", "0", "null", '"true"'}) end
    return "{" .. table.concat(out, ", ") .. "}"
end

local function fixed_text()
    local out, left = {'"fixed": ' .. pick({"true", "true", "1"})}, chance(70) and 40 or 39
    for i = 1, 14 do
        local copies = i == 14 and left or math.min(left, random(5))
        out[#out + 1] = string.format(i % 2 == 0 and '"Card %d": %d' or '"%d": %d', 30 * (i // random(2)) + random(3), copies)
        left = left - copies
    end
    return "{" .. table.concat(out, ", ") .. "}"
end

local function name_text(opponent)
    local name = yfm.pools.names[opponent]
    return pick({name, name, name, name:upper(), name:lower(), (name:gsub(" ", "-")), name .. "!", (name:gsub("^.", "%0\u{2013}")), tostring(opponent),
                 "0" .. opponent})
end

local function table_text(decks)
    local out = {}
    for _ = 1, random(7) - 1 do
        local opponent = pick(OPPONENTS)
        local name = name_text(opponent)
        if chance(22) then name = pick({"all", "all", "ALL", "A.l.l", "all\u{a0}"})
        elseif chance(10) then name = pick({"pools-mod:dark", "Nobody", " 1", "+1", "1.0", "99", "0"}) end
        local value
        if chance(4) then value = pick({"5", "null", '"x"', "[]", "[1]", "{}"})
        elseif decks then value = chance(12) and fixed_text() or body_text(opponent, "deck")
        else
            local pools = {}
            for _ = 1, random(4) do
                local pool = pick({"pow", "bcd", "tec"})
                local spelled = {pow = {"pow", "pow", "S/A-POW", "sa-pow", "S/A\u{2013}POW"}, bcd = {"bcd", "bcd", "B/C/D", "BCD"},
                                 tec = {"tec", "tec", "S/A-TEC", "Sa Tec"}}
                pools[#pools + 1] = string.format('"%s": %s', pick(spelled[pool]), body_text(opponent, pool))
            end
            if chance(10) then table.insert(pools, random(#pools + 1), '"note": ' .. pick({'"mine"', "{\"Card 1\": 5}"})) end
            value = "{" .. table.concat(pools, ", ") .. "}"
        end
        out[#out + 1] = string.format('"%s": %s', name, value)
    end
    return "{" .. table.concat(out, ", ") .. "}"
end

local function file_text()
    local out = {'"id": "pools-mod"', '"name": "Pools"'}
    if chance(90) then table.insert(out, random(#out + 1), '"drops": ' .. table_text(false)) end
    if chance(80) then table.insert(out, random(#out + 1), '"decks": ' .. table_text(true)) end
    if chance(30) then table.insert(out, random(#out + 1), '"mine": {"a": [1, {"b": null}]}') end
    return "{" .. table.concat(out, ", ") .. "}"
end

-- --- the checks ---------------------------------------------------------------

local pools = {count = yfm.pools.count, names = yfm.pools.names, apply = Pools.apply, edit_for = Pools.edit_for,
               same = Pools.same, scaled = Pools.scaled, disc = yfm.pools.disc}
local card_facts = {}
local cards = setmetatable({disc = function(id) -- the disc's cards do not change: read once for every project
    card_facts[id] = card_facts[id] or yfm.cards.disc(id)
    return card_facts[id]
end}, {__index = yfm.cards})
local function open()
    return Project.new(cards, Names, "pools-mod", "Pools", assert(yfm.project.read("pools-mod")), pools)
end

local counts, order = {}, {}
local function count(what)
    if not counts[what] then counts[what] = 0; order[#order + 1] = what end
    counts[what] = counts[what] + 1
end

local mod, log, text, steps -- what a failure prints
local function say(pool)
    local ids, out = {}, {}
    for card in pairs(pool) do ids[#ids + 1] = card end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    for i, card in ipairs(ids) do out[i] = card .. "=" .. tostring(pool[card]) end
    return "{" .. table.concat(out, " ") .. "}"
end
local function check(good, what, more)
    count(what)
    if good then return end
    error(string.format("mod %d: %s%s\n--- the file\n%s\n--- the steps\n%s\n--- the file now\n%s", mod, what,
                        more and ": " .. more or "", text, table.concat(log, "\n"), mod_read()), 0)
end
local function same_pool(a, b, what, where)
    check(Pools.same(a, b), what, where .. "\n  " .. say(a) .. "\n  " .. say(b))
end

local function every_pool(each)
    for _, opponent in ipairs({1, 2, 3, 4, 39}) do
        for _, pool in ipairs(POOLS) do each(opponent, pool, yfm.pools.names[opponent] .. " " .. pool) end
    end
end

-- The own entries of an opponent in a table of a file, {place, name, value}, and whether an "all" comes after the last.
local function own_entries(table_, opponent)
    local out, after = {}, false
    for at, entry in ipairs(table_ and table_[2] or {}) do
        if opponent_named(entry[1]) == opponent and not is_all(entry[1]) then out[#out + 1], after = {at, entry[1], entry[2]}, false
        elseif is_all(entry[1]) then after = true end
    end
    return out, after
end

-- What Save may change of the file: the edited pools of the edited opponents, and nothing else.
local function check_file(before, after, edited)
    local rest = {{}, {}}
    for i, file in ipairs({before, after}) do
        for _, each in ipairs(file[2]) do
            if each[1] ~= "drops" and each[1] ~= "decks" then table.insert(rest[i], each[1] .. canon(each[2])) end
        end
    end
    check(table.concat(rest[1], "\n") == table.concat(rest[2], "\n"), "the rest of the file is as it was")
    for _, name in ipairs({"drops", "decks"}) do
        local tables = {member(before, name), member(after, name)}
        local lists = {{}, {}}
        for i = 1, 2 do
            for _, entry in ipairs(tables[i] and tables[i][2] or {}) do
                local opponent = not is_all(entry[1]) and opponent_named(entry[1])
                if not (opponent and edited[name][opponent]) then
                    table.insert(lists[i], string.format("%q ", entry[1]) .. canon(entry[2]))
                end
            end
        end
        check(table.concat(lists[1], "\n") == table.concat(lists[2], "\n"), "the entries not edited are as they were, in order")
        for opponent, which in pairs(edited[name]) do
            local old, moves = own_entries(tables[1], opponent)
            local new = own_entries(tables[2], opponent)
            check(#new <= math.max(#old, 1), "an opponent gets one entry at most", yfm.pools.names[opponent])
            if #old == 0 then
                for _, entry in ipairs(new) do check(entry[2] == yfm.pools.names[opponent], "a new entry has the stock name") end
            end
            local kept, times = {{}, {}}, {}
            for i, list in ipairs({old, new}) do
                for _, entry in ipairs(list) do
                    if name == "decks" then
                        if i == 2 then times.deck = (times.deck or 0) + 1 end
                    else
                        for _, each in ipairs(entry[3][1] == "object" and entry[3][2] or {}) do
                            local pool = pool_named(each[1])
                            if i == 2 and pool and which[pool] then times[pool] = (times[pool] or 0) + 1 end
                            -- An entry that goes past an "all" has its other pools written anew.
                            if not (pool and (which[pool] or moves)) then
                                table.insert(kept[i], entry[2] .. "/" .. each[1] .. canon(each[2]))
                            end
                        end
                    end
                end
            end
            check(table.concat(kept[1], "\n") == table.concat(kept[2], "\n"), "an edited opponent's other members are as they were",
                  yfm.pools.names[opponent])
            for pool, n in pairs(times) do check(n == 1, "an edited pool is in the file once", yfm.pools.names[opponent] .. " " .. pool) end
        end
    end
end

-- The weight the file gives "New Card", a card the disc lacks, in a pool: the last one written, less what a "replace"
-- after it takes out; 0 for none.
local function unknown_card(file, opponent, pool)
    local weight, table_ = 0, member(file, pool == "deck" and "decks" or "drops")
    local function read(body)
        if body[1] ~= "object" then return end
        if is_true(member(body, "replace")) then weight = 0 end
        for _, each in ipairs(body[2]) do
            if each[1] == "New Card" and each[2][1] == "number" then weight = each[2][2] end
        end
    end
    for _, entry in ipairs(table_ and table_[2] or {}) do
        if (is_all(entry[1]) or opponent_named(entry[1]) == opponent) and entry[2][1] == "object" then
            local flag = member(entry[2], "fixed")
            if pool ~= "deck" then
                for _, each in ipairs(entry[2][2]) do if pool_named(each[1]) == pool then read(each[2]) end end
            elseif not flag or flag[1] == "false" or (flag[1] == "number" and flag[2] == 0) then
                read(entry[2])
            end
        end
    end
    return weight
end

local function run()
    text, log = file_text(), {}
    assert(mod_write(text))
    local file, p = parse(text), open()
    for round = 1, 3 do
        every_pool(function(opponent, pool, where)
            same_pool(p:pool(opponent, pool), (game_pool(file, opponent, pool)),
                      round == 1 and "a file opened shows what the game deals" or "the next edits start from what the game deals", where)
        end)
        check(not p:unsaved(), "nothing is unsaved before an edit")
        -- The edits: the weights set on a pool since it was opened or reset hold together, over what it was.
        local shown = {}
        for _ = 1, random(5) do
            local opponent, pool = pick(OPPONENTS), pick(POOLS)
            local key, where = opponent .. pool, yfm.pools.names[opponent] .. " " .. pool
            local now, fixed = game_pool(file, opponent, pool)
            local base = game_pool(file, opponent, pool, true)
            shown[key] = shown[key] or {from = now, set = {}, opponent = opponent, pool = pool}
            local edit = shown[key]
            if chance(20) then
                log[#log + 1] = where .. ": as on the disc"
                p:reset_pool(opponent, pool)
                edit.from, edit.set = yfm.pools.disc(opponent, pool), {}
                if not Pools.same(base, edit.from) then -- it has to be written, and the game scales what it reads
                    local chosen = {}
                    for card in pairs(edit.from) do chosen[card] = true end
                    scale(edit.from, chosen, 2048)
                end
            else
                local card = card_named(card_text(opponent, pool))
                if chance(30) and next(p:pool(opponent, pool)) then card = p:cards_of(p:pool(opponent, pool))[1] or card end
                local weight = pick({0, random(60), random(400), random(400), random(2047), 2048, 5000})
                log[#log + 1] = where .. ": card " .. card .. " = " .. weight
                if weight == 0 then p:take_out(opponent, pool, card) else p:set_weight(opponent, pool, card, weight) end
                edit.set[card] = weight
            end
            local want = edit.from
            if next(edit.set) then want = applied(edit.from, edit.set, false, pool == "deck") or edit.from end
            if fixed then want = now end -- a fixed deck the game uses is only shown
            edit.want = want
            same_pool(p:pool(opponent, pool), want, "an edit does what the game would", where)
        end
        local edited, differs = {drops = {}, decks = {}}, false
        for _, edit in pairs(shown) do
            local changed = not Pools.same(edit.want, (game_pool(file, edit.opponent, edit.pool)))
            differs = differs or changed
            if changed then
                local table_ = edited[edit.pool == "deck" and "decks" or "drops"]
                table_[edit.opponent] = table_[edit.opponent] or {}
                table_[edit.opponent][edit.pool] = true
            end
        end
        check(p:unsaved() == differs, "unsaved when a pool is not the file's, and only then")
        local before = {}
        every_pool(function(opponent, pool) before[opponent .. pool] = p:pool(opponent, pool) end)
        local was = file
        log[#log + 1] = "Save"
        local ok, why = p:save(yfm.project.save)
        check(ok, "the Save is made", tostring(why))
        file = parse(mod_read())
        local again = open()
        every_pool(function(opponent, pool, where)
            local want = before[opponent .. pool]
            same_pool((game_pool(file, opponent, pool)), want, "the game deals from the saved file what was shown", where)
            same_pool(p:pool(opponent, pool), want, "the Save changes nothing shown", where)
            same_pool(again:pool(opponent, pool), want, "the saved file opened again shows the same", where)
            check(p:fixed_why(opponent) == again:fixed_why(opponent) and p:deck_read_only(opponent) == again:deck_read_only(opponent),
                  "what is said of a fixed deck is the same", where)
        end)
        check(not p:unsaved() and not again:unsaved(), "nothing is unsaved after a Save")
        check_file(was, file, edited)
        every_pool(function(opponent, pool, where)
            check(unknown_card(file, opponent, pool) == unknown_card(was, opponent, pool), "a card the disc lacks has the weight it had",
                  where .. ": " .. unknown_card(was, opponent, pool) .. ", now " .. unknown_card(file, opponent, pool))
        end)
        if chance(50) then p = again; log[#log + 1] = "opened again" end
    end
end

for at = 1, MODS do
    mod = SEED + at - 1
    state = mod * 7919 + 1
    run()
end
for _, what in ipairs(order) do print(string.format("editor pools save: %6d checked: %s", counts[what], what)) end
print(string.format("editor pools save: %d mods, 3 saves each: the screen, the file and the game agree", MODS))

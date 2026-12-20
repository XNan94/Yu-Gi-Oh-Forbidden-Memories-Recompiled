-- The cards of the mod open: the disc's 722 on the left, the one chosen on the right.
return function(app)
    local ui, w, names = app.ui, app.w, app.names
    local Text = ui.include("card_text.lua")
    local Stars = ui.include("star_rules.lua")
    local effects = ui.include("effects.lua")(app) -- what a monster does on the field: panes of its own over the card's
    local search, rows, row = "", {}, 1
    local choosing = nil  -- the field whose value is being picked from a list, or the pane open: "more", "description", "notes"
    local asked = {}      -- what Choose was pressed for: asked.project and asked.part ("art" or "thumbnail")
    local typed = {}      -- a field as it is being typed, which may not be a value yet (an empty name)
    local screen = {}

    local CHOICES = {
        type = {title = "Type", names = names.types},
        attribute = {title = "Attribute", names = names.attributes},
        star1 = {title = "Guardian star 1", stars = true}, -- as the mod names them
        star2 = {title = "Guardian star 2", stars = true},
        frame = {title = "Frame", names = names.frames, pane = "more"}, -- picked from that pane, which it goes back to
    }
    CHOICES.effect = {title = "Plays as", list = function(id) return app.project:effects_for(id) end}
    local LIMITS = {attack = 5110, defense = 5110, level = 12, price = 999999}

    local function filter()
        local chosen = rows[row]
        rows, row = app.project:ranked(yfm.cards.count, function(id) return app.project:card(id).name end, search), 1
        for i, id in ipairs(rows) do if id == chosen then row = i end end
        w:scroll_to("cards", row)
    end

    function screen.shown()
        search, rows, row, choosing, typed = "", {}, 1, nil, {}
        effects.shut()
        filter()
        -- The first mod opened starts on the card the game showed, and the bar says which it is.
        -- A card a mod added is not on the disc: yfm.cards.disc has nothing for it, and the
        -- rows are then left at the first card.
        local card = app.start_card()
        local disc = card and card >= 1 and card <= yfm.cards.count and yfm.cards.disc(card)
        if disc then
            for i, id in ipairs(rows) do
                if id == card then row = i end
            end
            w:scroll_to("cards", row)
            app.message = disc.name .. " is on the screen: open or name a mod to change it."
        end
    end

    function screen.back()
        if effects.back() then return true end
        if not choosing then return false end
        local pane = (choosing == "description" or choosing == "notes" or choosing == "picture") and "more" or
            CHOICES[choosing] and CHOICES[choosing].pane
        choosing, typed = pane, {}
        return true
    end

    -- The chooser's answer, for the picture asked for: it may be of another card than the one shown by now.
    function screen.picture(e)
        if not app.project then return end
        local part, project = asked.part, asked.project
        asked = {}
        if project and project ~= app.project then -- of a mod that was left: not this one's, and not to stay there
            if e.path then
                ui.folder(project.folder)
                ui.drop_picture(e.path)
                ui.folder(app.project.folder)
            end
            return
        end
        if e.path then
            app.copies[#app.copies + 1] = {path = e.path} -- in the mod's folder already: main.lua settle_copies
            -- The name may be one a dropped picture had: what was kept of it to draw is let go.
            ui.folder()
            ui.folder(app.project.folder)
            if part then app.project:set_art(e.card, part, e.path) end
            app.message = ""
        elseif e.why then app.message = e.why end
    end

    local function value_name(list, value) return list[value] or tostring(value) end
    local function effect_name(id) return string.format("%03d  %s", id, app.project:disc(id).name) end

    -- The names of a choice, 0 to the last. A star the card has and the mod no longer declares is one of them too: out of the
    -- list, the first key pressed in it would give the card another.
    local function names_of(choice, value)
        if not choice.stars then return choice.names end
        local names = Stars.names(app.project)
        if math.type(value) == "integer" and value <= Stars.MOST then
            for star = #names + 1, value do names[star] = "Star " .. star .. " (not set)" end
        end
        return names
    end

    -- The rows of the list open: how many, the name of each, and the one the card has.
    local function choice_rows(id, card)
        local choice = CHOICES[choosing]
        if not choice.list then
            local list = names_of(choice, card[choosing])
            return #list + 1, function(i) return list[i - 1] end,
                math.type(card[choosing]) == "integer" and card[choosing] + 1 or nil
        end
        local list, at = choice.list(id), nil
        for i, value in ipairs(list) do if value == app.project:effect_of(id) then at = i end end
        return #list, function(i) return effect_name(list[i]) end, at
    end

    local function draw_choices(x, y, width, height, id, card)
        local choice = CHOICES[choosing]
        local button = ui.text_width("Cancel") + 24 * ui.unit
        w:label(x, y, width - button, choice.title, app.colors.text)
        w:button("cancel", x + width - button, y, button, "Cancel")
        y = y + w.row + 8 * ui.unit
        local count, name, at = choice_rows(id, card)
        w:list("choices", x, y, width, height - w.row - 8 * ui.unit, count, name, at)
    end

    -- A pane to write several lines in. With a finger's keyboard up the field has all the room above that, the button and the
    -- count at its left: at the right edge the phone's own bar may lie over them.
    local function draw_writing(x, y, width, height, window, key, text, lines, said, short, color)
        local u = ui.unit
        local button = ui.text_width("Done") + 24 * u
        if app.writing then
            w:button("text_done", x, y, button, "Done")
            w:label(x, y + w.row + 8 * u, button, short, color)
            w:area(key, x + button + 8 * u, y, width - button - 8 * u, math.max(app.above_keyboard(window) - y, 28 * u), text, lines)
            return
        end
        w:button("text_done", x + width - button, y, button, "Done")
        w:label(x, y, width - button, said, color)
        y, height = y + w.row + 8 * u, height - w.row - 8 * u
        w:area(key, x, y, width, math.min(height, (Text.LINES + 1) * 20 * u + 8 * u), text, lines)
    end

    -- The card's text, in the lines the game breaks it in.
    local function draw_text(x, y, width, height, window, card)
        local lines = #Text.lines(card.description)
        local said = string.format("Text: %d of %d lines", lines, Text.LINES)
        if lines > Text.LINES then said = said .. ", the card shows " .. Text.LINES end
        draw_writing(x, y, width, height, window, "description", card.description, function(text) return Text.lines(text) end, said,
                     lines .. " of " .. Text.LINES, lines > Text.LINES and app.colors.text or app.colors.muted)
    end

    -- The modder's notes on it, broken by the field's width: while writing, the button stands beside it.
    local function draw_notes(x, y, width, height, window, id)
        local room = width - (app.writing and ui.text_width("Done") + 32 * ui.unit or 0) - 16 * ui.unit
        local space = ui.text_width("a a") - ui.text_width("aa")
        draw_writing(x, y, width, height, window, "notes", app.project:notes(id),
                     function(text) return Text.lines(text, room, ui.text_width, space) end,
                     "Notes: yours, the game does not show them", "Notes", app.colors.muted)
    end

    -- The lines of a card: `add(line, field, choice, g)` gives them, each a function that draws it at the y it is given.
    -- While a finger's keyboard covers the lower half of the screen, the line being typed in comes first.
    local function draw_lines(x, y, width, card, add)
        local u = ui.unit
        local gap = math.max(6 * u, 2)
        local half, tag = (width - 2 * gap) // 2, math.max(ui.text_width("Attribute"), ui.text_width("Password")) + 8 * u
        local focused, first, lines = w:focused(), 1, {}
        local function line(keys, draw)
            lines[#lines + 1] = draw
            if ui.touch > 0 and keys[focused] then first = #lines end
        end
        local function field(y, column, key, title, options, value)
            local at = x + column * (half + 2 * gap)
            w:label(at, y, tag, title, app.colors.muted)
            w:field(key, at + tag, y, half - tag, typed[key] or value or tostring(card[key]), options)
        end
        local function choice(y, column, key, title)
            local at = x + column * (half + 2 * gap)
            w:label(at, y, tag, title, app.colors.muted)
            w:button(key, at + tag, y, half - tag, value_name(names_of(CHOICES[key], card[key]), card[key]))
        end
        add(line, field, choice, {gap = gap, half = half, tag = tag, pad = 24 * u})
        for i = first, #lines do
            lines[i](y)
            y = y + w.row + gap
        end
    end

    -- What a card has beside its first page: what the Password screen asks for it and what it costs there, its frame, its
    -- tags and its text.
    local function draw_more(x, y, width, id, card)
        local project = app.project
        draw_lines(x, y, width, card, function(line, field, choice, g)
            line({}, function(y)
                local button, twin = ui.text_width("Done") + g.pad, project:password_twin(id)
                local said = twin and project:card(twin).name .. " has this password too: the game gives " ..
                    (twin < id and "that card" or "this one")
                w:label(x, y, width - button - g.gap, said or card.name)
                w:button("more_done", x + width - button, y, button, "Done")
            end)
            local art = project:art(id)
            local art_said = (art.big or art.small) and "The mod's" or "The disc's"
            local function picture(y, at, room, g)
                w:label(at, y, g.tag, "Picture", app.colors.muted)
                w:button("picture", at + g.tag, y, room - g.tag, art_said)
            end
            if project:is_monster(card) then
                line({}, function(y) -- half and half, as the Text and Notes line
                    w:label(x, y, g.tag, "Effects", app.colors.muted)
                    w:button("effects", x + g.tag, y, g.half - g.tag, effects.said(id))
                    picture(y, x + g.half + 2 * g.gap, g.half, g)
                end)
            else
                line({}, function(y) picture(y, x, width, g) end) -- alone: a phone has no room for another line
            end
            line({password = true, price = true}, function(y)
                if project:password_locked() then
                    w:label(x, y, width, "Passwords: the mod.json has them in a way only a text editor can change", app.colors.muted)
                    return
                end
                field(y, 0, "password", "Password", {digits = true, max = 8, placeholder = "None"})
                field(y, 1, "price", "Price", {digits = true, max = 6})
            end)
            line({tags = true}, function(y)
                choice(y, 0, "frame", "Frame")
                field(y, 1, "tags", "Tags", {max = 200, placeholder = "god, hero"}, project.tags_text(card.tags))
            end)
            line({}, function(y)
                local at, notes = x + g.half + 2 * g.gap, project:notes(id):gsub("%s+", " ")
                w:label(x, y, g.tag, "Text", app.colors.muted)
                w:button("text", x + g.tag, y, g.half - g.tag, (card.description:gsub("%s+", " ")))
                w:label(at, y, g.tag, "Notes", app.colors.muted)
                w:button("write_notes", at + g.tag, y, g.half - g.tag, notes ~= "" and notes or "None")
            end)
        end)
    end

    -- A picture of a card: the first of `paths` (the mod's PNGs) that can be read, else the disc's, as the game does.
    -- Why one before it could not, or nil.
    local function draw_picture(x, y, width, height, id, small, paths)
        local why
        for _, path in ipairs(paths) do
            local ok, said = ui.picture(x, y, width, height, path[1], small, path[2])
            if ok then return why end
            why = why or path[1] .. ": " .. said
        end
        local ok, said = ui.picture(x, y, width, height, tostring(id), small, false)
        return why or not ok and said or nil
    end

    -- The card's two pictures as the game makes them: the big one at the left; beside it a block for each, with what it is
    -- for over its file, and its button; then the buttons of both, and why one could not be read.
    local function draw_art(x, y, width, height, id, card)
        local u, art = ui.unit, app.project:art(id)
        local gap, line, pad = 8 * u, 20 * u, 24 * u
        local done, choose = ui.text_width("Done") + pad, ui.text_width("Choose...") + pad
        ui.folder(app.project.folder)
        w:label(x, y, width - done - gap, card.name)
        w:button("picture_done", x + width - done, y, done, "Done")
        local top = y + w.row + gap
        local body = math.max(height - 2 * (w.row + gap) - gap - line, 1) -- left for the pictures
        local big_w = math.max(math.min(width * 2 // 5, body * 102 // 96), 1)
        local big_h, block = math.max(big_w * 96 // 102, 1), math.max(w.row, 2 * line)
        local side, edge = x + big_w + gap, x + width - choose
        local small_w = math.max(math.min(big_w // 3, block * 40 // 32), 1)
        local small_h = math.max(small_w * 32 // 40, 1)
        local big = {art.big and {art.big, art.big_see_through}}
        local small = {art.small and {art.small, art.small_see_through}}
        if art.big and art.small ~= art.big then small[#small + 1] = big[1] end
        local second = top + block + gap
        local why = draw_picture(x, top, big_w, big_h, id, false, big)
        local why_small = draw_picture(side, second + (block - small_h) // 2, small_w, small_h, id, true, small)
        -- A line of text, not a button's height: `at` is its top.
        local function say(left, at, room, text, color)
            w:label(left, at + (line - w.row) // 2, math.max(room, 1), text, color)
        end
        local function words(left, at, title, file)
            at = at + (block - 2 * line) // 2
            say(left, at, edge - gap - left, title, app.colors.muted)
            say(left, at + line, edge - gap - left, file or "The disc's own")
        end
        words(side, top, "Battle and Library", art.big)
        w:button("art_choose", edge, top + (block - w.row) // 2, choose, "Choose...")
        words(side + small_w + gap, second, "Hand and field", art.small)
        w:button("thumbnail_choose", edge, second + (block - w.row) // 2, choose, "Choose...")
        local none, clear = not (art.big or art.small), art.big_see_through or art.small_see_through
        local buttons = {{"art_none", "The disc's again", none}, {"art_clear", "See-through: " .. (clear and "yes" or "no"), none}}
        if art.small and art.small ~= art.big and art.big then buttons[3] = {"thumbnail_none", "Small as big"} end
        -- Each as wide as its words and an even share of what is left.
        local left, at = width - (#buttons - 1) * gap, x
        for _, button in ipairs(buttons) do left = left - ui.text_width(button[2]) - pad end
        for _, button in ipairs(buttons) do
            local wide = ui.text_width(button[2]) + pad + left // #buttons
            w:button(button[1], at, top + body + gap, wide, button[2], {disabled = button[3]})
            at = at + wide + gap
        end
        if why or why_small then
            say(x, top + body + gap + w.row + gap, width, why or why_small, app.colors.text)
        end
    end

    local function draw_card(x, y, width, id, card)
        draw_lines(x, y, width, card, function(line, field, choice, g)
            line({card_name = true}, function(y)
                local reset = ui.text_width("As on the disc") + g.pad
                w:label(x, y, g.tag, "Name", app.colors.muted)
                w:field("card_name", x + g.tag, y, width - g.tag - reset - g.gap, typed.card_name or card.name, {max = 40})
                w:button("reset", x + width - reset, y, reset, "As on the disc",
                         {disabled = not app.project:is_changed(id)})
            end)
            if app.project:is_monster(card) then
                line({attack = true, defense = true}, function(y)
                    field(y, 0, "attack", "ATK", {digits = true, max = 4})
                    field(y, 1, "defense", "DEF", {digits = true, max = 4})
                end)
                line({level = true}, function(y)
                    field(y, 0, "level", "Level", {digits = true, max = 2})
                    choice(y, 1, "attribute", "Attribute")
                end)
                line({}, function(y)
                    choice(y, 0, "star1", "Star 1")
                    choice(y, 1, "star2", "Star 2")
                end)
            end
            line({}, function(y) -- one line: a phone has no room under it
                choice(y, 0, "type", "Type")
                w:button("more", x + g.half + 2 * g.gap, y, g.half,
                         app.project:is_monster(card) and "Effects, frame, text" or "Password, frame, text")
            end)
            if #app.project:effects_for(id) > 0 then
                line({}, function(y)
                    local effect = app.project:effect_of(id)
                    local plays = app.project:disc(effect)
                    w:label(x, y, g.tag, "Effect", app.colors.muted)
                    w:button("effect", x + g.tag, y, width - g.tag,
                             plays and plays.type == card.type and effect_name(effect) or "None: pick the card it plays as")
                end)
            end
            if card.type == names.equip_type then
                line({equip_attack = true, equip_defense = true}, function(y)
                    local attack, defense = app.project:equip_bonus(id)
                    field(y, 0, "equip_attack", "Adds ATK", {digits = true, signed = true, max = 6}, tostring(attack))
                    field(y, 1, "equip_defense", "Adds DEF", {digits = true, signed = true, max = 6}, tostring(defense))
                end)
                if app.project:bonus_by_type(id) then
                    line({}, function(y)
                        w:label(x, y, width, "Some types of monster get another: the mod.json's \"bonus_if\"", app.colors.muted)
                    end)
                end
            end
            if app.project:is_attack_trap(id) then
                line({trap_threshold = true}, function(y)
                    local points = app.project:trap_of(id)
                    field(y, 0, "trap_threshold", "Stops to", {digits = true, max = 5,
                          placeholder = app.project:trap_default(app.project:effect_of(id)) .. " ATK"}, points and tostring(points) or "")
                end)
            end
        end)
    end

    function screen.draw(top, width, height)
        local gap = 12 * ui.unit
        local left = width * 2 // 5
        top = top + gap
        w:field("search", gap, top, left - gap, search, {max = 30, placeholder = "Search a name or number", keeps = true})
        local y = top + w.row + gap // 2
        w:list("cards", gap, y, left - gap, height - y - gap, #rows, function(i)
            local id = rows[i]
            return string.format("%03d  %s", id, app.project:card(id).name), app.project:is_changed(id) and "changed" or nil
        end, #rows > 0 and row or nil)
        local id = rows[row]
        if not id then return end
        local card, x = app.project:card(id), left + 2 * gap
        if effects.is_open() then
            effects.draw(x, top, width - x - gap, height - top - gap)
        elseif choosing == "description" then
            draw_text(x, top, width - x - gap, height - top - gap, height, card)
        elseif choosing == "notes" then
            draw_notes(x, top, width - x - gap, height - top - gap, height, id)
        elseif choosing == "picture" then
            draw_art(x, top, width - x - gap, height - top - gap, id, card)
        elseif choosing == "more" then
            draw_more(x, top, width - x - gap, id, card)
        elseif choosing then
            draw_choices(x, top, width - x - gap, height - top - gap, id, card)
        else
            draw_card(x, top, width - x - gap, id, card)
        end
    end

    -- What was typed as the field holds it: ATK and DEF go in tens, as the disc's records keep them.
    local function number(key, text)
        local value = math.min(math.tointeger(tonumber(text)) or 0, LIMITS[key])
        if key == "attack" or key == "defense" then value = value - value % 10 end
        return value
    end

    function screen.act(action)
        local id = rows[row]
        local key = action.id
        if key == "search" then
            if action.kind == "change" then
                search = action.text
                filter()
            end
        elseif key == "cards" then
            row, choosing, typed = action.row, nil, {}
            effects.shut()
        elseif effects.act(action) then return
        elseif key == "effects" then effects.open(id)
        elseif key == "text" then
            choosing = "description"
            w:focus("description")
        elseif key == "write_notes" then
            choosing = "notes"
            w:focus("notes")
        elseif key == "picture" then
            choosing = "picture"
            ui.folder() -- the PNGs are read again: one may have been painted over since
        elseif key == "picture_done" then
            choosing, typed = "more", {}
        elseif key == "art_choose" or key == "thumbnail_choose" then
            -- The chooser's answer comes later, as an event: the card and the part are kept until then.
            -- A second press while one is open is refused, and the first is still awaited.
            local ok, why = ui.choose_picture(id)
            if ok then asked = {project = app.project, part = key == "art_choose" and "art" or "thumbnail"}
            else app.message = why end
        elseif key == "art_none" then
            app.project:set_art(id, "art", nil)
            app.project:set_art(id, "thumbnail", nil)
        elseif key == "thumbnail_none" then
            app.project:set_art(id, "thumbnail", nil)
        elseif key == "art_clear" then
            local art = app.project:art(id)
            app.project:set_art_transparent(id, not (art.big_see_through or art.small_see_through))
        elseif key == "notes" then
            app.project:set(id, key, action.text)
        elseif key == "equip_attack" or key == "equip_defense" then
            local attack, defense = app.project:equip_bonus(id)
            local points = math.tointeger(tonumber(action.text))
            if points or action.text == "" then
                if key == "equip_attack" then attack = points else defense = points end
                app.project:set_equip_bonus(id, attack, defense)
            end
            typed[key] = action.kind == "change" and action.text or nil
        elseif key == "trap_threshold" then
            app.project:set(id, key, math.tointeger(tonumber(action.text)))
            typed[key] = action.kind == "change" and action.text or nil
        elseif key == "description" then
            -- An emptied text is the disc's: the game shows that for a card with none.
            local text = action.kind == "done" and action.text == "" and app.project:disc(id).description or action.text
            app.project:set(id, "description", text)
        elseif key == "more" or key == "text_done" then
            choosing, typed = "more", {}
        elseif key == "cancel" then
            choosing, typed = CHOICES[choosing].pane, {}
        elseif key == "more_done" then
            choosing, typed = nil, {}
        elseif key == "password" or key == "tags" then
            app.project:set(id, key, action.text)
            typed[key] = action.kind == "change" and action.text or nil -- put in order when it is done: a password's zeros
        elseif key == "choices" then
            local list = CHOICES[choosing].list
            app.project:set(id, choosing, list and list(id)[action.row] or action.row - 1)
            -- A row chosen with the keys moves the light; a press is the choice made.
            if not action.keys then choosing = CHOICES[choosing].pane end
        elseif key == "reset" then
            app.project:reset(id)
            typed = {}
        elseif key == "card_name" then
            -- An emptied name is the one it had before the typing.
            typed.old_name = typed.old_name or app.project:card(id).name
            app.project:set(id, "name", action.text ~= "" and action.text or typed.old_name)
            typed.card_name = action.kind == "change" and action.text or nil
            if action.kind == "done" then typed.old_name = nil end
        elseif LIMITS[key] then
            app.project:set(id, key, number(key, action.text))
            typed[key] = action.kind == "change" and action.text or nil
        elseif CHOICES[key] then
            choosing = key
            w:keys_to("choices")
            local _, _, at = choice_rows(id, app.project:card(id))
            w:scroll_to("choices", at or 1)
        end
    end

    return screen
end

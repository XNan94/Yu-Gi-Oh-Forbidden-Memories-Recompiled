-- The cards of the mod open: the disc's 722 on the left, the one chosen on the right.
return function(app)
    local ui, w, names = app.ui, app.w, app.names
    local Text = ui.include("card_text.lua")
    local search, rows, row = "", {}, 1
    local choosing = nil  -- the field whose value is being picked from a list, or the pane open: "more", "description"
    local typed = {}      -- a field as it is being typed, which may not be a value yet (an empty name)
    local screen = {}

    local CHOICES = {
        type = {title = "Type", names = names.types},
        attribute = {title = "Attribute", names = names.attributes},
        star1 = {title = "Guardian star 1", names = names.stars},
        star2 = {title = "Guardian star 2", names = names.stars},
    }
    local LIMITS = {attack = 5110, defense = 5110, level = 12, price = 999999}

    local function filter()
        local chosen = rows[row]
        rows, row = app.project:ranked(yfm.cards.count, function(id) return app.project:card(id).name end, search), 1
        for i, id in ipairs(rows) do if id == chosen then row = i end end
        w:scroll_to("cards", row)
    end

    function screen.shown()
        search, rows, row, choosing, typed = "", {}, 1, nil, {}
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
        if not choosing then return false end
        choosing, typed = choosing == "description" and "more" or nil, {}
        return true
    end

    local function value_name(list, value) return list[value] or tostring(value) end

    local function draw_choices(x, y, width, height, card)
        local choice = CHOICES[choosing]
        local button = ui.text_width("Cancel") + 24 * ui.unit
        w:label(x, y, width - button, choice.title, app.colors.text)
        w:button("cancel", x + width - button, y, button, "Cancel")
        y = y + w.row + 8 * ui.unit
        w:list("choices", x, y, width, height - w.row - 8 * ui.unit, #choice.names + 1, function(i)
            return choice.names[i - 1]
        end, math.type(card[choosing]) == "integer" and card[choosing] + 1 or nil)
    end

    -- The card's text, in the lines the game breaks it in. Written in with a finger's keyboard up, it has all the room
    -- above that, the button and the count at its left: at the right edge the phone's own bar may lie over them.
    local function draw_text(x, y, width, height, window, card)
        local u, lines = ui.unit, #Text.lines(card.description)
        local button = ui.text_width("Done") + 24 * u
        local color = lines > Text.LINES and app.colors.text or app.colors.muted
        if app.writing then
            w:button("text_done", x, y, button, "Done")
            w:label(x, y + w.row + 8 * u, button, lines .. " of " .. Text.LINES, color)
            w:area("description", x + button + 8 * u, y, width - button - 8 * u,
                   math.max(app.above_keyboard(window) - y, 28 * u), card.description, Text.lines)
            return
        end
        w:button("text_done", x + width - button, y, button, "Done")
        local said = string.format("Text: %d of %d lines", lines, Text.LINES)
        if lines > Text.LINES then said = said .. ", the card shows " .. Text.LINES end
        w:label(x, y, width - button, said, color)
        y, height = y + w.row + 8 * u, height - w.row - 8 * u
        w:area("description", x, y, width, math.min(height, (Text.LINES + 1) * 20 * u + 8 * u), card.description, Text.lines)
    end

    -- What a card has beside its first page: the password and the price of the Password screen, and its text. While a
    -- finger's keyboard is up, the line typed in comes first, as on the card.
    local function draw_more(x, y, width, id, card)
        local u, project = ui.unit, app.project
        local gap, button = math.max(6 * u, 2), ui.text_width("Done") + 24 * u
        local half, tag = (width - 2 * gap) // 2, ui.text_width("Password") + 8 * u
        local focused = w:focused()
        if ui.touch == 0 or focused ~= "password" and focused ~= "price" then
            w:label(x, y, width - button - gap, card.name)
            w:button("more_done", x + width - button, y, button, "Done")
            y = y + w.row + gap
        end
        if project:password_locked() then
            w:label(x, y, width, "Passwords: the mod.json has them in a way only a text editor can change", app.colors.muted)
        else
            w:label(x, y, tag, "Password", app.colors.muted)
            w:field("password", x + tag, y, half - tag, typed.password or card.password,
                    {digits = true, max = 8, placeholder = "None"})
            local at = x + half + 2 * gap
            w:label(at, y, tag, "Price", app.colors.muted)
            w:field("price", at + tag, y, half - tag, typed.price or tostring(card.price), {digits = true, max = 6})
        end
        y = y + w.row + gap
        w:label(x, y, tag, "Text", app.colors.muted)
        w:button("text", x + tag, y, width - tag, (card.description:gsub("%s+", " ")))
        local twin = project:password_twin(id)
        if twin then
            local said = project:card(twin).name .. " has this password too: the game gives " ..
                (twin < id and "that card" or "this one")
            w:label(x, y + w.row + gap, width, said)
        end
    end

    -- The lines of a card, each a function that draws it at y. While a finger's keyboard covers the lower half of the
    -- screen, the line being typed in comes first.
    local function draw_card(x, y, width, id, card)
        local u = ui.unit
        local gap = math.max(6 * u, 2)
        local half = (width - 2 * gap) // 2
        local tag = ui.text_width("Attribute") + 8 * u
        local focused, first = w:focused(), 1
        local lines = {}
        local function line(keys, draw)
            lines[#lines + 1] = draw
            if ui.touch > 0 and keys[focused] then first = #lines end
        end
        local function field(column, key, title, options)
            local at = x + column * (half + 2 * gap)
            w:label(at, y, tag, title, app.colors.muted)
            w:field(key, at + tag, y, half - tag, typed[key] or tostring(card[key]), options)
        end
        local function choice(column, key, title)
            local at = x + column * (half + 2 * gap)
            w:label(at, y, tag, title, app.colors.muted)
            w:button(key, at + tag, y, half - tag, value_name(CHOICES[key].names, card[key]))
        end

        line({card_name = true}, function()
            local reset = ui.text_width("As on the disc") + 24 * u
            w:label(x, y, tag, "Name", app.colors.muted)
            w:field("card_name", x + tag, y, width - tag - reset - gap, typed.card_name or card.name, {max = 40})
            w:button("reset", x + width - reset, y, reset, "As on the disc",
                     {disabled = not app.project:is_changed(id)})
        end)
        if app.project:is_monster(card) then
            line({attack = true, defense = true}, function()
                field(0, "attack", "ATK", {digits = true, max = 4})
                field(1, "defense", "DEF", {digits = true, max = 4})
            end)
            line({level = true}, function()
                field(0, "level", "Level", {digits = true, max = 2})
                choice(1, "attribute", "Attribute")
            end)
            line({}, function()
                choice(0, "star1", "Star 1")
                choice(1, "star2", "Star 2")
            end)
        end
        line({}, function() -- one line: a phone has no room under it
            local at = x + half + 2 * gap
            choice(0, "type", "Type")
            w:button("more", at, y, half, "Password, price, text")
        end)
        for i = first, #lines do
            lines[i]()
            y = y + w.row + gap
        end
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
        if choosing == "description" then
            draw_text(x, top, width - x - gap, height - top - gap, height, card)
        elseif choosing == "more" then
            draw_more(x, top, width - x - gap, id, card)
        elseif choosing then
            draw_choices(x, top, width - x - gap, height - top - gap, card)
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
        elseif key == "text" then
            choosing = "description"
            w:focus("description")
        elseif key == "description" then
            -- An emptied text is the disc's: the game shows that for a card with none.
            local text = action.kind == "done" and action.text == "" and app.project:disc(id).description or action.text
            app.project:set(id, "description", text)
        elseif key == "more" or key == "text_done" then
            choosing, typed = "more", {}
        elseif key == "cancel" or key == "more_done" then
            choosing, typed = nil, {}
        elseif key == "password" then
            app.project:set(id, key, action.text)
            typed.password = action.kind == "change" and action.text or nil -- its zeros in front come when it is done
        elseif key == "choices" then
            app.project:set(id, choosing, action.row - 1)
            -- A row chosen with the keys moves the light; a press is the choice made.
            if not action.keys then choosing = nil end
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
            w:scroll_to("choices", (math.type(app.project:card(id)[key]) == "integer" and app.project:card(id)[key] or 0) + 1)
        end
    end

    return screen
end

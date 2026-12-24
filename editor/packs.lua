-- The card packs of the mod open: the packs on the left, the lines of the one chosen on the right, and over them the value of
-- a line or the cards of one of its pools. What they are is pack_rules.lua's to say.
return function(app)
    local ui, w = app.ui, app.w
    local Packs = ui.include("pack_rules.lua")
    local at, row, open, tier_name, chosen, adding, search, found, typed = 1, 1, nil, nil, nil, false, "", {}, nil
    local asked = {} -- the pack a picture is being chosen for: {project =, id =, at =}
    local screen = {}

    local function entry() return Packs.list(app.project)[at] end
    local function tier()
        for _, each in ipairs(Packs.tiers(app.project, entry())) do if each.name == tier_name then return each end end
    end
    local function shut() open, tier_name, chosen, adding, typed = nil, nil, nil, false, nil end
    function screen.shown()
        at, row, search, found = 1, 1, "", {}
        shut()
        local first = app.start_pack()
        if first then
            local list = Packs.list(app.project)
            for i, pack in ipairs(list) do
                if Packs.id(pack) == first then
                    at = i
                    w:scroll_to("packs", at)
                    app.message = Packs.name(pack, at) .. " is on the screen."
                    break
                end
            end
        end
    end
    function screen.back()
        if adding then adding = false return true end
        if not open then return false end
        shut()
        return true
    end

    -- The lines of a pack: what it says of itself, its pools, and one more of them.
    local function lines()
        local out = {}
        if not entry() then return out end
        for _, field in ipairs(Packs.FIELDS) do
            if not field.needs or type(entry()[field.needs]) == "string" then out[#out + 1] = {field = field} end
        end
        for _, each in ipairs(Packs.tiers(app.project, entry())) do out[#out + 1] = {tier = each} end
        out[#out + 1] = {add = true}
        return out
    end
    local function said(field)
        local value, own = Packs.get(entry(), field)
        if value == nil or field.kind == "picture" and type(value) ~= "string" then return field.none or "None", false end
        for _, choice in ipairs(field.choices or {}) do if choice[1] == value then return choice[2], own end end
        return tostring(value), own
    end

    local function draw_line(x, y, room, gap, field)
        local u = ui.unit
        local button = ui.text_width("Done") + 24 * u
        local value, own = said(field)
        w:label(x, y, room - button - gap, field.title)
        w:button("pack_done", x + room - button, y, button, "Done")
        y = y + w.row + gap
        if ui.touch > 0 and w:focused() == "pack_value" then y = y - w.row - gap end -- above a finger's keyboard
        w:field("pack_value", x, y, room - button - gap, typed or own and value or "",
                {digits = field.kind ~= "text", max = field.max or field.kind == "password" and 8 or 6, placeholder = value})
        if field.kind == "number" then
            w:label(x, y + w.row + gap, room, string.format("%d to %d; empty for %s", field.low, field.high, tostring(field.game or field.none)), app.colors.muted)
        end
    end

    -- The pack's picture as a card's frame shows it, its file, and what changes it.
    local function draw_image(x, y, room, height, gap)
        local u = ui.unit
        local done = ui.text_width("Done") + 24 * u
        local path = entry().image
        if type(path) ~= "string" then path = nil end
        ui.folder(app.project.folder) -- where its picture is read, and a chosen one goes
        w:label(x, y, room - done - gap, Packs.name(entry(), at))
        w:button("pack_done", x + room - done, y, done, "Done")
        y = y + w.row + gap
        local side, why = x, nil
        if path then
            local wide = math.max(math.min(room * 2 // 5, (height - y - gap) * 102 // 96), 1)
            local ok, wrong = ui.picture(x, y, wide, math.max(wide * 96 // 102, 1), path, false, false)
            if not ok then why = wrong end
            side = x + wide + gap
        end
        room = x + room - side
        w:label(side, y, room, path or "A card's art", app.colors.muted)
        w:button("pack_image_choose", side, y + w.row + gap // 2, room, "Choose...")
        w:button("pack_image_none", side, y + 2 * (w.row + gap // 2), room, "Take out", {disabled = not path})
        if why then w:label(side, y + 3 * (w.row + gap // 2), room, why) end
    end

    local function draw_tier(x, y, room, height, gap)
        local u, pool = ui.unit, tier()
        local cards, total = Packs.cards(app.project, pool.cards)
        local button, tag = (room - 3 * gap) // 4, ui.text_width("Weight") + 8 * u
        if adding then
            local cancel = ui.text_width("Cancel") + 24 * u
            w:field("pack_search", x, y, room - cancel - gap, search, {max = 30, keeps = true, placeholder = "A name or number"})
            w:button("pack_cancel", x + room - cancel, y, cancel, "Cancel")
            y = y + w.row + gap // 2
            w:list("pack_found", x, y, room, math.max(height - y - gap, w.row), #found, function(i)
                local id = found[i]
                local name = app.project:card_name(id)
                if id > app.project.game.count then return "+  " .. name end
                return string.format("%03d  %s", id, name)
            end, #found > 0 and 1 or nil)
            return
        end
        local focused = ui.touch > 0 and w:focused()
        if focused ~= "pack_weight" then
            w:label(x, y, tag, "Odds", app.colors.muted)
            w:field("pack_odds", x + tag, y, button - tag, not pool.only and (typed or tostring(pool.odds)) or "", {digits = true, max = 7, placeholder = "All"})
            w:label(x + button + gap, y, 2 * button, (pool.only and "All its cards" or pool.name) .. ": " .. #cards, app.colors.muted)
            w:button("pack_done", x + 3 * (button + gap), y, button, "Done")
            y = y + w.row + gap // 2
        end
        local weight
        for _, card in ipairs(cards) do if card.id == chosen then weight = card.weight end end
        w:label(x, y, tag, "Weight", app.colors.muted)
        w:field("pack_weight", x + tag, y, button - tag, chosen and (typed or tostring(weight or 0)) or "", {digits = true, max = 7, placeholder = "Pick"})
        w:button("pack_card", x + button + gap, y, button, "Add a card")
        w:button("pack_out", x + 2 * (button + gap), y, button, "Take out", {disabled = not weight})
        w:button("pack_tier_out", x + 3 * (button + gap), y, button, "Remove tier", {disabled = pool.only or Packs.tier_used(entry(), pool)})
        y = y + w.row + gap // 2
        local lit
        for i, card in ipairs(cards) do if chosen and card.id == chosen then lit = i end end
        w:list("pack_cards", x, y, room, math.max(height - y - gap, w.row), #cards, function(i)
            local card = cards[i]
            local name = card.id and (card.id > app.project.game.count and "+  " or string.format("%03d  ", card.id)) .. card.name or card.name
            return name, string.format("%d  %.1f%%", card.weight, 100 * card.weight / total)
        end, lit)
    end

    function screen.draw(top, width, height)
        local gap = 12 * ui.unit
        local left = width * 3 // 8
        top = top + gap
        local list = Packs.list(app.project)
        if at > #list then at = math.max(1, #list) shut() end
        local button = (left - 3 * gap) // 4
        for i, each in ipairs({{"pack_new", "New"}, {"pack_copy", "Copy", #list == 0}, {"pack_up", "Up", at <= 1}, {"pack_remove", "Remove", #list == 0}}) do
            w:button(each[1], gap + (i - 1) * (button + gap // 2), top, button, each[2], {disabled = each[3]})
        end
        local y = top + w.row + gap // 2
        w:list("packs", gap, y, left - gap, height - y - gap, #list, function(i)
            local problem = Packs.problem(app.project, list[i], i)
            return Packs.name(list[i], i), problem and "left out" or tostring((Packs.get(list[i], Packs.FIELDS[3])))
        end, #list > 0 and at or nil)
        local x = left + 2 * gap
        local room = width - x - gap
        if #list == 0 then return w:label(x, top, room, "The Password screen sells no packs of this mod", app.colors.muted) end
        if type(entry()) ~= "table" then return w:label(x, top, room, Packs.problem(app.project, entry(), at)) end
        if tier_name and tier() then return draw_tier(x, top, room, height, gap) end
        if open and open.kind == "picture" then return draw_image(x, top, room, height, gap) end
        if open then return draw_line(x, top, room, gap, open) end
        local problem = Packs.problem(app.project, entry(), at)
        if problem then
            ui.clip(x, top, room, 20 * ui.unit)
            ui.text(x, top + 10 * ui.unit, problem .. ": the game leaves it out", app.colors.text)
            ui.clip()
            top = top + 20 * ui.unit + gap // 2
        end
        local rows = lines()
        w:list("pack_lines", x, top, room, height - top - gap, #rows, function(i)
            local line = rows[i]
            if line.add then return "Another rarity..." end
            if line.tier then
                local cards = Packs.cards(app.project, line.tier.cards)
                return line.tier.only and "Its cards" or "Rarity: " .. line.tier.name, #cards .. " cards" .. (line.tier.only and "" or ", odds " .. line.tier.odds)
            end
            local value, own = said(line.field)
            return line.field.title, own and value or value .. "  (the game's)"
        end, row)
    end

    local function focus(id, select)
        local done = w:focus(id, select)
        if done then screen.act(done) end
    end
    local function filter()
        found = app.project:pool_search(search)
        w:scroll_to("pack_found", 1)
    end

    local function press_line(line)
        if line.add then
            tier_name = Packs.add_tier(app.project, at)
        elseif line.tier then tier_name = line.tier.name
        elseif line.field.kind == "picture" then
            open = line.field
            ui.folder() -- the PNGs are read again: one may have been painted over since
        elseif line.field.kind == "choice" then -- a press takes the next one
            local value = Packs.get(entry(), line.field)
            local next_ = 1
            for i, choice in ipairs(line.field.choices) do if choice[1] == value then next_ = i % #line.field.choices + 1 end end
            local now = line.field.choices[next_][1]
            local game = line.field.key == "listed" and entry().password == nil or line.field.key ~= "listed" and line.field.game
            if now == game then now = nil end
            Packs.set(app.project, at, line.field.key, now)
        else
            open = line.field
            w:focus("pack_value", line.field.kind ~= "text")
        end
    end

    function screen.act(action)
        local key, project = action.id, app.project
        local typing, number = action.kind == "change", math.tointeger(tonumber(action.text))
        if key == "packs" then at, row = action.row, 1 shut()
        elseif key == "pack_new" or key == "pack_copy" then
            at, row = Packs.add(project, key == "pack_copy" and at or nil), 1
            shut()
            w:scroll_to("packs", at)
        elseif key == "pack_up" then at = Packs.move(project, at, -1)
        elseif key == "pack_remove" then
            Packs.remove(project, at)
            at = math.max(1, at - 1)
            shut()
        elseif key == "pack_lines" then
            row = action.row
            if not action.keys then press_line(lines()[row]) end
        elseif key == "pack_done" then shut()
        elseif key == "pack_value" and open then
            if action.text == "" then if open.key ~= "name" then Packs.set(project, at, open.key, nil) end
            elseif open.kind ~= "number" then Packs.set(project, at, open.key, action.text)
            elseif number and number >= open.low and number <= open.high then Packs.set(project, at, open.key, number) end
            typed = typing and action.text or nil
        elseif key == "pack_odds" then
            if number and number <= Packs.WEIGHT and not tier().only then Packs.set_tier(project, at, tier(), "odds", number) end
            typed = typing and action.text or nil
        elseif key == "pack_weight" then
            if chosen and typing then Packs.set_card(project, at, tier(), chosen, number or 0) end
            typed = typing and action.text or nil
        elseif key == "pack_cards" then
            local cards = Packs.cards(project, tier().cards)
            chosen, typed = cards[action.row] and cards[action.row].id, nil
        elseif key == "pack_out" then
            Packs.set_card(project, at, tier(), chosen, 0)
            chosen, typed = nil, nil
        elseif key == "pack_tier_out" then
            Packs.remove_tier(project, at, tier())
            shut()
        elseif key == "pack_card" then
            adding, search = true, ""
            filter()
            focus("pack_search")
        elseif key == "pack_cancel" then adding = false
        elseif key == "pack_image_none" then Packs.set(project, at, "image", nil)
        elseif key == "pack_image_choose" then
            -- The chooser's answer comes later, as an event (screen.picture): the pack is kept by its id until then.
            local id = Packs.id(entry())
            local ok, why = ui.choose_picture(("pack-" .. tostring(id)):gsub("[^%w_%-]", "-"):sub(1, 80))
            if ok then asked, app.picture_to = {project = project, id = id, at = at}, "packs" else app.message = why end
        elseif key == "pack_search" then
            if typing then
                search = action.text
                filter()
            elseif action.enter then
                if found[1] then screen.act({id = "pack_found", kind = "row", row = 1}) else focus("pack_search") end
            end
        elseif key == "pack_found" and found[action.row] and not action.keys then
            chosen, adding, typed = found[action.row], false, nil
            local has = false
            for _, card in ipairs((Packs.cards(project, tier().cards))) do has = has or card.id == chosen end
            if not has then Packs.set_card(project, at, tier(), chosen, 1) end
            focus("pack_weight", true)
        end
    end

    -- The chooser's answer. The pack may have moved, or be gone, by now.
    function screen.picture(e)
        local project = asked.project
        local place = project and project == app.project and Packs.at(project, asked.id, asked.at)
        asked = {}
        if not e.path then
            if e.why then app.message = e.why end
            return
        end
        ui.folder() -- the name may be one a dropped picture had: what was kept of it to draw is let go
        if place then
            app.copies[#app.copies + 1] = {path = e.path} -- in the mod's folder already: main.lua settle_copies
            Packs.set(project, place, "image", e.path)
            app.message = ""
        else
            ui.folder((project or app.project).folder)
            ui.drop_picture(e.path)
        end
        ui.folder(app.project.folder)
    end

    return screen
end

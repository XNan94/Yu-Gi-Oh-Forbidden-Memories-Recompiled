-- The tower of the mod open: the tower and its floors on the left, the fields of one chosen on the right, and over
-- them what the game leaves out. What they are is tower_rules.lua's to say.
return function(app)
    local ui, w = app.ui, app.w
    local Tower = ui.include("tower_rules.lua")
    local at, row, open, chosen, adding, search, found, typed = 0, 1, nil, nil, false, "", {}, nil
    local screen = {}

    local function floor() return Tower.floors(app.project)[at] end
    local function shut() open, chosen, adding, typed = nil, nil, false, nil end
    function screen.shown() at, row, search, found = 0, 1, "", {} shut() end
    function screen.back()
        if adding then adding = false return true end
        if not open then return false end
        shut()
        return true
    end

    -- The fields of the tower (at 0) or of a floor, and what a floor has besides.
    local function lines()
        local out = {}
        for _, field in ipairs(at == 0 and Tower.FIELDS or Tower.FLOOR_FIELDS) do out[#out + 1] = {field = field} end
        if at > 0 then
            out[#out + 1], out[#out + 1], out[#out + 1] = {deck = true}, {chips = true}, {cards = true}
        end
        return out
    end
    local function said(field)
        local value, own = Tower.get(at == 0 and app.project:member("tower") or floor(), field)
        if type(value) == "table" then return "Conditions (kept)", own end
        if value == nil then return field.none or "None", own end
        if field.kind == "duelist" then
            local who = app.project:opponent_of(value)
            return who and app.project:opponent_name(who) or tostring(value), own
        end
        for _, choice in ipairs(field.choices or {}) do if choice[1] == value then return choice[2], own end end
        return tostring(value), own
    end
    local function put(field, value)
        Tower.set(app.project, at, field.key, value)
    end

    local function draw_line(x, y, room, gap, field)
        local u = ui.unit
        local button = ui.text_width("Done") + 24 * u
        local value, own = said(field)
        w:label(x, y, room - button - gap, field.title)
        w:button("tower_done", x + room - button, y, button, "Done")
        y = y + w.row + gap
        if ui.touch > 0 and w:focused() == "tower_value" then y = y - w.row - gap end -- above a finger's keyboard
        local digits = field.kind ~= "text" and not (field.key == "drops" and own and value == "player")
        w:field("tower_value", x, y, room - button - gap, typed or own and tostring(value) or "",
                {digits = digits, max = field.max or 6, placeholder = tostring(value)})
        if field.key == "drops" then
            w:button("tower_player", x + room - button, y, button, "The player's", {disabled = own and value == "player"})
        elseif field.kind == "number" then
            local low, high = field.low, field.high
            local text = string.format("%d to %d; empty for %s", low, high, tostring(field.game or field.none))
            w:label(x, y + w.row + gap, room, text, app.colors.muted)
        end
        if field.key == "name" then
            w:label(x, y + w.row + gap, room, "Another name starts the climbs of its players over", app.colors.muted)
        end
    end

    local function draw_found(x, y, room, height, gap)
        local cancel = ui.text_width("Cancel") + 24 * ui.unit
        w:field("tower_search", x, y, room - cancel - gap, search,
                {max = 30, keeps = true, placeholder = "A name or number"})
        w:button("tower_cancel", x + room - cancel, y, cancel, "Cancel")
        y = y + w.row + gap // 2
        w:list("tower_found", x, y, room, math.max(height - y - gap, w.row), #found, function(i)
            local who = found[i]
            return type(who) == "number" and string.format("%03d  %s", who, app.project:opponent_name(who)) or who
        end, #found > 0 and 1 or nil)
    end

    function screen.draw(top, width, height)
        local gap = 12 * ui.unit
        local left = width * 3 // 8
        top = top + gap
        local floors = Tower.floors(app.project)
        if at > #floors then at = #floors shut() end
        local button = (left - 3 * gap) // 4
        for i, each in ipairs({{"tower_new", "New"}, {"tower_copy", "Copy", at == 0}, {"tower_up", "Up", at <= 1},
                              {"tower_remove", "Remove", at == 0}}) do
            w:button(each[1], gap + (i - 1) * (button + gap // 2), top, button, each[2], {disabled = each[3]})
        end
        local y = top + w.row + gap // 2
        w:list("tower_rows", gap, y, left - gap, height - y - gap, #floors + 1, function(i)
            if i == 1 then return "The tower" end
            local problem = Tower.problem(app.project, floors[i - 1])
            local who = Tower.get(floors[i - 1], Tower.FLOOR_FIELDS[1])
            local name = who == nil and "None" or app.project:opponent_name(who)
            return i - 1 .. "  " .. name, problem and "left out" or nil
        end, at + 1)
        local x = left + 2 * gap
        local room = width - x - gap
        if adding then return draw_found(x, top, room, height, gap) end
        if open then return draw_line(x, top, room, gap, open) end
        local problem = at > 0 and Tower.problem(app.project, floor()) or Tower.tower_problem(app.project)
        if not problem then problem = Tower.warning(app.project, at > 0 and floor() or nil) end
        if problem then
            ui.clip(x, top, room, 20 * ui.unit)
            ui.text(x, top + 10 * ui.unit, problem, app.colors.text)
            ui.clip()
            top = top + 20 * ui.unit + gap // 2
        end
        local rows = lines()
        w:list("tower_lines", x, top, room, height - top - gap, #rows, function(i)
            local line = rows[i]
            if line.deck then
                local _, total = Tower.deck(app.project, floor())
                return "Its deck", total .. " cards"
            elseif line.chips or line.cards then
                local chips, cards = Tower.reward(app.project, floor())
                if line.chips then return "Starchips, first win", chips and tostring(chips) or "None" end
                return "Cards, first win", #cards .. " cards"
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
        found = {}
        local wanted = search:lower()
        for id = 1, app.project:opponents() do
            local name = app.project:opponent_name(id)
            if wanted == "" or name:lower():find(wanted, 1, true) or tostring(id) == wanted then found[#found + 1] = id end
        end
        for _, each in ipairs(app.project:added_rows()) do
            if wanted == "" or each.name:lower():find(wanted, 1, true) or each.key:lower():find(wanted, 1, true) then
                found[#found + 1] = each.key
            end
        end
        w:scroll_to("tower_found", 1)
    end

    local function press_line(line)
        if line.deck or line.chips or line.cards then return -- second half
        elseif type(Tower.get(at == 0 and app.project:member("tower") or floor(), line.field)) == "table" then
            return -- conditions kept: a press leaves them
        elseif line.field.kind == "choice" then -- a press takes the next one
            local value = Tower.get(at == 0 and app.project:member("tower") or floor(), line.field)
            local choices, next_ = line.field.choices, 1
            for i, choice in ipairs(choices) do if choice[1] == value then next_ = i % #choices + 1 end end
            local now = choices[next_][1]
            if now == line.field.game then now = nil end
            put(line.field, now)
        elseif line.field.kind == "duelist" then
            adding, search = true, ""
            filter()
            focus("tower_search")
        else
            open = line.field
            w:focus("tower_value", line.field.kind ~= "text")
        end
    end

    function screen.act(action)
        local key, project = action.id, app.project
        local typing, number = action.kind == "change", math.tointeger(tonumber(action.text))
        if key == "tower_rows" then at, row = action.row - 1, 1 shut()
        elseif key == "tower_new" or key == "tower_copy" then
            at, row = Tower.add(project, key == "tower_copy" and at or nil), 1
            shut()
            w:scroll_to("tower_rows", at + 1)
            if key == "tower_new" then
                adding, search = true, ""
                filter()
                focus("tower_search")
            end
        elseif key == "tower_up" then
            at = Tower.move(project, at, -1)
            w:scroll_to("tower_rows", at + 1)
        elseif key == "tower_remove" then
            Tower.remove(project, at)
            at = math.max(1, at - 1)
            shut()
        elseif key == "tower_lines" then
            row = action.row
            if not action.keys then press_line(lines()[row]) end
        elseif key == "tower_done" then shut()
        elseif key == "tower_value" and open then
            local value = action.text
            if open.kind == "number" or open.key == "drops" then
                if value == "" then put(open, nil)
                elseif open.key == "drops" and value == "player" then put(open, "player")
                elseif number and number >= (open.low or 0) and number <= (open.high or 999999) then put(open, number) end
            elseif value == "" then if open.key ~= "name" then put(open, nil) end
            else put(open, value) end
            typed = typing and action.text or nil
        elseif key == "tower_player" then
            put(open or Tower.FIELDS[6], "player")
        elseif key == "tower_cancel" then adding = false
        elseif key == "tower_search" then
            if typing then
                search = action.text
                filter()
            elseif action.enter then
                if found[1] then screen.act({id = "tower_found", kind = "row", row = 1}) else focus("tower_search") end
            end
        elseif key == "tower_found" and found[action.row] and not action.keys then
            local who = found[action.row]
            local written = who
            if type(who) == "number" then
                local name = project:opponent_name(who)
                written = project:opponent_of(name) == who and name or who
            elseif not project:added_row(who) then written = project:opponent_of(who) or who end
            Tower.set(project, at, "duelist", written)
            adding = false
        end
    end

    return screen
end

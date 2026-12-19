-- The game's numbers the mod open changes: the groups on the left, the numbers of one on the right, and the one pressed over
-- them, to be typed. What they are is numbers.lua's to say.
return function(app)
    local ui, w = app.ui, app.w
    local Numbers = ui.include("numbers.lua")
    local group, row, open, typed = 1, 1, false, nil
    local screen = {}

    local function fields() return Numbers.fields(app.project, group) end

    function screen.shown()
        group, row, open, typed = 1, 1, false, nil
        w:scroll_to("numbers", 1)
    end

    -- Escape leaves the number, then the screen.
    function screen.back()
        if not open then return false end
        open, typed = false, nil
        return true
    end

    local function said(field)
        local value, own = Numbers.get(app.project, field)
        return value and tostring(value) or "Not set", own
    end

    local function draw_number(x, y, width, gap, field)
        local u = ui.unit
        local button = ui.text_width("Done") + 24 * u
        local value, own = said(field)
        local typing = ui.text_width("-99999999") + 24 * u
        w:label(x, y, width - button - typing - 2 * gap, field.label)
        w:field("number", x + width - button - typing - gap, y, typing, typed or own and value or "",
                {digits = true, signed = field.low < 0, max = 8, placeholder = value})
        w:button("number_done", x + width - button, y, button, "Done")
        y = y + w.row + gap
        w:label(x, y, width, string.format("%s: %d to %d", field.hint, field.low, field.high), app.colors.muted)
        w:button("number_reset", x, y + w.row + gap, ui.text_width("As the game has it") + 24 * u, "As the game has it", {disabled = not own})
    end

    function screen.draw(top, width, height)
        local gap = 12 * ui.unit
        local left = width * 3 // 10
        local y = top + gap
        w:list("groups", gap, y, left - gap, height - y - gap, #Numbers.GROUPS, function(i)
            local count = 0
            for _, field in ipairs(Numbers.fields(app.project, i)) do
                if select(2, Numbers.get(app.project, field)) then count = count + 1 end
            end
            return Numbers.GROUPS[i].title, count > 0 and tostring(count) or nil
        end, group)
        local x, list = left + gap, fields()
        if open and list[row] then return draw_number(x, y, width - x - gap, gap, list[row]) end
        w:list("numbers", x, y, width - x - gap, height - y - gap, #list, function(i)
            local value, own = said(list[i])
            return list[i].label, own and value or value .. "  (not the mod's)"
        end, row)
    end

    function screen.act(action)
        local key = action.id
        if key == "groups" then
            group, row, open, typed = action.row, 1, false, nil
            w:scroll_to("numbers", 1)
        elseif key == "numbers" then
            row = action.row
            if not action.keys then
                open, typed = true, nil
                w:focus("number", true)
            end
        elseif key == "number" then
            local field = fields()[row]
            local number = math.tointeger(tonumber(action.text))
            if action.text == "" or number and number >= field.low and number <= field.high then
                Numbers.set(app.project, field, number)
            end
            typed = action.kind == "change" and action.text or nil
        elseif key == "number_reset" then Numbers.set(app.project, fields()[row], nil)
        elseif key == "number_done" then open, typed = false, nil end
    end

    return screen
end

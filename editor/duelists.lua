-- The duelists of the mod open: its entries as the game reads them (duelists.c read_one_duelist),
-- one list, the entry chosen below it with what it is and what the game says of it, and the
-- buttons that add or take one away.
return function(app)
    local ui, w = app.ui, app.w
    local selected = nil             -- the key of the entry chosen ("f2", "a1")
    local adding = false
    local add_search, add_id, add_name = "", "", ""
    local add_base = 1               -- the stock duelist picked
    local add_why = nil              -- why the entry was not added
    local name_why = nil             -- why the name was not taken
    local screen = {}

    function screen.shown()
        selected, adding, add_search, add_id, add_name, add_base, add_why, name_why = nil, false, "", "", "", 1, nil, nil
    end

    -- Escape leaves the add panel, then the screen.
    function screen.back()
        if not adding then return false end
        adding = false
        return true
    end

    local function rows() return app.project:duelist_rows() end

    -- The place of an entry by its key: a key is one entry's, an identity may be two's.
    local function row_at(list, key)
        if not key then return nil end
        for i, row in ipairs(list) do if row.key == key then return i end end
        return nil
    end

    -- The first row of an identity the game does not refuse: the one a name edit or a removal acts on
    -- (project.lua reads the first entry of an id, a later duplicate being refused).
    local function named_at(list, identity)
        for i, row in ipairs(list) do if row.identity == identity and not row.refused then return i end end
        return nil
    end

    -- Whether a row after `at` keeps its place identity: one without an id, or one refused and so
    -- never placed. Taking `at` away would renumber it (project.lua remove_duelist refuses that).
    local function renumbers(list, at)
        for i = at + 1, #list do if list[i].positional or list[i].refused then return true end end
        return false
    end

    -- The stock duelists the search finds: their ids.
    local function found_stock()
        local out, wanted = {}, add_search:lower()
        for id = 1, app.project:stock_count() do
            local name = app.project:stock_name(id)
            if wanted == "" or name:lower():find(wanted, 1, true) or tostring(id) == wanted then out[#out + 1] = id end
        end
        return out
    end

    local function draw_add(x, y, room, height, gap)
        local u = ui.unit
        local tag = ui.text_width("Search") + 8 * u
        w:label(x, y, tag, "Search", app.colors.muted)
        w:field("add_search", x + tag, y, room - tag, add_search,
                {max = 30, keeps = true, placeholder = "A stock duelist's name"})
        y = y + w.row + gap // 2
        local found, at = found_stock(), nil
        for i, id in ipairs(found) do if id == add_base then at = i end end
        local list_height = math.max(height - y - 4 * (w.row + gap // 2), w.row)
        w:list("stock", x, y, room, list_height, #found, function(i)
            return string.format("%03d  %s", found[i], app.project:stock_name(found[i]))
        end, at)
        y = y + list_height + gap // 2
        local id_tag = ui.text_width("Id") + 8 * u
        w:label(x, y, id_tag, "Id", app.colors.muted)
        w:field("add_id", x + id_tag, y, room - id_tag, add_id, {max = 63, placeholder = "An id"})
        y = y + w.row + gap // 2
        local name_tag = ui.text_width("Name") + 8 * u
        w:label(x, y, name_tag, "Name", app.colors.muted)
        w:field("add_name", x + name_tag, y, room - name_tag, add_name,
                {max = app.project.DUELIST_NAME_MAX - 1, placeholder = "A name (none: its base's)"})
        y = y + w.row + gap // 2
        local button = (room - gap) // 2
        w:button("add_duelist", x, y, button, "Add")
        w:button("cancel_add", x + button + gap, y, button, "Cancel")
        y = y + w.row + gap // 2
        if add_why then w:label(x, y, room, add_why, app.colors.muted) end
    end

    function screen.draw(top, width, height)
        local u, gap = ui.unit, 12 * ui.unit
        local x, room = gap, width - 2 * gap
        local y = top + gap // 2
        w:label(x, y, room, "This mod's duelists, as the game reads them.", app.colors.muted)
        y = y + w.row
        w:label(x, y, room, "Slots depend on the other mods; duelists/<id>.json is not read here.", app.colors.muted)
        y = y + w.row + gap // 2
        if adding then return draw_add(x, y, room, height, gap) end
        local list = rows()
        local at = row_at(list, selected)
        if selected and not at then selected = nil end
        local row = at and list[at] or nil
        -- The buttons first, so the detail and the list can take what is left.
        local button = (room - gap) // 2
        local locked_list = app.project.duelist_lock ~= nil
        local refused_remove = row ~= nil and not row.locked and renumbers(list, at)
        local can_remove = row ~= nil and not row.locked and not refused_remove and named_at(list, row.identity) == at
        w:button("add", x, y, button, "Add a duelist...", {disabled = locked_list})
        w:button("remove", x + button + gap, y, button, "Remove", {disabled = not can_remove})
        y = y + w.row + gap // 2
        if locked_list then
            w:label(x, y, room, app.project:duelists_note() or "", app.colors.muted)
            y = y + w.row
        elseif row then
            w:label(x, y, room, "Identity: " .. tostring(row.identity), app.colors.text)
            y = y + w.row
            local base = row.base and string.format("%d  %s", row.base, tostring(row.stock_name)) or "-"
            w:label(x, y, room, (row.kind == "replace" and "Replaces " or "Copies ") .. base, app.colors.text)
            y = y + w.row
            -- Its name: edited only where the row is the one the game reads (not a refused duplicate).
            -- The field is the entry's own name, empty when it has none (the base's is shown above).
            if named_at(list, row.identity) == at and not row.locked then
                local own = row.own_name and row.name or ""
                w:field("duelist_name", x, y, room, own,
                        {max = app.project.DUELIST_NAME_MAX - 1, placeholder = "Its name (none: its base's)"})
                if name_why then
                    y = y + w.row
                    w:label(x, y, room, name_why, app.colors.muted)
                end
            else
                w:label(x, y, room, "Name: " .. tostring(row.name or ""), app.colors.muted)
            end
            y = y + w.row
            if not row.refused then
                -- A duelist plays with its base's deck and drops until they are edited, under the key the game
                -- knows it by, "<mod>:<id>" (duelists.c read_one_duelist). An entry without an id has none.
                if row.positional then
                    w:label(x, y, room, "No id of its own: give it an id to name its deck and drops", app.colors.muted)
                elseif row.kind == "copy" and not app.project:added_row(app.project:mod_id() .. ":" .. row.identity) then
                    w:label(x, y, room, "The game has no place or name for a deck and drops of its own", app.colors.muted)
                elseif row.kind == "copy" then
                    w:label(x, y, room, "Its deck and drops start as its base's: they are in the Decks and Drops tabs",
                            app.colors.muted)
                else
                    w:label(x, y, room, "Its deck and drops are its stock duelist's, in the Decks and Drops tabs",
                            app.colors.muted)
                end
                y = y + w.row
            end
            if #row.badges > 0 then
                w:label(x, y, room, "Kept as they are: " .. table.concat(row.badges, ", "), app.colors.muted)
                y = y + w.row
            end
            local note = row.locked_why or row.refused
            if note then
                w:label(x, y, room, note, app.colors.muted)
                y = y + w.row
            end
            if refused_remove then
                w:label(x, y, room, "Removing it would renumber the entries after it", app.colors.muted)
                y = y + w.row
            end
        else
            w:label(x, y, room, "Pick an entry below", app.colors.muted)
            y = y + w.row
        end
        y = y + gap // 2
        w:list("duelists", x, y, room, math.max(height - y - gap, w.row), #list, function(i)
            local each = list[i]
            local right
            if each.refused then right = "refused"
            elseif each.locked then right = "locked"
            else right = (each.kind == "replace" and "replaces " or "copies ") .. tostring(each.base or "-") end
            return string.format("%s  %s", tostring(each.identity), tostring(each.name or "")), right
        end, at)
    end

    function screen.act(action)
        local key, kind = action.id, action.kind
        local list = rows()
        if key == "duelists" and action.row then
            selected = list[action.row] and list[action.row].key
            name_why = nil -- the note was the last row's
        elseif key == "duelist_name" and selected then
            -- Every change is the row's name at once: the field shows what the project has.
            if kind == "change" then
                local at = row_at(list, selected)
                local row = at and list[at]
                if row and named_at(list, row.identity) == at and not row.locked then
                    local renamed, why = app.project:set_duelist_name(row.identity, action.text ~= "" and action.text or nil)
                    if renamed then
                        name_why = nil
                    else
                        -- The C refuses it (32 bytes or more: collect_duelists), so the screen says so.
                        name_why = why or string.format("A name is under %d bytes", app.project.DUELIST_NAME_MAX)
                    end
                end
            end
        elseif key == "remove" and selected then
            local at = row_at(list, selected)
            local row = at and list[at]
            if row then
                local removed, why = app.project:remove_duelist(row.identity)
                if removed then selected, name_why = nil, nil else name_why = why end
            end
        elseif key == "add" then
            -- A fresh panel: what was typed for a last try is not carried into this one.
            adding, add_why, add_search, add_id, add_name = true, nil, "", "", ""
        elseif key == "cancel_add" then
            adding = false
        elseif key == "add_search" and kind == "change" then
            add_search = action.text
        elseif key == "stock" and action.row then
            add_base = found_stock()[action.row] or add_base
        elseif key == "add_id" and kind == "change" then
            add_id = action.text
        elseif key == "add_name" and kind == "change" then
            add_name = action.text
        elseif key == "add_duelist" then
            add_why = nil
            if add_id == "" then add_why = "Give it an id"
            elseif #add_id >= app.project.DUELIST_KEY_MAX then
                add_why = string.format("An id is under %d letters", app.project.DUELIST_KEY_MAX)
            elseif not utf8.len(add_id) then add_why = "An id is text the game can show"
            else
                for _, row in ipairs(list) do
                    if row.identity == add_id then add_why = "That id is taken" end
                end
            end
            if not add_why then
                local added, why = app.project:add_duelist(add_base, add_id, add_name ~= "" and add_name or nil)
                if added then
                    add_id, add_name, adding = "", "", false
                elseif add_name ~= "" and #add_name >= app.project.DUELIST_NAME_MAX then
                    -- The C refuses it (32 bytes or more: collect_duelists), so the panel says so.
                    add_why = string.format("A name is under %d bytes", app.project.DUELIST_NAME_MAX)
                else
                    add_why = why or "It could not be added"
                end
            end
        end
    end

    return screen
end

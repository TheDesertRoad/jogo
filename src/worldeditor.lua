-- Standalone world-map editor. All map content is stored in assets/worlds/*.txt.
local W = require("src.world")
local R = require("src.res")
local O = require("src.options")
local E = { name = "overworld", mode = "tiles", camx = 0, camy = 0, zoom = 2, tileIndex = 1, npcIndex = 1, selected = nil, pathStart = nil }
local T = 16
local floor, min, max, abs = math.floor, math.min, math.max, math.abs

local function cycle(list, value, direction)
    if #list == 0 then return 1 end
    local i = 1
    for n, v in ipairs(list) do if v == value then i = n; break end end
    return (i - 1 + direction) % #list + 1
end

local function cursor()
    local x, y = love.mouse.getPosition()
    return (x / E.zoom + E.camx) / T, ((y - 34) / E.zoom + E.camy) / T
end

local function nearestNode(x, y)
    local best, dist
    for _, n in ipairs(E.data.nodes) do
        local dx, dy = n.x - x, n.y - y
        local d = dx * dx + dy * dy
        if d <= 4 and (not dist or d < dist) then best, dist = n, d end
    end
    return best
end

local function setSelection(kind, item)
    E.selected = item and { kind = kind, item = item } or nil
end

local function pathAt(x, y)
    local nodes = {}
    for _, n in ipairs(E.data.nodes or {}) do nodes[tostring(n.name)] = n end
    local best, bestD
    for _, path in ipairs(E.data.paths or {}) do
        local a, b = nodes[tostring(path.from or "")], nodes[tostring(path.to or "")]
        if a and b then
            local dx, dy = b.x - a.x, b.y - a.y
            local len2 = dx * dx + dy * dy
            local t = len2 > 0 and max(0, min(1, ((x-a.x)*dx + (y-a.y)*dy) / len2)) or 0
            local qx, qy = a.x + dx*t, a.y + dy*t
            local d = (x-qx)^2 + (y-qy)^2
            if d <= 0.55*0.55 and (not bestD or d < bestD) then best, bestD = path, d end
        end
    end
    return best
end

function E.open(name, returnState)
    E.name = tostring(name or "overworld"):gsub("[^%w_%- ]", "")
    if E.name == "" then E.name = "overworld" end
    E.data = W.loadData(E.name)
    E.data.name = E.name
    E.data.width = tonumber(E.data.width) or 60
    E.data.height = tonumber(E.data.height) or 45
    E.data.bg = E.data.bg or "bg_overworld"
    E.data.music = E.data.music or "Overworld"
    E.data.start_node = E.data.start_node or "start"
    E.data.tiles, E.data.nodes, E.data.paths = E.data.tiles or {}, E.data.nodes or {}, E.data.paths or {}
    E.data.entities, E.data.pathPoints = E.data.entities or {}, E.data.pathPoints or {}
    E.pathPointName = E.pathPointName or "player_route"
    E.returnState = returnState or "title"
    E.camx, E.camy, E.zoom = 0, 0, 2
    E.mode, E.selected, E.pathStart, E.input, E.message = "tiles", nil, nil, nil, ""
    E.tileIndex, E.npcIndex = max(1, E.tileIndex), max(1, E.npcIndex)
end

local function save()
    local ok, err = W.saveData(E.data, E.name)
    E.message = ok and "World saved: assets/worlds/" .. E.name .. ".txt" or ("Save failed: " .. tostring(err))
    return ok
end

local function ask(label, initial, done)
    E.input = { label = label, text = tostring(initial or ""), done = done }
end

local function editSelection()
    if not E.selected then
        ask("World properties: key=value", "title=" .. tostring(E.data.title or E.name), function(v)
            local k, value = v:match("^([%w_]+)=(.*)$")
            if k then E.data[k] = tonumber(value) or value; E.message = "World property updated" end
        end)
        return
    end
    local sel = E.selected
    local item = sel.item
    local initial = ""
    for k, v in pairs(item) do
        if k ~= "id" then initial = k .. "=" .. tostring(v); break end
    end
    ask(sel.kind .. " property: key=value", initial, function(v)
        local k, value = v:match("^([%w_]+)=(.*)$")
        if k then item[k] = tonumber(value) or value; E.message = sel.kind .. " updated" end
    end)
end

function E.key(k)
    if E.input then
        if O.matches("ui_confirm", k) or k == "return" then E.input.done(E.input.text); E.input = nil
        elseif O.matches("ui_cancel", k) or k == "escape" then E.input = nil
        elseif O.matches("ui_backspace", k) then E.input.text = E.input.text:sub(1, -2) end
        return
    end
    if k == "escape" then save(); return "close" end
    if k == "tab" then
        local modes = { "tiles", "entities", "nodes", "paths", "path_points" }
        E.mode = modes[cycle(modes, E.mode, 1)]
        E.pathStart = nil
    elseif k == "1" then E.mode = "tiles"
    elseif k == "2" then E.mode = "entities"
    elseif k == "3" then E.mode = "nodes"
    elseif k == "4" then E.mode = "paths"
    elseif k == "5" then E.mode = "path_points"
    elseif k == "[" then
        if E.mode == "tiles" then E.tileIndex = cycle(R.tileList, E.tileIndex, -1) else E.npcIndex = cycle(R.npcList, E.npcIndex, -1) end
    elseif k == "]" then
        if E.mode == "tiles" then E.tileIndex = cycle(R.tileList, E.tileIndex, 1) else E.npcIndex = cycle(R.npcList, E.npcIndex, 1) end
    elseif (k == "left" or k == "right" or k == "up" or k == "down") and E.selected and O.down("editor_ctrl") then
        local q = E.selected.item
        if q.x ~= nil then q.x = (tonumber(q.x) or 0) + (k == "left" and -1 or k == "right" and 1 or 0) end
        if q.y ~= nil then q.y = (tonumber(q.y) or 0) + (k == "up" and -1 or k == "down" and 1 or 0) end
    elseif k == "left" then E.camx = max(0, E.camx - 80 / E.zoom)
    elseif k == "right" then E.camx = E.camx + 80 / E.zoom
    elseif k == "up" then E.camy = max(0, E.camy - 80 / E.zoom)
    elseif k == "down" then E.camy = E.camy + 80 / E.zoom
    elseif k == "=" or k == "+" then E.zoom = min(4, E.zoom + 1)
    elseif k == "-" then E.zoom = max(1, E.zoom - 1)
    elseif k == "n" and O.down("editor_ctrl") then
        ask("New world TXT name", "world2", function(v)
            v = tostring(v or ""):gsub("[^%w_%- ]", "")
            if v ~= "" then
                local keep = E.returnState
                E.open(v, keep)
                E.data.title = v
                E.message = "New world: " .. v
            end
        end)
    elseif k == "o" and O.down("editor_ctrl") then
        ask("Open world TXT name", E.name, function(v)
            v = tostring(v or ""):gsub("[^%w_%- ]", "")
            if v ~= "" then local keep = E.returnState; E.open(v, keep) end
        end)
    elseif k == "s" and O.down("editor_ctrl") then save()
    elseif k == "s" then save()
    elseif k == "e" or k == "return" then editSelection()
    elseif k == "delete" or k == "backspace" then
        if E.selected then
            local list = E.selected.kind == "tile" and E.data.tiles
                or E.selected.kind == "node" and E.data.nodes
                or E.selected.kind == "path" and E.data.paths
                or E.selected.kind == "path_point" and E.data.pathPoints
                or E.selected.kind == "entity" and E.data.entities
            if list then
                for i = #list, 1, -1 do if list[i] == E.selected.item then table.remove(list, i); break end end
            end
            E.selected = nil
        end
    elseif k == "n" then E.mode = "nodes"
    elseif k == "p" then E.mode = "paths"
    elseif k == "t" then
        ask("World path-point track name", E.pathPointName or "player_route", function(v)
            v = tostring(v or ""):gsub("[^%w_%-]", "")
            if v ~= "" then E.pathPointName = v; E.mode = "path_points" end
        end)
    elseif k == "v" then
        local profile
        for _, section in ipairs(E.data.sections or {}) do
            if section.id == "player_world_path" then profile = section; break end
        end
        if not profile then
            profile = { id = "player_world_path", speed = 70, image = "player.png", frame_w = 16,
                frame_h = 16, frames = 4, fps = 8, walk = "0,1,2,3", idle = "0", scale = 1 }
            E.data.sections = E.data.sections or {}
            E.data.sections[#E.data.sections + 1] = profile
        end
        setSelection("player_world_path", profile); editSelection()
    elseif k == "w" then setSelection(nil, nil); editSelection()
    elseif k == "h" then E.message = "1 tiles · 2 entities · 3 nodes · 4 paths · 5 path points · T path-point track name · V player_world_path · [ ] palette · E edit · Ctrl+S save · Esc save/close" end
end

function E.text(text)
    if E.input then E.input.text = E.input.text .. text end
end

function E.mouse(x, y, button)
    if E.input or y < 34 or y > love.graphics.getHeight() - 28 then return end
    local tx, ty = (x / E.zoom + E.camx) / T, ((y - 34) / E.zoom + E.camy) / T
    local gx, gy = floor(tx + 0.5), floor(ty + 0.5)
    if button == 2 then
        if E.mode == "paths" then
            local path = pathAt(tx, ty)
            if path then
                for i = #E.data.paths, 1, -1 do if E.data.paths[i] == path then table.remove(E.data.paths, i); break end end
                if E.selected and E.selected.item == path then E.selected = nil end
            end
            return
        elseif E.mode == "path_points" then
            local found
            for i = #E.data.pathPoints, 1, -1 do
                local q = E.data.pathPoints[i]
                if abs((tonumber(q.x) or 0) - tx) <= 0.75 and abs((tonumber(q.y) or 0) - ty) <= 0.75 then
                    table.remove(E.data.pathPoints, i); found = true; break
                end
            end
            if not found then E.message = "No path point at cursor" end
            E.selected = nil
            return
        elseif E.mode == "tiles" then
            for i = #E.data.tiles, 1, -1 do
                local q = E.data.tiles[i]
                if floor(q.x) == floor(tx) and floor(q.y) == floor(ty) then table.remove(E.data.tiles, i); break end
            end
        else
            local node = nearestNode(tx, ty)
            if node then
                for i = #E.data.nodes, 1, -1 do if E.data.nodes[i] == node then table.remove(E.data.nodes, i); break end end
            else
                for i = #E.data.entities, 1, -1 do
                    local q = E.data.entities[i]
                    if floor(q.x) == floor(tx) and floor(q.y) == floor(ty) then table.remove(E.data.entities, i); break end
                end
            end
        end
        E.selected = nil
        return
    end
    if button == 3 then
        local node = nearestNode(tx, ty)
        if node then setSelection("node", node); return end
        local path = pathAt(tx, ty)
        if path then setSelection("path", path); return end
        for i = #E.data.pathPoints, 1, -1 do
            local q = E.data.pathPoints[i]
            if abs((tonumber(q.x) or 0) - tx) <= 0.75 and abs((tonumber(q.y) or 0) - ty) <= 0.75 then
                setSelection("path_point", q); return
            end
        end
        for i = #E.data.entities, 1, -1 do
            local q = E.data.entities[i]
            if abs((tonumber(q.x) or 0) - tx) <= 0.75 and abs((tonumber(q.y) or 0) - ty) <= 0.75 then
                setSelection("entity", q); return
            end
        end
        for i = #E.data.tiles, 1, -1 do
            local q = E.data.tiles[i]
            if floor(q.x) == floor(tx) and floor(q.y) == floor(ty) then setSelection("tile", q); return end
        end
        return
    end
    if button ~= 1 then return end
    if E.mode == "tiles" then
        local id = R.tileList[E.tileIndex]
        if not id then return end
        local found
        for _, q in ipairs(E.data.tiles) do if floor(q.x) == gx and floor(q.y) == gy then found = q; break end end
        if found then found.tile = id else
            found = { x = gx, y = gy, tile = id }
            E.data.tiles[#E.data.tiles + 1] = found
        end
        setSelection("tile", found)
    elseif E.mode == "entities" then
        for i = #E.data.entities, 1, -1 do
            local existing = E.data.entities[i]
            if abs((tonumber(existing.x) or 0) - tx) <= 0.75 and abs((tonumber(existing.y) or 0) - ty) <= 0.75 then
                setSelection("entity", existing)
                return
            end
        end
        local id = R.npcList[E.npcIndex]
        if not id then return end
        local q = { npc = id, x = gx, y = gy, name = id .. "_" .. tostring(#E.data.entities + 1) }
        E.data.entities[#E.data.entities + 1] = q
        setSelection("entity", q)
    elseif E.mode == "nodes" then
        local node = nearestNode(tx, ty)
        if node then setSelection("node", node)
        else
            local name = "node_" .. tostring(#E.data.nodes + 1)
            node = { name = name, title = name, x = gx, y = gy, level = "", radius = 8, visible = 1 }
            E.data.nodes[#E.data.nodes + 1] = node
            setSelection("node", node)
        end
    elseif E.mode == "path_points" then
        local pathName = tostring(E.pathPointName or "player_route")
        local order = 1
        for _, q in ipairs(E.data.pathPoints) do
            if tostring(q.path or "") == pathName then order = order + 1 end
        end
        local point = { path = pathName, order = order, x = gx, y = gy }
        E.data.pathPoints[#E.data.pathPoints + 1] = point
        setSelection("path_point", point)
    elseif E.mode == "paths" then
        local node = nearestNode(tx, ty)
        if not node then
            local path = pathAt(tx, ty)
            if path then setSelection("path", path) else E.message = "Click a world node to connect it" end
            return
        end
        if not E.pathStart then E.pathStart = node; E.message = "Select the destination node"; return end
        if E.pathStart ~= node then
            local path = { name = tostring(E.pathStart.name) .. "_to_" .. tostring(node.name), from = E.pathStart.name, to = node.name, active = 1, width = 4 }
            E.data.paths[#E.data.paths + 1] = path
            setSelection("path", path)
        end
        E.pathStart = nil
    end
end

function E.wheel(y)
    if E.mode == "tiles" then E.tileIndex = cycle(R.tileList, E.tileIndex, y > 0 and -1 or 1)
    elseif E.mode == "entities" then E.npcIndex = cycle(R.npcList, E.npcIndex, y > 0 and -1 or 1)
    else E.zoom = max(1, min(4, E.zoom + (y > 0 and 1 or -1))) end
end

function E.draw()
    if not E.data then return end
    local g = love.graphics
    local sw, sh = g.getDimensions()
    g.clear(0.07, 0.08, 0.12)
    local now = love.timer.getTime()
    local bg = R.backgrounds[E.data.bg or "bg_overworld"]
    if bg then R.background(E.data.bg, E.camx, E.camy, sw / E.zoom, sh / E.zoom, E.zoom, 34) end
    g.push(); g.translate(0, 34); g.scale(E.zoom); g.translate(-E.camx, -E.camy)
    for _, tile in ipairs(E.data.tiles) do
        local d = R.tiles[tostring(tile.tile or tile.id or "")]
        if d then R.draw(d, tile.x * T, tile.y * T, now) end
    end
    for _, path in ipairs(E.data.paths) do
        local a, b
        for _, n in ipairs(E.data.nodes) do if n.name == path.from then a = n elseif n.name == path.to then b = n end end
        if a and b then
            local active = tonumber(path.active or 1) ~= 0
            local color = E.selected and E.selected.item == path and { 0.3, 1, 0.5 } or (active and { 0.95, 0.77, 0.35 } or { 0.35, 0.35, 0.4 })
            g.setColor(color); g.setLineWidth(tonumber(path.width) or 4)
            g.line(a.x * T, a.y * T, b.x * T, b.y * T)
        end
    end
    g.setLineWidth(1)
    for _, node in ipairs(E.data.nodes) do
        g.setColor(0.12, 0.15, 0.2); g.circle("fill", node.x * T, node.y * T, 12)
        g.setColor(1, 0.82, 0.3); g.circle("line", node.x * T, node.y * T, 9)
        g.print(tostring(node.name), node.x * T + 10, node.y * T - 7)
    end
    local byPath = {}
    for _, point in ipairs(E.data.pathPoints or {}) do
        local key = tostring(point.path or "player_route")
        byPath[key] = byPath[key] or {}
        byPath[key][#byPath[key] + 1] = point
    end
    for _, points in pairs(byPath) do
        table.sort(points, function(a, b) return (tonumber(a.order) or 0) < (tonumber(b.order) or 0) end)
        for i = 2, #points do
            g.setColor(0.65, 0.55, 1, 0.85)
            g.setLineWidth(2)
            g.line(points[i-1].x*T, points[i-1].y*T, points[i].x*T, points[i].y*T)
        end
        for _, point in ipairs(points) do
            g.setColor(0.72, 0.58, 1)
            g.circle("fill", point.x*T, point.y*T, 3)
        end
    end
    for _, entity in ipairs(E.data.entities) do
        local d = R.npcs[tostring(entity.npc or entity.entity or "")]
        if d then R.draw(d, entity.x * T, entity.y * T, now) end
    end
    if E.selected then
        local q = E.selected.item
        local x, y = (tonumber(q.x) or 0) * T, (tonumber(q.y) or 0) * T
        g.setColor(0.3, 1, 0.45); g.rectangle("line", x - 3, y - 3, 22, 22)
    end
    g.pop()
    g.setColor(0.08, 0.09, 0.14); g.rectangle("fill", 0, 0, sw, 34); g.rectangle("fill", 0, sh - 28, sw, 28)
    g.setColor(1, 1, 1)
    local palette = E.mode == "tiles" and R.tileList[E.tileIndex] or E.mode == "entities" and R.npcList[E.npcIndex] or ""
    g.print("WORLD EDITOR  " .. E.name .. "   Mode: " .. E.mode .. "   Asset: " .. tostring(palette or "-"), 8, 9)
    g.print("Tab/1-5 modes · [ ] asset · click place/select · middle-click pick · Ctrl+arrows move · E properties · T track name · V player_world_path · Ctrl+N new · Ctrl+O open · Ctrl+S save · Esc close", 8, sh - 21)
    if E.message and E.message ~= "" then g.setColor(1, 0.85, 0.3); g.print(E.message, 8, 40) end
    if E.input then
        g.setColor(0, 0, 0, 0.92); g.rectangle("fill", sw / 2 - 220, sh / 2 - 35, 440, 70)
        g.setColor(1, 1, 1); g.print(E.input.label, sw / 2 - 208, sh / 2 - 23)
        g.print(E.input.text .. "_", sw / 2 - 208, sh / 2 + 2)
    end
    g.setColor(1,1,1)
end

function E.release() end
function E.mousemoved() end
function E.drop() end
return E

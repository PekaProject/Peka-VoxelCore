-- Clients identify the targeted device. The server traces the full D-Link route and applies world
-- rules.
local chassis = require("peka:chassis")
local terminal = require("peka:terminal")
local monitors = require("peka:monitors")
local wire = require("peka:multiplayer/wire")
local bay = require("peka:bay")
local usb = require("peka:usb")
local ethernet = require("peka:ethernet")
local open, command = wire.open, wire.command
local M = { slots = #chassis.hardware.slots + usb.count }

function M.distance(p, x, y, z)
    return (p.x + .5 - x) ^ 2 + (p.y + .5 - y) ^ 2 + (p.z + .5 - z) ^ 2
end

function M.reachable(link, pid, p)
    local x, y, z = player.get_pos(pid)
    if not x or not (M.distance(p, x, y, z) <= 64) then return false end
    return not link.allowed or link.allowed(pid, p.x, p.y, p.z)
end

local function portable(pid)
    local bag, slot = player.get_inventory(pid)
    return inventory.get(bag, slot) == item.index("peka:d2_pt80")
end

function M.items(box)
    local data = {}
    for i = 1, M.slots do data[i] = wire.word(inventory.get(box.inv, i - 1)) end
    local medium = bay.read(box)
    data[M.slots + 1] = wire.word(medium and item.index(medium.name) or 0)
    return table.concat(data)
end

function M.flags(box)
    return (box.open and 1 or 0) + (terminal.powered(box) and 2 or 0)
end

function M.snapshot(box, pid)
    local flags = M.flags(box)
        + (terminal.asleep(box) and 4 or 0)
        + (terminal.inBackground(box) and 8 or 0)
        + (terminal.stalled(box) and 16 or 0)
        + ((portable(pid) or monitors.primary(box)) and 32 or 0)
        + (terminal.plan(box) and 64 or 0)
    return string.char(flags, chassis.background(box)) .. M.items(box)
end

local function display(box, anchor, panel, keyboard)
    local cell = keyboard and anchor or panel and panel.cells[1] or box
    return {
        box = box, anchor = anchor, cell = cell, head = panel and panel.output or 0,
        mode = keyboard and 2 or panel and panel.glass.mode or 3
    }
end

function M.screen(box, pid)
    if portable(pid) then return display(box, box) end
    local panel = monitors.primary(box)
    if panel then return display(box, box, panel) end
    return nil, "Монитор недоступен"
end

function M.valid(link, user, s)
    local box = s.box
    if not M.reachable(link, user.pid, s.anchor) then return false end
    if s.router then return block.get(box.x, box.y, box.z) == block.index("peka:router") end
    if not chassis.valid(box) then return false end
    if not s.mode then return true end
    if not terminal.powered(box) or link.allowed and not link.allowed(user.pid, box.x, box.y, box.z) then return false end
    if s.mode == 3 then return portable(user.pid) end
    local p = s.cell
    if link.allowed and not link.allowed(user.pid, p.x, p.y, p.z) then return false end
    local g = monitors.at(p.x, p.y, p.z)
    if not g or g.off or not g.source or g.source.key ~= box.key then return false end
    if s.mode == 2 then
        local pc = terminal.machine(box)
        return g.kind == "keyboard" and (not g.pin or g.output == s.head)
            and (not pc or pc.monitors and #pc.monitors[s.head] > 0)
    end
    if g.kind or g.output ~= s.head then return false end
    if s.anchor ~= box then
        local a = s.anchor
        local original = monitors.at(a.x, a.y, a.z)
        if not original or not original.source or original.source.key ~= box.key then return false end
    end
    return true
end

local function monitor(p, action, busy, allowed)
    local g = monitors.at(p.x, p.y, p.z)
    if not g or g.off then return end
    local source = g.source
    if source and allowed and not allowed(source) then return end
    if g.kind == "speakers" then
        if not source or not busy(source.key) then monitors.mute(p.x, p.y, p.z) end
        return
    end
    if not g.kind and action == open.switch then
        if allowed then
            for _, cell in ipairs(g.cells) do if not allowed(cell) then return end end
        end
        if not source or not busy(source.key) then monitors.switch(g) end
        return
    end
    if not source then return end
    local box = chassis.get(source.x, source.y, source.z)
    if not box or box.layout.portable then return end
    if g.kind == "keyboard" then
        local panel = monitors.target(p.x, p.y, p.z) or monitors.primary(box, g.pin and g.output)
        if panel then return display(box, p, panel, action ~= open.switch) end
    elseif g.desktop and not g.kind then
        return display(box, p, g)
    end
end

-- The ray is reconstructed here. Clients cannot nominate a computer or send
-- desktop coordinates for a panel they cannot reach.
function M.wall(link, pid, tile)
    if not M.reachable(link, pid, tile) then return end
    local x, y, z = tile.x, tile.y, tile.z
    if block.get(x, y, z) ~= block.index("peka:monitor") then return end
    local bag, slot = player.get_inventory(pid)
    if inventory.get(bag, slot) ~= 0 then return end
    local g = monitors.at(x, y, z)
    local p = g and g.source
    if not p or link.allowed and not link.allowed(pid, p.x, p.y, p.z) then return end
    local eye = { player.get_pos(pid) }
    eye[2] = eye[2] + .7
    local ray = { x + .5, y + .5, z + .5 }
    local u, v = (tile.u + .5) / 65536 - .5, (tile.v + .5) / 65536 - .5
    local length = 0
    for i = 1, 3 do
        ray[i] = ray[i] + u * g.u[i] + v * g.v[i] + .5 * g.normal[i] - eye[i]
        length = length + ray[i] * ray[i]
    end
    length = math.sqrt(length)
    if length <= .001 then return end
    for i = 1, 3 do ray[i] = ray[i] / length end
    local hit = block.raycast(eye, ray, length + .04)
    if not hit or hit.iendpoint[1] ~= x or hit.iendpoint[2] ~= y or hit.iendpoint[3] ~= z then return end
    return monitors.glassPoint(hit, ray)
end

function M.adjust(link, pid, p, control, value, session, rooms)
    if not control or not M.reachable(link, pid, session and session.anchor or p) then return end
    if link.allowed and not link.allowed(pid, p.x, p.y, p.z) then return end
    local g = monitors.at(p.x, p.y, p.z)
    if not g or not g.desktop or g.builtin then return end
    local cell, src = g.cells[1], g.source
    if src and link.allowed and not link.allowed(pid, src.x, src.y, src.z) then return end
    if session then
        if not session.room or session.room[1] ~= session or session.cell.key ~= cell.key
                or not g.source or session.box.key ~= g.source.key then return end
    else
        local bag, slot = player.get_inventory(pid)
        if inventory.get(bag, slot) ~= 0 or g.source and rooms[g.source.key] then return end
    end
    if monitors.adjust(g, control, value) then return monitors.at(p.x,p.y,p.z).cells[1] end
end

function M.assign(link, pid, x, y, z, sx, sy, sz, output)
    if output > 2 or not M.reachable(link, pid, {x=x, y=y, z=z}) then return end
    local bag, slot = player.get_inventory(pid)
    if inventory.get(bag, slot) ~= item.index("peka:tester") then return end
    local pin = output < 2 and chassis.key(sx, sy, sz) or nil
    return monitors.assign(x, y, z, pin, pin and output or 0, function(cell)
        return not link.allowed or link.allowed(pid, cell.x, cell.y, cell.z)
    end)
end

function M.interact(pid, p, action, expected, busy, allowed)
    if action >= open.lay0 and action <= open.lay5 then
        require("peka:cable").place(p.x, p.y, p.z, pid, action-open.lay0, expected)
        return
    elseif action == open.cut1 or action == open.cut2 then
        require("peka:cable").remove(p.x, p.y, p.z, pid, action-open.cut1+1)
        return
    end
    if action >= open.place0 and action <= open.empty3 then
        local empty = action >= open.empty0
        local rotation = action - (empty and open.empty0 or open.place0)
        require("peka:carry").place(p.x, p.y, p.z, pid, rotation, expected, empty)
        return
    end
    if action == open.router then
        if block.get(p.x, p.y, p.z) ~= block.index("peka:router") then return end
        ethernet.sync(p.x, p.y, p.z)
        p.key = chassis.key(p.x, p.y, p.z)
        return { box = p, anchor = p, router = true }
    end
    if action == open.monitor or action == open.switch then return monitor(p, action, busy, allowed) end
    local box = chassis.get(p.x, p.y, p.z)
    if not box then return end
    if box.layout.portable then return nil, "Ноутбук доступен в одиночной игре" end
    local case = { box = box, anchor = box }
    if action == open.resetUp then
        terminal.resetKey(box, pid, false)
        return
    end
    if action == open.case then return case end
    local bag, slot = player.get_inventory(pid)
    local held = chassis.choice(bag, slot)
    if (held and held.id or 0) ~= expected then return case, "Предмет в руке изменился" end
    if action == open.use and held and held.part == "d2_pt80" then return display(box, box) end
    if busy(box.key) then return case, "ПК занят другим игроком" end
    local ok, err
    if action == open.use then
        if held then ok, err = terminal.install(box, pid, held) end
    elseif action == open.pickup then
        require("peka:carry").take(box, pid)
        return
    elseif action >= open.slot1 and action <= open.slot8 then
        local slot = action - open.slot1 + 1
        if not box.open or (not not held) == (not not box.parts[slot]) then return end
        ok, err = terminal.exchange(box, pid, slot, held)
    elseif action == open.power or action == open.force then
        terminal.button(box, "power", action == open.force)
        return
    elseif action == open.reset then
        ok, err = terminal.resetKey(box, pid, true)
    elseif action == open.cover then
        ok, err = chassis.cover(box, not box.open)
    elseif action == open.drive and box.parts.medium then
        ok, err = terminal.exchange(box, pid, chassis.hardware.bay)
    elseif action == open.usb1 or action == open.usb2 then
        ok, err = terminal.flash(box, pid, action - open.usb1 + 1, held ~= nil)
    end
    if not ok then return case, err end
end

function M.command(pid, box, op, index, slot, expected)
    if op == command.start then return terminal.start(box) end
    if op == command.stop then return terminal.shutdown(box) end
    if op == command.cover then return chassis.cover(box, not box.open) end
    if op == command.background then return terminal.setBackground(box, (chassis.background(box) + 1) % 3) end
    if op ~= command.exchange or not chassis.hardware.slots[index] then return end
    -- Only the server selects inventories and creates items.
    local choice
    if slot ~= 65535 then
        choice = chassis.choice(player.get_inventory(pid), slot)
        if not choice or choice.id ~= expected then return nil, "Предмет в инвентаре изменился" end
    end
    return terminal.exchange(box, pid, index, choice)
end

return M

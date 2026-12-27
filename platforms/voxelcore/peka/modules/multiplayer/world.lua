-- Граница между сетевыми намерениями и правилами мира. Координаты
-- относятся к устройству под прицелом, всю трассу D-Link строит сервер.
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
    if not terminal.powered(box) then return false end
    if s.mode == 3 then return portable(user.pid) end
    local p = s.cell
    local g = monitors.at(p.x, p.y, p.z)
    if not g or not g.source or g.source.key ~= box.key then return false end
    if s.mode == 2 then
        local pc = terminal.machine(box)
        return g.kind == "keyboard" and (not pc or pc.monitors and #pc.monitors[s.head] > 0)
    end
    if g.kind or g.output ~= s.head then return false end
    if s.anchor ~= box then
        local a = s.anchor
        local original = monitors.at(a.x, a.y, a.z)
        if not original or not original.source or original.source.key ~= box.key then return false end
    end
    return true
end

local function monitor(p, action, busy)
    local g = monitors.at(p.x, p.y, p.z)
    if not g then return end
    local source = g.source
    if g.kind == "speakers" then
        if not source or not busy(source.key) then monitors.mute(p.x, p.y, p.z) end
        return
    end
    if not g.kind and action == open.switch then
        if not source or not busy(source.key) then monitors.switch(g) end
        return
    end
    if not source then return end
    local box = chassis.get(source.x, source.y, source.z)
    if not box or box.layout.portable then return end
    if g.kind == "keyboard" then
        local panel = monitors.target(p.x, p.y, p.z) or monitors.primary(box)
        if panel then return display(box, p, panel, action ~= open.switch) end
    elseif g.desktop and not g.kind then
        return display(box, p, g)
    end
end

function M.interact(pid, p, action, expected, busy)
    if action == open.router then
        if block.get(p.x, p.y, p.z) ~= block.index("peka:router") then return end
        ethernet.sync(p.x, p.y, p.z)
        p.key = chassis.key(p.x, p.y, p.z)
        return { box = p, anchor = p, router = true }
    end
    if action == open.monitor or action == open.switch then return monitor(p, action, busy) end
    local box = chassis.get(p.x, p.y, p.z)
    if not box then return end
    if box.layout.portable then return nil, "Ноутбук доступен в одиночной игре" end
    local case = { box = box, anchor = box }
    if action == open.case then return case end
    local bag, slot = player.get_inventory(pid)
    local held = chassis.choice(bag, slot)
    if (held and held.id or 0) ~= expected then return case, "Предмет в руке изменился" end
    if action == open.use and held and held.part == "d2_pt80" then return display(box, box) end
    if busy(box.key) then return case, "ПК занят другим игроком" end
    local ok, err
    if action == open.use then
        if held then ok, err = terminal.install(box, pid, held) end
    elseif action == open.power or action == open.force then
        ok, err = terminal.button(box, "power", action == open.force)
    elseif action == open.reset then
        ok, err = terminal.button(box, "reset", true)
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
    -- Удалённый клиент не выбирает инвентарь и не создаёт предметы.
    local choice
    if slot ~= 65535 then
        choice = chassis.choice(player.get_inventory(pid), slot)
        if not choice or choice.id ~= expected then return nil, "Предмет в инвентаре изменился" end
    end
    return terminal.exchange(box, pid, index, choice)
end

return M

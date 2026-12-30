local monitors = require("peka:monitors")
local ethernet = require("peka:ethernet")
local terminal = require("peka:terminal")
local chassis = require("peka:chassis")
local multiplayer = require("peka:multiplayer")

function on_block_present(x, y, z)
    monitors.mark(x, y, z)
    ethernet.mark(x, y, z)
    if multiplayer.client then return chassis.present(x, y, z) end
    chassis.present(x, y, z)
    terminal.present(x, y, z)
end

function on_placed(x, y, z, pid)
    monitors.mark(x, y, z)
    ethernet.mark(x, y, z)
    if multiplayer.client then return end
    chassis.present(x, y, z)
end

local front = require("peka:front")

function on_interact(x, y, z, pid)
    if multiplayer.server or not hud then return false end
    if front.busy() then return true end
    local box = chassis.get(x, y, z)
    pid = pid or hud.get_player()
    local ctrl = input.is_pressed("key:left-ctrl") or input.is_pressed("key:right-ctrl")
    if multiplayer.client then
        if ctrl or box and box.layout.portable then return terminal.openCase(x, y, z) end
        local bag, slot = player.get_inventory(pid)
        if box and front.press(box, pid, chassis.choice(bag, slot)) then return true end
        return multiplayer.client:interact(x, y, z, "use")
    end
    if not box then return false end
    if box.layout.portable then
        if require("peka:hinge").busy(box.key) then
            front.latch()
            return true
        end
        if box.folded or ctrl then
            front.latch()
            local book = require("peka:notebook")
            local _, reason
            if box.folded and ctrl then
                _, reason = book.take(box, pid)
            else
                _, reason = book.toggle(box)
            end
            if reason then gui.alert(require("peka:text")(reason)) end
            return true
        end
    elseif ctrl then
        return terminal.openCase(x, y, z)
    end
    local bag, slot = player.get_inventory(pid)
    local held = chassis.choice(bag, slot)
    if held and held.part == "d2_pt80" and (terminal.powered(box) or terminal.plan(box)) then
        hud.show_overlay("peka:display", false, terminal.screen(box))
        return true
    end
    local ok, reason = front.press(box, pid, held)
    if ok then return true end
    if held then
        ok, reason = terminal.install(box, pid, held)
        if ok then
            front.latch()
            return true
        end
    end
    return terminal.openCase(x, y, z, reason)
end

function on_broken(x, y, z)
    monitors.mark(x, y, z)
    ethernet.mark(x, y, z)
    if multiplayer.client then return multiplayer.client:removed(x, y, z) end
    terminal.remove(x, y, z)
    chassis.broken(x, y, z)
end

function on_replaced(x, y, z)
    monitors.mark(x, y, z)
    ethernet.mark(x, y, z)
    if multiplayer.client then return multiplayer.client:removed(x, y, z) end
    terminal.remove(x, y, z)
    chassis.remove(x, y, z)
end

function on_block_removed(x, y, z)
    -- Swapping N12 shapes removes the old hitbox while the hinge keeps moving.
    local style = chassis.style(block.get(x, y, z))
    if style and style.layout.portable and require("peka:hinge").busy(chassis.key(x, y, z)) then return end
    monitors.mark(x, y, z)
    ethernet.mark(x, y, z)
    if multiplayer.client then return multiplayer.client:removed(x, y, z) end
    terminal.remove(x, y, z, true)
    chassis.remove(x, y, z)
end

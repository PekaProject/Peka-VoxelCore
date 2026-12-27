local monitors = require("peka:monitors")
local ethernet = require("peka:ethernet")
local terminal = require("peka:terminal")
local chassis = require("peka:chassis")
local multiplayer = require("peka:multiplayer")

function on_block_present(x, y, z)
    monitors.mark(x, y, z)
    if multiplayer.client then return chassis.present(x, y, z) end
    ethernet.mark(x, y, z)
    chassis.present(x, y, z)
    terminal.present(x, y, z)
end

function on_placed(x, y, z)
    monitors.mark(x, y, z)
    if multiplayer.client then return end
    ethernet.mark(x, y, z)
    chassis.present(x, y, z)
end

local front = require("peka:front")
local usb = require("peka:usb_api")

function on_interact(x, y, z, pid)
    if multiplayer.server or not hud then return false end
    if front.busy() then return true end
    local box = chassis.get(x, y, z)
    pid = pid or hud.get_player()
    if multiplayer.client then
        if input.is_pressed("key:left-ctrl") or input.is_pressed("key:right-ctrl") then
            return terminal.openCase(x, y, z)
        end
        local bag, slot = player.get_inventory(pid)
        local held = chassis.choice(bag, slot)
        if box and (not held or usb.accepts(held.id)) and front.press(box, pid, held ~= nil) then return true end
        return multiplayer.client:interact(x, y, z, "use")
    end
    if not box then return false end
    if input.is_pressed("key:left-ctrl") or input.is_pressed("key:right-ctrl") then
        return terminal.openCase(x, y, z)
    end
    local bag, slot = player.get_inventory(pid)
    local held = chassis.choice(bag, slot)
    if held and held.part == "d2_pt80" and (terminal.powered(box) or terminal.plan(box)) then
        hud.show_overlay("peka:display", false, terminal.screen(box))
        return true
    end
    local reason
    if held and chassis.hardware.parts[held.part] then
        local ok
        ok, reason = terminal.install(box, pid, held)
        if ok then
            front.latch()
            return true
        end
    elseif not held or usb.accepts(held.id) then
        local ok
        ok, reason = front.press(box, pid, held ~= nil)
        if ok then return true end
    end
    return terminal.openCase(x, y, z, reason)
end

function on_broken(x, y, z)
    monitors.mark(x, y, z)
    if multiplayer.client then return multiplayer.client:removed(x, y, z) end
    ethernet.mark(x, y, z)
    terminal.remove(x, y, z)
    chassis.broken(x, y, z)
end

function on_replaced(x, y, z)
    monitors.mark(x, y, z)
    if multiplayer.client then return multiplayer.client:removed(x, y, z) end
    ethernet.mark(x, y, z)
    terminal.remove(x, y, z)
    chassis.remove(x, y, z)
end

function on_block_removed(x, y, z)
    monitors.mark(x, y, z)
    if multiplayer.client then return multiplayer.client:removed(x, y, z) end
    ethernet.mark(x, y, z)
    terminal.remove(x, y, z, true)
    chassis.remove(x, y, z)
end

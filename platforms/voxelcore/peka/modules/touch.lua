local pointer = require("machine.pointer")
local panels = require("voxelcore.peka.modules.panels")
local monitors = require("peka:monitors")
local terminal = require("peka:terminal")
local touch = {}

local function absolute(pc)
    return bit.band(pc.inputMode, 6) == 2
end

function touch.release(owner)
    local f = owner.finger
    if not f then return end
    owner.finger = nil
    local pc = f.pc
    if pc.finger ~= f then return end
    pc.finger = nil
    if pc.inputMode >= 8 and absolute(pc) then
        -- pointer.release clears the queue. A short tap can still be waiting there.
        pointer.push(pc, f.x, f.y, 0, 0)
    end
end

local function same(f, g, pc, width, height)
    return f.pc == pc and f.wall == g.id and f.output == g.output
        and f.width == width and f.height == height and f.mode == pc.inputMode
end

-- A move may cross any number of tiles, but never start a second press.
function touch.send(owner, button, g, dx, dy)
    local f = owner.finger
    local pc = monitors.signal(g)
    if not pc or g.desktop or g.kind or not absolute(pc) or pc.finger ~= f
        or (f and button ~= 3) or (not f and button ~= 1 and button ~= 2) then
        return touch.release(owner)
    end
    local frame, _, width, height = pc:output(g.output)
    if not frame or (f and not same(f, g, pc, width, height)) then return touch.release(owner) end
    local x, y = panels.pixel(g, width, height, dx, dy)
    if not x or not terminal.touch(pc) then return touch.release(owner) end
    if not f then
        f = { pc = pc, wall = g.id, output = g.output, mode = pc.inputMode,
            width = width, height = height, button = button }
        owner.finger, pc.finger = f, f
        pc.focusOutput = g.output
    elseif f.x == x and f.y == y or pc.inputMode < 8 then
        return true
    end
    f.x, f.y = x, y
    pointer.push(pc, x, y, f.button, 0)
    return true
end

return touch

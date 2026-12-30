local monitors = require("peka:monitors")
local multiplayer = require("peka:multiplayer")
local readout = require("peka:readout")
local M = {}

-- Face coordinates use the same 64 units as the case models. Allow for the
-- ridges of the wheels and a little empty space around each button.
function M.hit(g, h, ray)
    if not g or not g.desktop or g.builtin then return end
    local x, y = monitors.projectFace(g, h, ray, g.glass.keys)
    if not x then return end
    x, y = x*64+32, y*64+32
    if g.glass.mode == 1 then
        if x >= 59 and y >= 26 and y < 51 then
            return y >= 38 and "brightness" or "volume"
        end
        if y < 10 or y > 18 or x < 42 then return end
        if x >= 54 then return "power" end
        return "output", x < 47.75 and 0 or 1
    end
    if y < 13.6 or y > 18 or x < 36 then return end
    if x < 41.2 then return "brightness" end
    if x < 46 then return "volume" end
    if x < 56.4 then return "output", x < 50.9 and 0 or 1 end
    return "power"
end

function M.set(g, control, value, inWorld)
    if not g or not g.desktop or g.builtin or g.off and control ~= "power" then return end
    local p = g.cells[1]
    if multiplayer.client then
        multiplayer.client:adjust(p, control, value, inWorld)
    else
        if not monitors.adjust(g, control, value) then return end
        if inWorld and control ~= "power" then readout.show(monitors.at(p.x,p.y,p.z), control, value) end
    end
    return true
end

function M.turn(g, control, step, inWorld)
    local min = control == "volume" and 0 or 20
    local value = g.cells[1][control]
    value = step == 0 and 100 or math.min(100, math.max(min, value + step*5))
    return M.set(g, control, value, inWorld)
end

return M

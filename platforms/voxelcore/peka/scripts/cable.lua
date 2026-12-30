local monitors = require("peka:monitors")
local ethernet = require("peka:ethernet")
local view = require("peka:cable_view")

local function mark(x,y,z)
    view.mark(x,y,z)
    monitors.mark(x,y,z)
    ethernet.mark(x,y,z)
end

on_placed = mark
on_block_present = mark
on_broken = mark
on_replaced = mark
on_block_removed = mark
on_update = view.mark

local cable = require("peka:cable")

function on_breaking(x,y,z,pid)
    cable.unplug(x,y,z,pid,true)
end

function on_interact(x,y,z,pid)
    return cable.unplug(x,y,z,pid,false)
end

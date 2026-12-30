local monitors = require("peka:monitors")

on_placed = monitors.mark
on_block_present = monitors.mark
on_update = monitors.mark
on_broken = monitors.mark
on_replaced = monitors.mark
on_block_removed = monitors.mark
function on_interact(x,y,z,pid)
    return require("peka:surface").interact(x,y,z,pid)
end

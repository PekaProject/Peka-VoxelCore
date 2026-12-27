local notebook = require("peka:notebook")
local front = require("peka:front")

function on_use(pid)
    if front.busy() then return true end
    front.latch()
    return notebook.use(pid)
end

function on_use_on_block(x, y, z, pid, normal)
    if front.busy() then return true end
    front.latch()
    notebook.place(x, y, z, pid, normal)
    return true
end

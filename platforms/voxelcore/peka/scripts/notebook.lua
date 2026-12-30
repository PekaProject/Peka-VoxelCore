local multiplayer = require("peka:multiplayer")
local notebook = require("peka:notebook")
local front = require("peka:front")

local function blocked()
    if multiplayer.transport then
        if hud then gui.alert(gui.str("Ноутбук доступен в одиночной игре","peka")) end
        return true
    end
    if front.busy() then return true end
    front.latch()
end

function on_use(pid)
    if blocked() then return true end
    return notebook.use(pid)
end

function on_use_on_block(x, y, z, pid, normal)
    if blocked() then return true end
    notebook.place(x, y, z, pid, normal)
    return true
end

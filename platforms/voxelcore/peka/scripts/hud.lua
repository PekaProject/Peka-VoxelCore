local terminal = require("peka:terminal")
local multiplayer = require("peka:multiplayer")

local front = require("peka:front")
local bezel = require("peka:bezel")

function on_hud_open()
    if not multiplayer.client then require("peka:creative").hud() end
    require("peka:view").recover()
end

function on_hud_render()
    front.tick()
    bezel.tick()
    terminal.draw()
end

function on_hud_close()
    front.clear()
    bezel.close()
    if multiplayer.client then multiplayer.client:reset() end
    terminal.reset()
end

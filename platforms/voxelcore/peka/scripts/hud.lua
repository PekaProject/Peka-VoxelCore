local terminal = require("peka:terminal")

local front = require("peka:front")
local bezel = require("peka:bezel")
local notebook = require("peka:notebook")

function on_hud_open()
    require("peka:creative").hud()
    require("peka:view").recover()
end

function on_hud_render()
    if notebook.held() and hud.is_inventory_open() and not hud.hand_controller then
        gfx.skeletons.set_model("hand", gfx.skeletons.index("hand", "item"), nil)
    end
    front.tick()
    bezel.tick()
    terminal.draw()
end

function on_hud_close()
    front.clear()
    bezel.close()
    terminal.reset()
end

local terminal = require("peka:terminal")

local front = require("peka:front")
local bezel = require("peka:bezel")
local handheld = require("peka:handheld")
local devices = require("peka:device_api")
local handView = require("peka:hand_view")

function on_hud_open()
    require("peka:creative").hud()
    require("peka:view").recover()
end

function on_hud_render()
    if not hud.hand_controller then
        if handheld.held() and hud.is_inventory_open() then
            gfx.skeletons.set_model("hand", gfx.skeletons.index("hand", "item"), nil)
        else
            handView.carry(devices.selected())
        end
    end
    front.tick()
    bezel.tick()
    terminal.draw()
end

function on_hud_close()
    front.clear()
    handView.close()
    bezel.close()
    terminal.reset()
end

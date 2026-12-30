local terminal = require("peka:terminal")
local multiplayer = require("peka:multiplayer")

local front = require("peka:front")
local cable = require("peka:cable")
local tester = require("peka:tester")
local surface = require("peka:surface")
local keybed = require("peka:keybed")
local bezel = require("peka:bezel")
local handheld = require("peka:handheld")
local devices = require("peka:device_api")
local handView = require("peka:hand_view")

function on_hud_open()
    if not multiplayer.client then require("peka:creative").hud() end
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
    local testing = tester.tick()
    surface.tick()
    front.tick()
    cable.tick(false, testing)
    bezel.tick()
    terminal.draw()
    keybed.tick()
end

function on_hud_close()
    surface.clear()
    keybed.clear()
    front.clear()
    tester.close(true)
    cable.tick(true)
    handView.close()
    bezel.close()
    if multiplayer.client then multiplayer.client:reset() end
    terminal.reset()
end

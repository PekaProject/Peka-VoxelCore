local terminal = require("peka:terminal")
local usb = require("peka:usb_api")
local creative = require("peka:creative")
local multiplayer = require("peka:multiplayer")
assert(usb.register(creative.device))

function on_world_open()
    local link = require("peka:multiplayer/neutron").detect()
    if not link then return end
    local executors = require("peka:executors").profile()
    if link.side == "server" then
        multiplayer.open(link, require("peka:multiplayer/server").new(link, executors))
        require("peka:ethernet").reset()
    else
        multiplayer.open(link, require("peka:multiplayer/client").new(link, executors))
    end
end

function on_world_tick()
    if multiplayer.client then return multiplayer.client:tick() end
    creative.tick()
    terminal.tick()
end

function on_world_save()
    if not multiplayer.client then terminal.save() end
end

function on_world_quit()
    multiplayer.close()
    terminal.reset()
    require("peka:disk_api").clear()
    creative.clear()
    usb.clear()
end

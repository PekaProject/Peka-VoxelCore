-- Только здесь известны Neutron API v2, PackEvent и структура Client.
local M = {}
local channel = "multiplayer"
local listeners = setmetatable({}, { __mode = "k" })

local function listen(api, server, endpoint)
    local wire = require("peka:multiplayer/wire")
    local slot = listeners[api.events]
    if not slot then
        slot = {}
        listeners[api.events] = slot
        if server then
            api.events.on("peka", channel, function(peer, bytes)
                if slot.target and #bytes <= wire.up then
                    slot.target:receive(peer, Bytearray_as_string(bytes))
                end
            end)
            events.on("server:client_disconnected", function(peer)
                if slot.target then slot.target:disconnect(peer) end
            end)
            -- Отправляем кадр до сброса очереди TCP. Это событие бывает
            -- несколько раз за тик, а без клиентов не приходит совсем.
            events.on("server:client_packets_sending", function()
                if slot.target and not slot.ran then
                    slot.ran = true
                    slot.target:step()
                end
            end)
            events.on("server:main_tick", function()
                if slot.target and not slot.ran then slot.target:step() end
                slot.ran = nil
            end)
        else
            api.events.on("peka", channel, function(bytes)
                if slot.target and #bytes <= wire.down then
                    slot.target:receive(Bytearray_as_string(bytes))
                end
            end)
        end
    end
    slot.target, slot.ran = endpoint, nil
    return function()
        if slot.target == endpoint then slot.target = nil end
    end
end

function M.detect()
    local m = _G["$Multiplayer"]
    if not m or (m.side ~= "server" and m.side ~= "client") then return end
    if not m.api_references or not m.api_references.Neutron then return end
    local server = m.side == "server"
    local api = require(m.pack_id .. ":api/v2/api")[m.side]
    local link = { side = m.side }
    if server then
        function link.player(peer)
            if not peer.active or not peer.account or not peer.account.is_logged or not peer.player then return end
            if peer.player.world ~= api.constants.config.game.main_world then return end
            return peer.player.pid
        end
        function link.send(peer, data)
            api.events.tell("peka", channel, peer, Bytearray(data))
        end
    else
        function link.send(data)
            api.events.send("peka", channel, Bytearray(data))
        end
    end
    function link.listen(endpoint)
        link.close = listen(api, server, endpoint)
    end
    return link
end

return M

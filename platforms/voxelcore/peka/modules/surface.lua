local front = require("peka:front")
local controls = require("peka:controls")
local monitors = require("peka:monitors")
local multiplayer = require("peka:multiplayer")
local touch = require("peka:touch")
local panels = require("voxelcore.peka.modules.panels")
local dials = require("peka:dials")
local readout = require("peka:readout")
local surface = {}
local hand = {}
local down, active, turning, slot

local function empty(pid)
    local bag, slot = player.get_inventory(pid)
    return inventory.get(bag, slot) == 0
end

local function hit(pid, x, y, z)
    local cam = cameras.get(player.get_camera(pid))
    if not cam or not cam:is_perspective() then return end
    local ray = cam:get_front()
    local h = block.raycast(cam:get_pos(), ray, 9)
    if not h or h.iendpoint[1] ~= x or h.iendpoint[2] ~= y or h.iendpoint[3] ~= z then return end
    return h, ray
end

local function stop()
    if not active then return end
    if multiplayer.client then multiplayer.client:touch(0) else touch.release(hand) end
    active = nil
end

-- Keep the physical hit on the tile, not a guest pixel supplied by the client.
local function fraction(h, axis)
    local n = .5
    for i = 1, 3 do n = n + (h.endpoint[i] - h.iendpoint[i] - .5) * axis[i] end
    return math.max(0, math.min(65535, math.floor(n * 65536)))
end

local function wall(action, h, ray)
    local g, dx, dy = monitors.glassPoint(h, ray)
    if not g or g.desktop or not g.texture then return stop() end
    if action == 3 and active.wall ~= g.id then return stop() end
    if multiplayer.client then
        local pc = monitors.signal(g)
        if not pc then return stop() end
        local frame, _, w, height = pc:output(g.output)
        if not frame or not panels.pixel(g, w, height, dx, dy) then return stop() end
        local now = time.precise_time()
        local x, y, z = unpack(h.iendpoint)
        local u, v = fraction(h, g.u), fraction(h, g.v)
        if action == 3 then
            if pc ~= active.pc or g.output ~= active.head or w ~= active.w or height ~= active.h then return stop() end
            if now < active.sent + .02 or (now < active.sent + .12 and x == active.x and y == active.y
                and z == active.z and u == active.u and v == active.v) then return end
        end
        multiplayer.client:touch(action, x, y, z, u, v)
        active = { wall = g.id, pc = pc, head = g.output, w = w, h = height,
            x = x, y = y, z = z, u = u, v = v, sent = now }
    elseif touch.send(hand, action, g, dx, dy) then
        active = hand.finger
    else
        stop()
    end
end

local function modifier(name)
    return input.is_pressed("key:left-" .. name) or input.is_pressed("key:right-" .. name)
end

local function desktop(pid, x, y, z)
    if not x then return end
    local id = block.get(x, y, z)
    if id ~= block.index("peka:desktop") and id ~= block.index("peka:lcd") then return end
    local h, ray = hit(pid, x, y, z)
    if not h then return end
    local g = monitors.at(x, y, z)
    local name, value = dials.hit(g, h, ray)
    if name then return g, name, value end
end

local function turn(pid, wheel)
    local g, control = desktop(pid, player.get_selected_block(pid))
    if control ~= "brightness" and control ~= "volume" then turning = nil return end
    if wheel then
        player.set_selected_slot(pid, slot)
        dials.turn(g, control, wheel, true)
    elseif turning.id == g.id and turning.name == control then
        dials.turn(g, control, modifier("shift") and -1 or 1, true)
        turning.next = time.precise_time() + .105
    else
        turning = nil
    end
end

local function press(pid, x, y, z)
    if not x or front.busy() or not empty(pid) then return end
    local display, name, value = desktop(pid, x, y, z)
    if display then
        front.latch()
        if name == "power" then
            dials.set(display, name, display.off and 1 or 0, true)
        elseif name == "output" then
            dials.set(display, name, value, true)
        elseif not display.off then
            dials.turn(display, name, modifier("shift") and -1 or 1, true)
            turning = { id = display.id, name = name, next = time.precise_time() + .42 }
        end
        return true
    end
    if block.get(x, y, z) ~= block.index("peka:monitor") then return end
    local h, ray = hit(pid, x, y, z)
    if not h then return end
    local g = monitors.glassPoint(h, ray)
    if not g then return end
    front.latch()
    if modifier("ctrl") then
        if multiplayer.client then multiplayer.client:interact(x, y, z, "switch")
        else monitors.switch(g) end
    else
        wall(modifier("shift") and 2 or 1, h, ray)
    end
    return true
end

function surface.interact(x, y, z, pid)
    if not hud or multiplayer.server then return false end
    if block.get(x, y, z) == block.index("peka:speakers") then return monitors.interact(x, y, z) end
    pid = pid or hud.get_player()
    if controls.interrupted() or hud.is_inventory_open() then return false end
    if down or front.busy() then return true end
    if input.is_pressed("mouse:right") and press(pid, x, y, z) then
        down = true
        return true
    end
    if block.get(x, y, z) == block.index("peka:monitor") then return false end
    return monitors.interact(x, y, z)
end

function surface.tick()
    local pid = hud.get_player()
    local pressed = input.is_pressed("mouse:right")
    local edge = pressed and not down
    down = pressed
    readout.tick()
    if not pid or hud.is_inventory_open() or hud.hand_controller or controls.interrupted() then
        turning, slot = nil, nil
        return stop()
    end
    local wheel = input.get_mouse_scroll()
    local bag, current = player.get_inventory(pid)
    if wheel ~= 0 and slot and not pressed and not front.busy() and inventory.get(bag, slot) == 0 then
        turn(pid, wheel)
    end
    slot = wheel == 0 and current or select(2, player.get_inventory(pid))
    if not pressed then turning = nil return stop() end
    if turning then
        if not empty(pid) then turning = nil
        elseif time.precise_time() >= turning.next then turn(pid) end
        return
    end
    if not active then
        -- Crouching bypasses on_interact.
        if edge then press(pid, player.get_selected_block(pid)) end
        return
    end
    if not empty(pid) then return stop() end
    local x, y, z = player.get_selected_block(pid)
    if not x then return stop() end
    wall(3, hit(pid, x, y, z))
end

function surface.clear()
    stop()
    readout.close()
    down, turning, slot = nil, nil, nil
end

return surface

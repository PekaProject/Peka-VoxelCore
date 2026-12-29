-- Positive Z points out of the socket. Units are 1/64 of a block.
local usb = { count = 2 }
local api = require("peka:usb_api")
local travelMax = 9
local slots = #require("machine.hardware").slots
local motion = {}
local tips = {}

function usb.slot(port)
    if port == 1 or port == 2 then return slots + port - 1 end
end

local function connected(box, port)
    if box.remote then return box.items[usb.slot(port) + 1] end
    return inventory.get(box.inv, usb.slot(port))
end

-- Account for both straight and angled hits on the exposed drive.
local function clip(lo, hi, x, dx, r)
    if math.abs(dx) < 1e-6 then
        if math.abs(x) > r then return 1, 0 end
        return lo, hi
    end
    local a, b = (-r - x) / dx, (r - x) / dx
    return math.max(lo, math.min(a, b)), math.min(hi, math.max(a, b))
end

function usb.free(box)
    for port = 1, usb.count do
        if connected(box, port) == 0 then return port end
    end
end

function usb.target(box, x, y, ray, u, n, insert, plane)
    local ports = box.layout.usb
    local height, z = ports.y, ports.z - (plane or 64)
    local dz = ray[1] * n[1] + ray[3] * n[3]
    if dz >= -1e-6 then return end
    local dx = (ray[1] * u[1] + ray[3] * u[3]) / dz
    local dy = ray[2] / dz
    if insert then
        local px = x + z * dx
        local py = y + z * dy
        local nearest = px < (ports[1] + ports[2]) / 2 and 1 or 2
        if math.abs(py - height) <= 4 and math.abs(px - ports[nearest]) <= 4.5 then return nearest end
        -- A click on the front panel without a specific target takes the first free port.
        return usb.free(box)
    end
    local best, depth
    for port, cx in ipairs(ports) do
        if connected(box, port) ~= 0 then
            local a, b = clip(z, z + 10.9, x - cx, dx, 3.05)
            a, b = clip(a, b, y - height, dy, 1.65)
            if a <= b and (not best or b > depth) then best, depth = port, b end
        end
    end
    return best
end

local function release(key)
    local tip = tips[key]
    if tip and entities.exists(tip:get_uid()) then tip:despawn() end
    tips[key] = nil
end

-- From above, a ray through a side port can miss the laptop block.
local function tip(box, port, visible)
    local key = box.key .. "/" .. port
    if not visible or box.folded then return release(key) end
    local ports = box.layout.usb
    local ax, _, az = block.get_X(box.x, box.y, box.z)
    local nx, _, nz = block.get_Z(box.x, box.y, box.z)
    local u, n = (32 - ports.z - 5.4) / 64, (ports[port] - 32) / 64
    local pos = { box.x + .5 + u*ax + n*nx, box.y + ports.y/64, box.z + .5 + u*az + n*nz }
    local e = tips[key]
    if e and entities.exists(e:get_uid()) then
        e.transform:set_pos(pos)
    else
        e = entities.spawn("peka:usb_tip", pos, {
            peka__usb_tip = { x=box.x, y=box.y, z=box.z, inv=box.inv, port=port }
        })
        tips[key] = e
    end
    e.rigidbody:set_size(ax ~= 0 and {.17,.05,.094} or {.094,.05,.17})
end

local function draw(box, rig, port, visible, lit, travel)
    local stick, led = rig:index("usb" .. port), rig:index("light" .. port)
    rig:set_visible(stick, visible)
    rig:set_visible(led, visible and lit)
    if not visible then return end
    local ports = box.layout.usb
    local y, z = ports.y, ports.z
    -- Align the plug before it enters the port.
    local lift = math.max(0, travel - 4)
    local x = (ports[port] - 32) / 64
    local h, d = (y - 32 - lift * lift * .08) / 64, (z - 32 + travel) / 64
    local mat = ports.left and {0,0,1,0, 0,1,0,0, -1,0,0,0, -d,h,x,1}
        or mat4.translate(mat4.idt(), {x,h,d})
    rig:set_matrix(stick, mat)
    rig:set_matrix(led, mat)
end

function usb.cancel(key)
    motion[key] = nil
    for port = 1, usb.count do release(key .. "/" .. port) end
end

function usb.show(box, rig, on)
    local list = motion[box.key]
    for port = 1, usb.count do
        local id = connected(box, port)
        local m = list and list[port]
        -- The cover, power and drive can all change mid-animation.
        if m and m.rig == rig and m.target == id then
            m.box, m.on = box, on
        else
            if list then list[port] = nil end
            if id ~= 0 then rig:set_model(rig:index("usb" .. port), api.model(id)) end
            draw(box, rig, port, id ~= 0, on, 0)
            if box.layout.usb.left then tip(box, port, id ~= 0) end
        end
    end
end

function usb.slide(box, rig, port, insert, on, id)
    if box.layout.usb.left then tip(box, port, false) end
    rig:set_model(rig:index("usb" .. port), api.model(id))
    local list = motion[box.key] or {}
    motion[box.key] = list
    list[port] = { box = box, rig = rig, start = time.precise_time(), insert = insert, on = on,
        target = insert and id or 0 }
    draw(box, rig, port, true, false, insert and travelMax or 0)
end

function usb.tick()
    if not next(motion) then return end
    local now = time.precise_time()
    for key, list in pairs(motion) do
        for port, m in pairs(list) do
            local t = math.min(1, (now - m.start) / .20)
            local progress = t * t * (3 - 2 * t)
            local travel = travelMax * (m.insert and 1 - progress or progress)
            draw(m.box, m.rig, port, m.insert or t < 1, m.insert and t == 1 and m.on, travel)
            if t == 1 then
                list[port] = nil
                if m.insert and m.box.layout.usb.left then tip(m.box, port, true) end
            end
        end
        if not next(list) then motion[key] = nil end
    end
end

return usb

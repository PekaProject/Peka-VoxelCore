-- Разъёмы на лицевой панели. Размеры в долях 1/64 блока
local usb = { count = 2 }
local api = require("peka:usb_api")
local travelMax = 9
local slots = #require("machine.hardware").slots
local motion = {}

function usb.slot(port)
    if port == 1 or port == 2 then return slots + port - 1 end
end

-- Прямой и косой взгляд на выступающую часть флешки
local function clip(lo, hi, x, dx, r)
    if math.abs(dx) < 1e-6 then
        if math.abs(x) > r then return 1, 0 end
        return lo, hi
    end
    local a, b = (-r - x) / dx, (r - x) / dx
    return math.max(lo, math.min(a, b)), math.min(hi, math.max(a, b))
end

function usb.target(box, x, y, ray, u, n, insert)
    local ports = box.layout.usb
    local height, z = ports.y, ports.z
    local dz = ray[1] * n[1] + ray[3] * n[3]
    if dz >= -1e-6 then return end
    local dx = (ray[1] * u[1] + ray[3] * u[3]) / dz
    local dy = ray[2] / dz
    if insert then
        local px = x + (z - 64) * dx
        local py = y + (z - 64) * dy
        local nearest = px < (ports[1] + ports[2]) / 2 and 1 or 2
        if math.abs(py - height) <= 4 and math.abs(px - ports[nearest]) <= 4.5 then return nearest end
        -- По лицевой панели без прицеливания занимаем первый свободный порт
        for port = 1, #ports do
            if inventory.get(box.inv, usb.slot(port)) == 0 then return port end
        end
        return
    end
    local best, depth
    for port, cx in ipairs(ports) do
        if inventory.get(box.inv, usb.slot(port)) ~= 0 then
            local a, b = clip(z - 64, z - 64 + 10.9, x - cx, dx, 3.05)
            a, b = clip(a, b, y - height, dy, 1.65)
            if a <= b and (not best or b > depth) then best, depth = port, b end
        end
    end
    return best
end

local function draw(box, rig, port, visible, lit, travel)
    local stick, led = rig:index("usb" .. port), rig:index("light" .. port)
    rig:set_visible(stick, visible)
    rig:set_visible(led, visible and lit)
    if not visible then return end
    local ports = box.layout.usb
    local y, z = ports.y, ports.z
    -- Штекер выравнивается до входа в гнездо
    local lift = math.max(0, travel - 4)
    local mat = mat4.translate(mat4.idt(), { (ports[port] - 32) / 64, (y - 32 - lift * lift * .08) / 64, (z - 32 + travel) /
    64 })
    rig:set_matrix(stick, mat)
    rig:set_matrix(led, mat)
end

function usb.cancel(key)
    motion[key] = nil
end

function usb.show(box, rig, on)
    local list = motion[box.key]
    for port = 1, usb.count do
        local id = inventory.get(box.inv, usb.slot(port))
        local m = list and list[port]
        -- Крышка, питание и дисковод могут измениться посреди движения флешки.
        if m and m.rig == rig and m.target == id then
            m.on = on
        else
            if list then list[port] = nil end
            if id ~= 0 then rig:set_model(rig:index("usb" .. port), api.model(id)) end
            draw(box, rig, port, id ~= 0, on, 0)
        end
    end
end

function usb.slide(box, rig, port, insert, on, id)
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
            if t == 1 then list[port] = nil end
        end
        if not next(list) then motion[key] = nil end
    end
end

return usb

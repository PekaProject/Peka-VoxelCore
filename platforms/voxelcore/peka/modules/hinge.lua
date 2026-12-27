-- Система координат крышки начинается на оси петель. Стекло и луч используют тот же угол.
local hinge = {}
local y, z = (9.75 - 32) / 64, (17.5 - 32) / 64
local open, closed = -.15, math.pi / 2
local c, s = math.cos(open), math.sin(open)
hinge.glass = {
    mode = 6, w = 44 / 64, h = 27.5 / 64,
    y = y * c + z * s + 19.75 / 64,
    z = z * c - y * s - .34 / 64,
    tilt = open
}
local motion = {}

local function rotate(rig, angle)
    local co, si = math.cos(angle), math.sin(angle)
    rig:set_matrix(rig:index("lid"), {
        1, 0, 0, 0, 0, co, si, 0, 0, -si, co, 0, -.5, y, z, 1
    })
end

function hinge.cancel(key)
    motion[key] = nil
end

function hinge.busy(key)
    return motion[key] ~= nil
end

function hinge.show(box, rig)
    local m = motion[box.key]
    if m and m.rig == rig then return end
    hinge.cancel(box.key)
    rotate(rig, box.folded and closed or open)
end

function hinge.turn(box, rig)
    local from, to = open, closed
    if not box.folded then from, to = to, from end
    motion[box.key] = { box = box, rig = rig, start = time.precise_time(), from = from, to = to }
    rotate(rig, from)
end

function hinge.tick()
    if not next(motion) then return end
    local now = time.precise_time()
    for key, m in pairs(motion) do
        local t = math.min(1, (now - m.start) / .42)
        rotate(m.rig, m.from + (m.to - m.from) * t * t * (3 - 2 * t))
        if t == 1 then
            local box = m.box
            motion[key] = nil
            if box.folded then require("peka:mechanics").play(box, "latch", .90)
            else require("peka:monitors").mark(box.x, box.y, box.z) end
        end
    end
end

return hinge

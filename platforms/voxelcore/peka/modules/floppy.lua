-- Ход дискеты в долях блока 1/64. Обмен предметами уже завершён в chassis.
local floppy = {}
local hardware = require("machine.hardware")
local motion = {}
local models = {
    d2_boot = "boot", d2_service = "service", d2_data = "data", d2_data32 = "data32"
}

local function medium(rig, part)
    local disk = rig:index("floppy")
    rig:set_visible(rig:index("flap"), not part)
    rig:set_visible(disk, not not part)
    if part then rig:set_model(disk, "peka_floppy_" .. (models[part] or "disk")) end
end

local function button(rig, box, depth)
    local delta = box.layout.drive.right and {depth / 64, 0, 0} or {0, 0, depth / 64}
    rig:set_matrix(rig:index("eject"), mat4.translate(mat4.idt(), delta))
end

local function position(rig, drive, travel)
    -- Дискета выравнивается до касания щели. За пределами привода её подхватывает рука.
    local free = math.max(0, travel - 29) / 9
    -- У низкого отсека оставляем место над клавиатурой.
    local drop = math.min(1, (drive.y - 8) / 22)
    local angle = free * .24 * drop
    local c, s = math.cos(angle), math.sin(angle)
    local x = (drive.x - 32 + 10*free*free)/64
    local y = (drive.y - 32 - (7*free + 8*free*free)*drop)/64
    local z = ((drive.right or 63) - 32 + .95 + travel)/64
    local w = drive.width/36
    rig:set_matrix(rig:index("floppy"), drive.right and {
        0,0,-w,0, s,c,0,0, c,-s,0,0, z,y,-x,1
    } or {
        w,0,0,0, 0,c,s,0, 0,-s,c,0, x,y,z,1
    })
end

local function ease(t)
    t = math.max(0, math.min(1, t))
    return t*t*(3 - 2*t)
end

-- Инвентарь уже обновлён. До конца выброса второй экземпляр в руке не нужен.
-- Штатный контроллер VoxelCore заново задаёт модель перед каждым кадром HUD.
local function returning(m)
    if hud.hand_controller then return end
    local bag, slot = player.get_inventory(hud.get_player())
    if bag == m.bag and slot == m.slot and inventory.get(bag, slot) == m.id then
        local skeleton = gfx.skeletons
        skeleton.set_model("hand", skeleton.index("hand", "item"), nil)
    end
end

local function advance(m, t)
    local rig = m.rig
    if m.removing then
        -- Кнопка уходит вглубь, пружина выбрасывает дискету. Короткая пауза перед захватом.
        local resting = m.before and 0 or -1
        button(rig, m.box, resting - (1.53 + resting) * ease(t/.08) + .53 * ease((t-.09)/.09))
        if m.before then
            if t < .46 then returning(m) end
            local pop = 11 * ease((t-.08)/.09) - 1.2 * ease((t-.17)/.055)
            position(rig, m.box.layout.drive, pop + 28.2 * ease((t-.25)/.21))
        end
        if t < (m.before and .46 or .18) then return end
        medium(rig, m.after)
        m.removing = false
    end
    if m.after then
        if m.before then
            t = t - .46
            if not m.clicked then
                m.clicked = true
                m.play(m.box, "insert")
            end
        end
        -- Дожим и отскок защёлки совпадают со щелчком записи.
        local latch = ease((t-.33)/.055)
        local settle = ease((t-.385)/.06)
        position(rig, m.box.layout.drive, 38 - 36*ease(t/.36) - 2.5*latch + .5*settle)
        button(rig, m.box, -1 + 1.18*latch - .18*settle)
        if t < .445 then return end
    end
    return true
end

function floppy.cancel(key)
    motion[key] = nil
end

function floppy.show(box, rig, exchange)
    local drive, part = hardware.floppy(box.parts[hardware.bay]), box.parts.medium
    local key = rig:index("eject")
    rig:set_visible(rig:index("drive"), not not drive)
    rig:set_visible(key, not not drive)
    if not drive then
        floppy.cancel(box.key)
        rig:set_visible(rig:index("floppy"), false)
        rig:set_visible(rig:index("flap"), false)
        return
    end
    local m = motion[box.key]
    if exchange then
        m = exchange
        m.rig, m.box, m.after = rig, box, part
        m.removing, m.start = m.before or not part, time.precise_time()
        motion[box.key] = m
        medium(rig, m.before or part)
        if m.before then m.play(box, "eject", .93)
        elseif part then m.play(box, "insert")
        else m.play(box, "socket", 1.25, .48) end
        advance(m, 0)
    elseif not m or m.rig ~= rig or m.after ~= part then
        floppy.cancel(box.key)
        medium(rig, part)
        if part then position(rig, box.layout.drive, 0) end
        button(rig, box, part and 0 or -1)
    end
end

function floppy.tick()
    if not next(motion) then return end
    local now = time.precise_time()
    for key, m in pairs(motion) do
        if advance(m, now - m.start) then motion[key] = nil end
    end
end

return floppy

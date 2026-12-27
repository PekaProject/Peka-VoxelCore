-- VoxelCore рисует предмет после мира с отдельным буфером глубины.
-- В плоскости экрана модели z=0. Координаты кнопок отсчитываются от левого верхнего угла.
local controls = require("peka:controls")
local terminal = require("peka:terminal")
local view = {}
local box, doc, rig, bone, previous, camera, pid
local surface, canvas, width, height, signal, padX, padY, pad
local vw, vh, scale, left, top, start, pressed
local depth = .32
local halfFov = math.tan(.45)
local lifting, lowering = .26, .21
local returning, loweredAt

function view.scale(spec, w, h)
    local normal = math.min(w * .89 / spec.width, h * .86 / spec.height)
    local glass = spec.screen
    if not glass.pixels then return normal end
    -- Ради целого масштаба можно слегка сократить поля вокруг корпуса.
    local limit = math.min(w * .95 / spec.width, h * .92 / spec.height)
    local integer = math.floor(glass.w * limit / glass.pixels) * glass.pixels / glass.w
    return integer >= normal * .88 and integer or normal
end

local function layout(size)
    local spec = box.device
    vw, vh = size[1], size[2]
    doc.root.size, doc.world.size, doc.consent.size = size, size, size
    doc.question.pos = { (vw - 568) / 2, (vh - 228) / 2 }
    scale = view.scale(spec, vw, vh)
    local glass = spec.screen
    left, top = (vw - spec.width * scale) / 2, (vh - spec.height * scale) / 2
    local w, h = scale * glass.w, scale * glass.h
    local dx = width and w * padX / (width + 2 * padX) or 0
    local dy = height and h * padY / (height + 2 * padY) or 0
    surface.wpos = {left + scale * glass.x + dx, top + scale * glass.y + dy}
    surface.size = {w - 2*dx, h - 2*dy}
end

local function hit()
    local pos = input.get_mouse_pos()
    local x, y = (pos[1] - left) / scale, (pos[2] - top) / scale
    for _, b in ipairs(box.device.buttons) do
        if x >= b.x and y >= b.y and x < b.x + b.w and y < b.y + b.h then return b end
    end
end

function view.click(button)
    local b = button == 1 and hit()
    if not b then return controls.click(surface, button) end
    if b.key == "sleep" then return controls.leave() end
    -- Клавиатура запоминает фронт нажатия. Продлеваем только те кнопки,
    -- которые приложение опрашивает по текущему состоянию без очереди.
    local state = pressed["key:" .. b.key]
    state.tap = true
    state.pulse = time.precise_time() + (b.pulse or 0)
end

local function sway(offset, axis, h)
    return math.max(-.12, math.min(.12, vec3.dot(offset, axis))) * h * .1
end

-- Одна траектория в обе стороны. Внизу VoxelCore рисует модель предмета
-- в единицах мира, при игре модель с экраном задана в единицах корпуса.
local function pose(spec, w, h, down, worldModel)
    local grip = spec.grip
    local cam = cameras.get("core:first-person")
    local factor = 2 * depth * halfFov / h
    local s = view.scale(spec, w, h)
    local mat
    if down == 0 then
        mat = mat4.translate(mat4.idt(), {0, 0, -depth})
        s = s * factor
    elseif grip then
        local resting = math.min(.25 * w / spec.width, .25 * h / spec.height, .44 * h / spec.width)
        local x = math.min(w / 2 - .74 * spec.width * resting, .61 * h)
        -- У панели VoxelCore шаг ячейки 52 пикселя, верх в 65 пикселях от низа.
        local playerId = hud.get_player()
        local overlap = math.max(0, 26 * player.get_hotbar_size(playerId) - x)
        local clearance = 72 + .52 * spec.height * resting + .3 * overlap
        local y = h / 2 - math.max(.9 * spec.height * resting, .18 * h, clearance)
        -- У стандартного персонажа глаза на 0.7 блока выше центра. Берём только
        -- фактическое движение камеры, с учётом отключённой тряски в настройках.
        local offset = vec3.sub(cam:get_pos(), {player.get_pos(playerId)})
        offset[2] = offset[2] - .7
        x = x - sway(offset, cam:get_right(), h)
        y = y + sway(offset, cam:get_up(), h)
        local t = down * down * (3 - 2 * down)
        s = (s + (resting - s) * t) * factor
        -- Поднимаем ближний угол раньше, чем корпус приблизится к камере.
        mat = mat4.translate(mat4.idt(), {x * t * (1+t) * .5 * factor, -y * t*t * factor, -depth})
        mat4.rotate(mat, {0,0,1}, grip.roll * t, mat)
        mat4.rotate(mat, {0,1,0}, grip.yaw * t, mat)
        mat4.rotate(mat, {1,0,0}, grip.pitch * t, mat)
    else
        local rise = down ^ 3
        mat = mat4.translate(mat4.idt(), {0, -.28 * rise, -depth - .055 * rise})
        mat4.rotate(mat, {1,0,0}, -27 * rise, mat)
        s = s * factor
    end
    if worldModel then
        -- У предмета лицевая сторона смотрит вдоль -X, у рабочего экрана вдоль +Z.
        s = s / grip.scale
        mat4.rotate(mat, {0,1,0}, 90, mat)
    end
    mat4.scale(mat, {s,s,s}, mat)
    mat4.mul(cam:get_rot(), mat, mat)
    return mat
end

local function rest(spec, now)
    if returning == spec then return math.min(1, (now - loweredAt) / lowering) end
    return 1
end

function view.carry(spec)
    if returning ~= spec then returning = nil end
    if not spec or not spec.grip then return end
    local size = gui.get_viewport()
    local down = rest(spec, time.precise_time())
    if down == 1 then returning = nil end
    local skeleton = gfx.skeletons
    skeleton.set_matrix("hand", skeleton.index("hand", "item"), pose(spec, size[1], size[2], down, true))
end

local function hand()
    local size = gui.get_viewport()
    if size[1] ~= vw or size[2] ~= vh then layout(size) end
    local now = time.precise_time()
    local down = math.max(0, 1 - (now - start) / lifting)
    local spec = box.device
    local waiting = spec.grip and not signal
    rig:set_matrix(bone, pose(spec, vw, vh, down, waiting))
    rig:set_model(bone, waiting and item.model_name(item.index(spec.item)) or spec.model)
    rig:set_texture("$signal", signal or "blocks:peka_ink")
    local mouse = not doc.consent.visible and input.is_pressed("mouse:left") and hit()
    for _, b in ipairs(box.device.buttons) do
        local key = "key:" .. b.key
        local state = pressed[key]
        state.down = b == mouse or now < state.pulse
        if state.down or state.tap or b.key ~= "sleep" and input.is_pressed(key) then state.untilTime = now + .08 end
        if b.texture then
            local tex = now < state.untilTime and b.down or b.texture
            if tex ~= state.texture then
                rig:set_texture("$" .. b.key, tex)
                state.texture = tex
            end
        end
    end
end

-- До запуска оболочки у BIOS и терминала может быть другое соотношение сторон.
-- В родном режиме экран передаётся на модель без копирования строк.
local function frame(pixels, w, h)
    if width ~= w or height ~= h then
        if canvas then canvas:unbind_texture() end
        width, height = w, h
        local glass = box.device.screen
        local ratio = glass.w / glass.h
        padX = math.max(0, math.floor((h * ratio - w) / 2 + .5))
        padY = math.max(0, math.floor((w / ratio - h) / 2 + .5))
        pad = string.rep("\0\0\0\255", padX + padY * w)
        canvas = Canvas({w + 2*padX, h + 2*padY})
        canvas:create_texture("peka_hand_display")
        layout(gui.get_viewport())
    end
    if padY > 0 then return pad .. pixels .. pad end
    if padX == 0 then return pixels end
    local rows = {}
    for y = 1, h do rows[y] = pad .. pixels:sub((y-1)*w*4+1, y*w*4) .. pad end
    return table.concat(rows)
end

local function display(pixels, state, w, message, h)
    if not pixels then
        signal = nil
        if state == "restart" then return end
        controls.leave()
        if state ~= "off" and state ~= "halt" then
            time.post_runnable(function() gui.alert(tostring(state) .. " " .. tostring(w or "")) end)
        end
        return
    end
    pixels = frame(pixels, w, h)
    canvas:set_data(Bytearray(pixels))
    canvas:update()
    signal = "peka_hand_display"
    rig:set_texture("$signal", signal)
end

function view.open(document, device, consent)
    doc, box, pid = document, device, hud.get_player()
    surface, pressed = {}, {}
    for _, b in ipairs(box.device.buttons) do
        pressed["key:" .. b.key] = { untilTime = 0, pulse = 0 }
    end
    box.hand.pressed = function(key)
        local state = pressed[key]
        if state and state.tap then
            state.tap = nil
            return true
        end
        return input.is_pressed(key) or (state and state.down)
    end
    doc.bezel.visible, doc.bar.visible, doc.world.visible = false, false, true
    layout(gui.get_viewport())
    camera = player.get_camera(pid)
    player.set_camera(pid, cameras.index("core:first-person"))
    rig = gfx.skeletons.get("hand")
    bone = rig:index("item")
    local now = time.precise_time()
    start = now - (1 - rest(box.device, now)) * lifting
    returning = nil
    previous, hud.hand_controller = hud.hand_controller, hand
    hand()
    controls.open(doc.root, function() end, doc.typing, surface, doc.pointer, consent)
    terminal.open(box.x, box.y, box.z, display, 0, nil, nil, nil, false, box)
end

function view.close()
    if not box then return end
    box.hand.pressed = nil
    if hud.hand_controller == hand then
        hud.hand_controller = previous
        rig:set_model(bone, nil)
        rig:set_texture("$signal", "blocks:peka_ink")
        if not previous then
            hud.default_hand_controller()
            if box.device.grip then
                local now = time.precise_time()
                returning = box.device
                loweredAt = now - math.max(0, 1 - (now - start) / lifting) * lowering
                view.carry(require("peka:device_api").selected())
            end
        end
    end
    if player.get_camera(pid) == cameras.index("core:first-person") then player.set_camera(pid, camera) end
    if canvas then canvas:unbind_texture() end
    padX, padY, pad = nil
    box, doc, rig, previous, surface, canvas, width, height, signal, pressed = nil
end

return view

-- Keep the keyboard camera independent of the character's rotation and zoom.
local view = {}
local playerId, previous, camera
local eye, yaw, pitch, fov, zoom
local avatar, visible
local key, baseYaw, basePitch, fit, free
local targetZoom, lastFrame
local preferences
-- Camera preferences are local to this player and world. They never travel with a disk.
local path = "world:client/peka-views.json"

local function loadViews()
    preferences = {}
    if not file.isfile(path) or file.length(path) > 32768 then return end
    local saved = json.parse(file.read(path))
    for _, v in ipairs(saved) do
        if type(v) == "table" and type(v.id) == "string" and #v.id <= 256
                and type(v.yaw) == "number" and math.abs(v.yaw) <= 7
                and type(v.pitch) == "number" and math.abs(v.pitch) <= 4
                and type(v.zoom) == "number" and v.zoom > 0 and v.zoom <= 6 then
            preferences[#preferences+1] = v
            if #preferences == 48 then break end
        end
    end
end

local function savedView()
    if not preferences then pcall(loadViews) end
    for i, v in ipairs(preferences) do
        if v.id == key then return v, i end
    end
end

local function clamp(z)
    return math.max(1, math.min(6, z))
end

function view.recover()
    -- The world may have been saved during camera adjustment.
    local pid = hud.get_player()
    if player.get_camera(pid) == cameras.index("peka:keyboard") then
        player.set_camera(pid, cameras.index("core:first-person"))
    end
end

function view.close()
    if not camera then return end
    if avatar and entities.exists(avatar) then
        entities.get(avatar).skeleton:set_visible(visible)
    end
    avatar, visible = nil, nil
    if player.get_camera(playerId) == camera.cid then player.set_camera(playerId, previous) end
    playerId, previous, camera, eye, key = nil, nil, nil, nil, nil
end

function view.adjust(dx, dy, wheel)
    local now = time.precise_time()
    if wheel ~= 0 then targetZoom = clamp(targetZoom * 1.12 ^ wheel) end
    if zoom ~= targetZoom then
        local dt = math.max(0, math.min(.05, now - lastFrame))
        zoom = targetZoom + (zoom - targetZoom) * math.exp(-22 * dt)
        if math.abs(targetZoom - zoom) < .001 then zoom = targetZoom end
    elseif lastFrame and dx == 0 and dy == 0 then
        lastFrame = now
        return targetZoom
    end
    lastFrame = now
    -- Keep pixel scaling linear even at a wide field of view.
    local half = math.atan(math.tan(math.rad(fov) * .5) / zoom)
    local step = 2 * half / math.max(1, gui.get_viewport()[2])
    yaw = yaw + dx * step
    pitch = math.max(-1.562, math.min(1.562, pitch - dy * step))
    local radius = math.cos(pitch) * 16
    camera:look_at({ eye[1] + radius * math.sin(yaw), eye[2] + 16 * math.sin(pitch), eye[3] - radius * math.cos(yaw) })
    camera:set_zoom(2 * math.deg(half) / fov)
    return targetZoom
end

-- Fit all four corners when taking the keyboard so the near edge stays visible at an angle.
local function scale(g)
    local size = gui.get_viewport()
    local aspect = size[1] / math.max(size[2], 1)
    local cx, sx, cy, sy = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    local extent = 0
    for i = -1, 1, 2 do
        for j = -1, 1, 2 do
            local u = i * g.w * g.glass.w * .5
            local v = j * g.h * g.glass.h * .5 + g.glass.y
            local function offset(k)
                return g.center[k] - eye[k] + u * g.u[k] + v * g.v[k] + g.glass.z * g.normal[k]
            end
            local x, y, z = offset(1), offset(2), offset(3)
            local a = x * sx - z * cx
            local d = cy * a + sy * y
            if d < .04 then return 1 end
            extent = math.max(extent, math.abs(x * cx + z * sx) / d / aspect, math.abs(y * cy - sy * a) / d)
        end
    end
    return math.max(1, math.min(6, .78 * math.tan(math.rad(fov) * .5) / extent))
end

function view.remember()
    if not key then return end
    -- A quick Enter after scrolling commits the whole wheel step.
    zoom, lastFrame = targetZoom, nil
    view.adjust(0, 0, 0)
    local v = { id = key, yaw = (yaw-baseYaw+math.pi) % (2*math.pi) - math.pi,
        pitch = pitch-basePitch, zoom = zoom/fit }
    if free then
        v.x, v.y, v.z = eye[1], eye[2], eye[3]
        local h = block.raycast(eye, camera:get_front(), 64)
        if h then
            local q = h.endpoint
            v.distance = math.sqrt((q[1]-v.x)^2 + (q[2]-v.y)^2 + (q[3]-v.z)^2)
        end
    end
    local _, index = savedView()
    if index then table.remove(preferences, index) end
    table.insert(preferences, 1, v)
    preferences[49] = nil
    local ok, written = pcall(function()
        file.mkdirs("world:client")
        return file.write(path, json.tostring(preferences))
    end)
    if not ok or written == false then print("Peka", "Не удалось записать ракурс клавиатуры") end
end

function view.reset()
    view.close()
    preferences = nil
end

local function direction(x,y,z)
    return math.atan2(x,-z), math.atan2(y,math.sqrt(x*x+z*z))
end

function view.open(pid, target, screen, keyboard)
    view.close()
    playerId, previous = pid, player.get_camera(pid)
    camera = cameras.get("peka:keyboard")
    local first = cameras.get("core:first-person")
    eye, fov, zoom = first:get_pos(), first:get_fov(), 1
    local d = first:get_front()
    if target then d = { target[1] - eye[1], target[2] - eye[2], target[3] - eye[3] } end
    yaw, pitch = direction(d[1],d[2],d[3])
    key = (player.get_name(pid) or tostring(pid)) .. "/" .. keyboard
    baseYaw, basePitch, fit = 0, 0, 1
    free = not (screen and target)
    if not free then
        key = key .. "/" .. screen.id .. "/" .. screen.glass.mode
        baseYaw, basePitch, fit = yaw, pitch, scale(screen)
        zoom = fit
    end
    local pos = savedView()
    if pos and not free then
        yaw, pitch, zoom = yaw + pos.yaw, pitch + pos.pitch, clamp(fit * pos.zoom)
    elseif pos and type(pos.x) == "number" and type(pos.y) == "number" and type(pos.z) == "number" then
        local x,y,z = pos.x-eye[1], pos.y-eye[2], pos.z-eye[3]
        -- A distant wall is not tied to the keyboard. From the same seat,
        -- keep the chosen point in view as the player's eye moves.
        if x*x+y*y+z*z <= 2.25 then
            yaw, pitch, zoom = pos.yaw, pos.pitch, clamp(pos.zoom)
            local length = pos.distance
            if type(length) == "number" and length > 1.5 and length <= 64 then
                local r = math.cos(pitch) * length
                yaw, pitch = direction(x+r*math.sin(yaw), y+length*math.sin(pitch), z-r*math.cos(yaw))
            end
        end
    end
    targetZoom, lastFrame = zoom, nil
    camera:set_fov(fov)
    camera:set_pos(eye)
    view.adjust(0, 0, 0)
    -- A custom camera also draws the player's head. Restore this model's previous visibility on
    -- exit.
    local id = player.get_entity(pid)
    if id and entities.exists(id) then
        local rig = entities.get(id).skeleton
        avatar, visible = id, rig:is_visible()
        rig:set_visible(false)
    end
    player.set_camera(pid, camera.cid)
end

function view.zoom()
    return camera and zoom
end

return view

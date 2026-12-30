local mount = require("peka:mount")
local chassis = require("peka:chassis")
local controls = require("peka:controls")
local inspect = {}
local state

local function alt()
    return input.is_pressed("key:left-alt") or input.is_pressed("key:right-alt")
end

function inspect.close()
    local s = state
    if not s then return end
    state = nil
    for _, name in ipairs(s.bindings) do input.set_enabled(name, true) end
    if s.avatar and entities.exists(s.avatar) then
        entities.get(s.avatar).skeleton:set_visible(s.visible)
    end
    if player.get_camera(s.pid) == s.camera.cid then
        player.set_camera(s.pid, s.previous)
        player.set_rot(s.pid, unpack(s.rotation))
    end
end

function inspect.active()
    return state ~= nil
end

function inspect.open(box,pid)
    if state or box.layout.portable or not alt() then return false end
    local prev = player.get_camera(pid)
    local cam = cameras.get("peka:keyboard")
    local from = cameras.get(prev)
    if not from or not from:is_perspective() or prev == cam.cid then return false end
    local _,slot = player.get_inventory(pid)
    state = {
        pid=pid, box=box, camera=cam, previous=prev, slot=slot, rotation={player.get_rot(pid)},
        origin=from:get_pos(), direction=from:get_front(), fov=from:get_fov(),
        yaw=0, pitch=.07, targetX=0, targetY=0, zoom=1, bindings={},
        avatar=player.get_entity(pid), start=time.precise_time(), alt=true
    }
    if state.avatar and entities.exists(state.avatar) then
        local rig = entities.get(state.avatar).skeleton
        state.visible = rig:is_visible()
        rig:set_visible(false)
    end
    for _,name in ipairs(input.get_bindings()) do
        if (name:match("^movement%.") or name:match("^player%.") or name:match("^camera%."))
            and (not input.is_enabled or input.is_enabled(name)) then
            input.set_enabled(name,false)
            state.bindings[#state.bindings+1] = name
        end
    end
    cam:set_pos(state.origin)
    cam:set_fov(state.fov)
    cam:set_zoom(1)
    player.set_camera(pid,cam.cid)
    return true
end

local function clamp(n,lo,hi)
    return math.max(lo,math.min(hi,n))
end

function inspect.tick()
    local s = state
    if not s then return end
    local box,pid,cam = s.box,s.pid,s.camera
    local pressed = alt()
    if pid ~= hud.get_player() or player.get_camera(pid) ~= cam.cid or controls.interrupted()
        or hud.is_inventory_open() or input.is_pressed("key:escape") or pressed and not s.alt
        or not chassis.valid(box) or box.remote and chassis.get(box.x,box.y,box.z)~=box then
        return inspect.close()
    end
    s.alt = pressed
    local x,y,z = player.get_pos(pid)
    if not x or (x-box.x-.5)^2+(y-box.y-.5)^2+(z-box.z-.5)^2>36 then return inspect.close() end
    local wheel = input.get_mouse_scroll()
    local _,slot = player.get_inventory(pid)
    if wheel ~= 0 then
        s.zoom = clamp(s.zoom*1.14^wheel,.7,3.8)
        -- The native hotbar has already handled the same scroll.
        player.set_selected_slot(pid,s.slot)
    else s.slot = slot end
    local t = clamp((time.precise_time()-s.start)/.26,0,1)
    local delta = input.get_mouse_delta()
    local dx,dy = delta[1],delta[2]
    local step = 1.1/math.max(1,gui.get_viewport()[2])
    if t >= 1 then
        if input.is_pressed("mouse:left") then
            s.yaw = s.yaw-dx*step*3.1
            s.pitch = clamp(s.pitch+dy*step*3.1,-.28,1.3)
            s.targetX,s.targetY = 0,0
        else
            s.targetX = clamp(s.targetX+dx*step/s.zoom,-.64,.64)
            s.targetY = clamp(s.targetY-dy*step/s.zoom,-.6,.6)
        end
    end
    -- Rotate about the machine. Moving the reticle only changes the sightline.
    local u,v,w,r = mount.axes(box)
    local co,si = math.cos(s.yaw),math.sin(s.yaw)
    local ux,uz = co*u+si*w,co*v+si*r
    local rx,rz = co*w-si*u,co*r-si*v
    local sn,cs = math.sin(s.pitch),math.cos(s.pitch)
    local goal = {box.x+.5,box.y+.51,box.z+.5}
    local axis = {ux*cs,-sn,uz*cs}
    local right,up = {rx,0,rz},{ux*sn,cs,uz*sn}
    local eye,focus = {},{}
    local f = t*t*(3-2*t)
    for i=1,3 do
        eye[i] = s.origin[i]*(1-f)+(goal[i]-axis[i]*1.33)*f
        local aim = goal[i]+right[i]*s.targetX+up[i]*s.targetY
        focus[i] = (s.origin[i]+s.direction[i]*1.33)*(1-f)+aim*f
    end
    cam:set_pos(eye)
    cam:set_fov(s.fov*(1-f)+60*f)
    cam:set_zoom(math.deg(2*math.atan(math.tan(math.rad(30))/s.zoom))/60)
    cam:look_at(focus)
    return box
end

return inspect

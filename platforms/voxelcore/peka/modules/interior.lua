-- Exterior parts share the button skeleton. The interior only appears with the cover off.
local M={}
local usb=require("peka:usb")
local floppy=require("peka:floppy")
local hinge=require("peka:hinge")
local models,switches={},{}
local names={"board","cpu","memory1","memory2","video","audio","hdd","fdd"}
local parts=require("machine.hardware").parts

local function remove(list,key)
    local entity=list[key]
    if entity then
        list[key]=nil
        if entities.exists(entity:get_uid()) then entity:despawn() end
    end
end

function M.remove(key)
    remove(models,key)
    hinge.cancel(key)
    usb.cancel(key)
    floppy.cancel(key)
    remove(switches,key)
end

function M.clear()
    for key in pairs(models) do remove(models,key) end
    for key in pairs(switches) do M.remove(key) end
end

local origin={0,0,0}
local function mount(box,name)
    local mounts=box.layout.mounts
    return mounts and (mounts[name] or mounts.board) or origin
end

local function offset(rig,index,v,dz)
    rig:set_matrix(index,mat4.translate(mat4.idt(),{v[1]/64,v[2]/64,(v[3]+(dz or 0))/64}))
end

local function rotor(rig,name,x,y,z,size,angle,v)
    local scale=size/64
    local c,s=math.cos(angle)*scale,math.sin(angle)*scale
    rig:set_matrix(rig:index(name),{scale,0,0,0, 0,c,s,0, 0,-s,c,0,
        (x+v[1]-32)/64,(y+v[2]-32)/64,(z+v[3]-32)/64,1})
end

function M.spin(box,time)
    local e=models[box.key]
    if not e or not entities.exists(e:get_uid()) then return end
    rotor(e.skeleton,"cooler",18.54,42.5,18,16,time*5.2,mount(box,"board"))
    rotor(e.skeleton,"intake",13.6,14,49,14,time*3.6,mount(box,"intake"))
end

-- Keep three LEDs on one entity. Distant computers need neither the empty frame nor its timers.
function M.dark(pc)
    local e=pc.lamps
    if e and entities.exists(e:get_uid()) then e:despawn() end
    pc.lamps,pc.indication,pc.lastLight=nil,nil,nil
end

local function orient(rig,x,y,z)
    local a,b,c=block.get_X(x,y,z)
    local d,f,g=block.get_Y(x,y,z)
    local h,i,j=block.get_Z(x,y,z)
    rig:set_matrix(0,{a,b,c,0,d,f,g,0,h,i,j,0,0,0,0,1})
    return a,c,h,j
end

-- VoxelCore 0.33.1 lights the same face differently in BlocksRenderer and model.glslv. Match the
-- cover and panel to the chassis.
local function shade(x,z)
    local blockLight=.7+.3*(.528265*x-.163704*z)
    local modelLight=.8+.2*(.411934*x-.279161*z)
    local k=blockLight/modelLight
    return {k,k,k}
end

local fittings={
    power_light="power_light", drive="drive", flap="flap",
    eject="eject_key", power="power_key", reset="reset_key"
}
local function panel(box)
    local e=switches[box.key]
    if not e or not entities.exists(e:get_uid()) then
        e=entities.spawn("peka:switches",{box.x+.5,box.y+.5,box.z+.5})
        switches[box.key]=e
        e.rigidbody:set_selectable(false)
        e.skeleton:set_interpolated(false)
        local prefix=box.layout.prefix
        for node,name in pairs(fittings) do
            e.skeleton:set_model(e.skeleton:index(node),prefix..name)
        end
        local name=box.layout.portable and "lid" or "cover"
        e.skeleton:set_model(e.skeleton:index(name),prefix..name)
        offset(e.skeleton,e.skeleton:index("bearing"),mount(box,"intake"))
    end
    local rig=e.skeleton
    local ax,az,bx,bz=orient(rig,box.x,box.y,box.z)
    local side,front=shade(-ax,-az),shade(bx,bz)
    rig:set_color(side,rig:index("cover"))
    rig:set_color(side,rig:index("bearing"))
    local drive=box.layout.drive.right and shade(ax,az) or front
    rig:set_color(drive,rig:index("drive"))
    rig:set_color(drive,rig:index("flap"))
    rig:set_color(front,rig:index("power_light"))
    return rig
end

function M.turn(box)
    hinge.turn(box,panel(box))
end

function M.flash(box,port,insert,on,id)
    if vc.is_client() then usb.slide(box,panel(box),port,insert,on,id) end
end

function M.emptyDrive(box,play)
    floppy.show(box,panel(box),{play=play})
end

function M.press(box,action)
    local rig=panel(box)
    return function(depth)
        if not rig then return end
        local e=switches[box.key]
        if not e or e.skeleton~=rig or not entities.exists(e:get_uid()) then
            rig=nil
            return
        end
        local delta=box.layout.portable and {0,-.32*depth/64,0}
            or {0,0,-depth*(action=="power" and .82 or .57)/64}
        rig:set_matrix(rig:index(action),mat4.translate(mat4.idt(),delta))
    end
end

local lamps={"hdd","fdd","net"}
function M.activity(pc,mask,now)
    local e=pc.lamps
    if mask==0 then
        if not e then return end
        if now-pc.lastLight>1.5 then return M.dark(pc) end
    else pc.lastLight=now end
    if e and not entities.exists(e:get_uid()) then
        pc.lamps,pc.indication,e=nil,nil,nil
        if mask==0 then return end
    end
    if mask==pc.indication then return end
    if not e then
        local box=pc.box
        e=entities.spawn("peka:activity",{box.x+.5,box.y+.5,box.z+.5})
        e.rigidbody:set_selectable(false)
        e.skeleton:set_interpolated(false)
        local prefix=box.layout.prefix.."lamp_"
        for _,name in ipairs(lamps) do
            e.skeleton:set_model(e.skeleton:index(name),prefix..name)
        end
        pc.lamps=e
    end
    orient(e.skeleton,pc.box.x,pc.box.y,pc.box.z)
    for i,name in ipairs(lamps) do
        e.skeleton:set_visible(e.skeleton:index(name),bit.band(mask,2^(i-1))~=0)
    end
    pc.indication=mask
end

function M.update(box,on,exchange)
    local x,y,z=box.x,box.y,box.z
    if not vc.is_client() then return end
    local outer=panel(box)
    if box.layout.portable then hinge.show(box,outer) end
    outer:set_visible(outer:index("cover"),not box.open)
    outer:set_visible(outer:index("power_light"),on)
    outer:set_visible(outer:index("bearing"),box.open and on)
    usb.show(box,outer,on)
    floppy.show(box,outer,exchange)
    local filled=false
    if box.open then
        for _,id in ipairs(box.parts) do
            if parts[id] then filled=true break end
        end
    end
    if not filled then return remove(models,box.key) end
    local e=models[box.key]
    if not e or not entities.exists(e:get_uid()) then
        e=entities.spawn("peka:interior",{x+0.5,y+0.5,z+0.5})
        models[box.key]=e
        e.rigidbody:set_selectable(false)
        e.skeleton:set_interpolated(false)
    end
    local rig=e.skeleton
    orient(rig,x,y,z)
    rig:set_visible(rig:index("cooler"),not not box.parts[2])
    rig:set_visible(rig:index("intake"),on)
    M.spin(box,0)
    for n,name in ipairs(names) do
        local k=rig:index(name)
        local part=parts[box.parts[n]] and box.parts[n]
        rig:set_visible(k,not not part)
        if part then
            local model=part=="d2_m1" and "board" or part:sub(4)
            rig:set_model(k,"peka_"..model)
            offset(rig,k,mount(box,name),n==4 and 6 or 0)
        end
    end
    return e
end

return M

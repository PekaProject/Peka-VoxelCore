local mount=require("peka:mount")
local M={}
local usb=require("peka:usb")
local floppy=require("peka:floppy")
local hinge=require("peka:hinge")
local models,switches,windows={},{},{}
local slides,covers={},{}
local nextView,eye=0,nil
local preview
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
    if preview and preview.key==key then preview=nil end
    windows[key],slides[key],covers[key]=nil,nil,nil
    remove(models,key)
    hinge.cancel(key)
    usb.cancel(key)
    floppy.cancel(key)
    remove(switches,key)
end

function M.clear()
    for key in pairs(models) do remove(models,key) end
    for key in pairs(switches) do M.remove(key) end
    nextView,eye=0,nil
end

function M.visible(box)
    return models[box.key]~=nil
end

local function inRange(box,p)
    local dx,dy,dz=box.x+.5-p[1],box.y+.5-p[2],box.z+.5-p[3]
    local limit=models[box.key] and 13 or 11
    return dx*dx+dy*dy+dz*dz<limit*limit
end

function M.spin(box,time)
    local e=models[box.key]
    if not e or not entities.exists(e:get_uid()) then return end
    -- Always set the initial pose. A distant open case still shows the installed parts.
    if time~=0 and (e.skeleton:is_culled() or eye and not inRange(box,eye)) then return end
    local m=slides[box.key]
    mount.rotor(box,e.skeleton,"cooler",18.7,42,16.5,13.2,time*5.2,m and m.slot==2 and m.distance or 0)
    mount.rotor(box,e.skeleton,"intake",14.95,13.8,48.75,14,time*3.6)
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
        if box.layout.window then
            e.skeleton:set_model(e.skeleton:index("glass"),"peka_t_glass")
        end
        local name=box.layout.portable and "lid" or "cover"
        e.skeleton:set_model(e.skeleton:index(name),prefix..name)
    end
    local rig=e.skeleton
    local ax,az,bx,bz=orient(rig,box.x,box.y,box.z)
    local side,front=shade(-ax,-az),shade(bx,bz)
    rig:set_color(box.layout.rear and shade(-bx,-bz) or side,rig:index("cover"))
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

local function slotModel(box,rig,node,slot,part)
    local i=rig:index(node)
    rig:set_visible(i,not not part)
    if part then
        rig:set_model(i,mount.model(part))
        if slot then rig:set_matrix(i,mount.pose(box,slot,part)) end
    end
end

local function populate(box)
    local e=models[box.key]
    if not e or not entities.exists(e:get_uid()) then
        e=entities.spawn("peka:interior",{box.x+.5,box.y+.5,box.z+.5})
        models[box.key]=e
        e.rigidbody:set_selectable(false)
        e.skeleton:set_interpolated(false)
        e.skeleton:set_visible(e.skeleton:index("preview"),false)
        M.spin(box,0)
    end
    local rig=e.skeleton
    if slides[box.key] then
        slides[box.key]=nil
        M.spin(box,0)
    end
    mount.orient(box,rig)
    rig:set_visible(rig:index("cooler"),not not box.parts[2])
    rig:set_visible(rig:index("intake"),true)
    for n,name in ipairs(names) do
        local part=box.parts[n]
        slotModel(box,rig,name,n,parts[part] and part)
    end
    local bay=box.parts[8]
    local rear=box.layout.rear
    local board=box.parts[1]
    local lead
    if rear then lead=bay=="d2_fdd" and "d2_lead_lower" or "d2_lead_second"
    else lead=bay=="d2_fdd" and "d2_lead_floppy" or "d2_lead_bay" end
    slotModel(box,rig,"loom",nil,board and (rear and "d2_lead_a14" or "d2_lead_board"))
    slotModel(box,rig,"disk_wire",nil,board and box.parts[7] and (rear and "d2_lead_rear" or "d2_lead_hard"))
    slotModel(box,rig,"bay_wire",nil,board and bay and lead)
    return e
end

local function position()
    if not hud then return end
    local pid=hud.get_player()
    local cam=pid and cameras.get(player.get_camera(pid))
    if cam then return cam:get_pos() end
end

function M.preview(box,slot,part)
    local e=box and slot and not slides[box.key] and models[box.key]
    if preview then
        if e==preview.entity and slot==preview.slot and preview.part==part then return end
        local old=preview.entity
        if entities.exists(old:get_uid()) then
            old.skeleton:set_visible(old.skeleton:index("preview"),false)
        end
        preview=nil
    end
    if not e or not entities.exists(e:get_uid()) then return end
    local rig=e.skeleton
    slotModel(box,rig,"preview",slot,part)
    rig:set_color({1.2,1.55,1.42,.51},rig:index("preview"))
    preview={key=box.key,entity=e,slot=slot,part=part}
end

local function smooth(t)
    return t*t*(3-2*t)
end

local function movePart(m,t)
    local rig=m.entity.skeleton
    local slot=m.slot
    local node=rig:index(names[slot])
    local amount=m.removing and smooth(t) or 1-smooth(t)
    m.distance=((slot==1 and 37 or 31)-m.box.layout.edge)*amount
    rig:set_matrix(node,mount.pose(m.box,slot,m.part,m.distance))
    if slot==2 then
        mount.rotor(m.box,rig,"cooler",18.7,42,16.5,13.2,0,m.distance)
        rig:set_visible(rig:index("cooler"),not m.removing or t<1)
    end
    rig:set_visible(node,not m.removing or t<1)
    if m.removing and t<1 and not hud.hand_controller and m.bag then
        local bag,slot=player.get_inventory(hud.get_player())
        if m.bag==bag and m.from==slot and inventory.get(bag,slot)==m.id then
            gfx.skeletons.set_model("hand",gfx.skeletons.index("hand","item"),nil)
        end
    end
end

function M.transfer(box,slot,before,bag,from,id)
    if not vc.is_client() or not box.open then return end
    local e=models[box.key]
    if not e or not entities.exists(e:get_uid()) then return end
    M.preview()
    local after=box.parts[slot]
    local part=after or before
    if not parts[part] then return end
    local m={box=box,entity=e,slot=slot,part=part,removing=not after,
             bag=bag,from=from,id=id,start=time.precise_time()}
    slides[box.key]=m
    slotModel(box,e.skeleton,names[slot],slot,part)
    movePart(m,0)
end

local function moveCover(m,t)
    local rig=m.entity.skeleton
    local i=rig:index("cover")
    local open=m.open
    m.position=m.from+(m.to-m.from)*t
    local lift=smooth(m.position)
    local slide=math.min(1,lift*3)
    local offset=m.box.layout.rear and {0,lift*.095,-slide*.054-lift*.13} or
                                          {-slide*.054-lift*.13,lift*.095,-lift*.12}
    local transform=mat4.translate(mat4.idt(),offset)
    rig:set_matrix(i,transform)
    if m.box.layout.window then
        local glass=rig:index("glass")
        rig:set_matrix(glass,transform)
        rig:set_visible(glass,not open or t<1)
    end
    rig:set_visible(i,not open or t<1)
end

function M.cover(box)
    local e=switches[box.key]
    if not e or not entities.exists(e:get_uid()) then return end
    local last=covers[box.key]
    local from=last and last.position or (box.open and 0 or 1)
    local to=box.open and 1 or 0
    local m={box=box,entity=e,start=time.precise_time(),open=box.open,from=from,to=to,
             duration=math.max(.04,.26*math.abs(from-to))}
    covers[box.key]=m
    moveCover(m,0)
end

local function tint(box,near)
    local e=switches[box.key]
    if e and entities.exists(e:get_uid()) then
        local rig=e.skeleton
        rig:set_color({1,1,1,near and .28 or 1},rig:index("glass"))
    end
end

function M.tick()
    local now=time.precise_time()
    for key,m in pairs(slides) do
        local t=math.min(1,(now-m.start)/.21)
        if entities.exists(m.entity:get_uid()) then movePart(m,t) end
        if t==1 then slides[key]=nil end
    end
    for key,m in pairs(covers) do
        local t=math.min(1,(now-m.start)/m.duration)
        if entities.exists(m.entity:get_uid()) then
            moveCover(m,t)
            if t==1 and not m.open and not m.box.layout.window then remove(models,key) end
        end
        if t==1 then covers[key]=nil end
    end
    if now>=nextView and (next(windows) or next(models)) then
        nextView=now+.35
        eye=position()
        if eye then
            for key,box in pairs(windows) do
                if inRange(box,eye) then
                    if not models[key] or not entities.exists(models[key]:get_uid()) then
                        populate(box)
                        tint(box,true)
                    end
                elseif models[key] then
                    remove(models,key)
                    tint(box,false)
                end
            end
        end
    end
end

function M.update(box,on,exchange)
    if not vc.is_client() then return end
    local outer=panel(box)
    if box.layout.portable then hinge.show(box,outer) end
    if not covers[box.key] then
        outer:set_visible(outer:index("cover"),not box.open)
        outer:set_visible(outer:index("glass"),box.layout.window and not box.open or false)
    end
    outer:set_visible(outer:index("power_light"),on)
    usb.show(box,outer,on)
    floppy.show(box,outer,exchange)
    windows[box.key]=box.layout.window and not box.open and box or nil
    if box.layout.window then
        local p=position()
        local near=p and inRange(box,p)
        tint(box,near)
        if near then return populate(box) end
    end
    if box.open or covers[box.key] then return populate(box) end
    remove(models,box.key)
end

return M

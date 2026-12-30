-- Displays, external input and audio share one connection graph.
local Panels=require("voxelcore.peka.modules.panels")
local contacts=require("peka:contacts")
local mechanics=require("peka:mechanics")
local M={}
local nodes,dirty,computers,groups,byCell,slots={},{},{},{},{},{}
local speakers,buses={},{}
local nextCheck=0
local sectors
local chassis=require("peka:chassis")
local hinge=require("peka:hinge")
local multiplayer=require("peka:multiplayer")
-- Use the same bounds for rendering, ray hits, camera and cursor.
local dm={w=51/64,h=32/64,y=5.5/64,z=27.15/64,led="peka_dm_",mode=1,keys=30.7/64}
local lm={w=61/64,h=38.125/64,y=5.75/64,z=15.1/64,led="peka_lm_",mode=4,keys=15.8/64}
local wall={w=.95,h=.93,y=0,z=.508,mode=1}
local key=Panels.key

function M.mark(x,y,z)
    local k=key(x,y,z)
    if not dirty[k] then dirty[k]={key=k,x=x,y=y,z=z} end
end

local function light(rig,p)
    local v=(p.brightness or 100)/100
    rig:set_color({v,v,v},rig:index("picture"))
end

-- on_placed can precede the block change. Read the final state on the next tick.
local function read(p)
    local x,y,z=p.x,p.y,p.z
    local id=block.get(x,y,z)
    local style=chassis.style(id)
    local desktop=id==block.index("peka:desktop") and dm or id==block.index("peka:lcd") and lm
    if style then
        p.kind,p.glass="computer",style.layout.glass
        if style.folded or (style.layout.portable and hinge.busy(p.key)) then
            p.glass=nil
        end
    elseif desktop or id==block.index("peka:monitor") then
        p.kind=desktop and "desktop" or "monitor"
        p.glass=desktop or wall
        if desktop then
            p.off=block.get_field(x,y,z,"off")==1
            p.brightness=100-math.max(0,math.min(80,block.get_field(x,y,z,"dim") or 0))
            p.volume=100-math.max(0,math.min(100,block.get_field(x,y,z,"quiet") or 0))
        end
        p.output=block.get_field(x,y,z,"output")==1 and 1 or 0
    elseif id==block.index("peka:d_link") or id==block.index("peka:cable_pair") then
        p.kind="cable"
    elseif id==block.index("peka:keyboard") or id==block.index("peka:keyboard_t") then
        p.kind="keyboard"
        p.output=block.get_field(x,y,z,"output")==1 and 1 or 0
    elseif id==block.index("peka:speakers") then
        p.kind="speakers"
        p.muted=block.get_field(x,y,z,"muted")==1
    end
    if p.kind and p.kind~="computer" and p.kind~="cable" then
        -- Zero means automatic. Y+1 also covers the bottom layer of the world.
        local y1=block.get_field(x,y,z,"src_y") or 0
        if y1>0 then
            p.sx,p.sy,p.sz=block.get_field(x,y,z,"src_x"),y1-1,block.get_field(x,y,z,"src_z")
            p.pin=key(p.sx,p.sy,p.sz)
        end
    end
    if p.glass then
        p.orientation=block.get_rotation(x,y,z)
        p.u,p.v,p.normal={block.get_X(x,y,z)},{block.get_Y(x,y,z)},{block.get_Z(x,y,z)}
    end
    if multiplayer.client then multiplayer.client:fields(p) end
    local old=nodes[p.key]
    if not p.kind then nodes[p.key]=nil return old~=nil end
    if old and old.glass==p.glass and old.kind==p.kind and old.output==p.output and old.orientation==p.orientation
            and old.muted==p.muted and old.pin==p.pin and old.off==p.off then
        -- A dial does not alter wiring. Preserve the active Canvas and camera target.
        local g=byCell[p.key]
        if g and old.brightness~=p.brightness then
            old.brightness=p.brightness
            if g.panel and entities.exists(g.panel:get_uid()) then light(g.panel.skeleton,old) end
        end
        if g and old.volume~=p.volume then
            old.volume=p.volume
            local pc=M.signal(g)
            if pc then mechanics.route(pc) end
        end
        return false
    end
    nodes[p.key]=p
    return true
end

local function spawn(g)
    local panel=entities.spawn("peka:panel",g.center)
    panel.rigidbody:set_selectable(false)
    panel.skeleton:set_interpolated(false)
    panel.transform:set_size({g.w,g.h,1})
    local u,v,n=g.u,g.v,g.normal
    -- Cull displays against a world-space box. The panel indicator reaches 0.531 blocks from the
    -- center.
    local size={}
    for i=1,3 do
        size[i]=math.abs(u[i])*g.w+math.abs(v[i])*g.h+math.abs(n[i])*1.07
    end
    panel.rigidbody:set_size(size)
    panel.transform:set_rot({u[1],u[2],u[3],0,v[1],v[2],v[3],0,n[1],n[2],n[3],0,0,0,0,1})
    -- A video wall fills its cell. An all-in-one has the frame built into its case.
    if not g.desktop then panel.skeleton:set_model(0,"peka_trim") end
    panel.skeleton:set_visible(panel.skeleton:index("picture"),false)
    return panel
end

local function exists(panel)
    return panel and entities.exists(panel:get_uid())
end

local function area(g,s)
    return Panels.area(g,s.width,s.height)
end

local function bind(g,s)
    if not exists(g.panel) then
        if not s or not vc.is_client() then return end
        g.panel=spawn(g)
    end
    local rig=g.panel.skeleton
    rig:set_visible(true)
    local i=rig:index("picture")
    if g.glass.led then
        local state=s and "lit" or g.off and "off" or "standby"
        rig:set_model(0,g.glass.led..state)
        if g.off then rig:set_visible(rig:index("readout"),false) end
        light(rig,g.cells[1])
        if s and not g.texture then mechanics.play(g.cells[1],"monitor") end
    end
    if s then
        local w,h=area(g,s)
        local y,z=g.glass.y,g.glass.z-.508
        rig:set_matrix(i,{w,0,0,0,0,h,0,0,0,0,1,0,0,y,z,1})
        rig:set_texture("$signal",s.name)
    end
    rig:set_visible(i,s~=nil)
    g.texture=s and s.name
end

-- The glass can unload separately from the block while Canvas keeps its frame.
function M.restore(pc)
    if not pc.hasMonitors then return end
    for index=0,1 do
        local s=pc.displays[index]
        if s then
            for _,g in ipairs(pc.monitors[index]) do
                local rig=exists(g.panel) and g.panel.skeleton
                if not rig or not rig:is_visible() or not rig:is_visible(rig:index("picture"))
                    or rig:get_texture("$signal")~=s.name then
                    bind(g,s)
                end
            end
        end
    end
end

local function release(pc,index)
    local s=pc.displays and pc.displays[index]
    if not s then return end
    s.canvas:unbind_texture()
    slots[s.slot]=nil
    pc.displays[index]=nil
end

local function allocate(pc,index,w,h)
    local slot=1
    while slots[slot] do slot=slot+1 end
    slots[slot]=true
    local name="peka_signal_"..slot
    local canvas=Canvas({w,h})
    canvas:create_texture(name)
    local s={canvas=canvas,name=name,width=w,height=h,slot=slot,updates=0}
    pc.displays[index]=s
    return s
end

-- The output and the player's open monitor share one texture.
local function refresh(pc,index,rebind)
    local list=pc.monitors[index]
    local s=pc.displays[index]
    local frame,seq,w,h=pc:output(index)
    if #list==0 or not frame then
        if s then release(pc,index) rebind=true end
        s=nil
    elseif vc.is_client() then
        if not s or s.width~=w or s.height~=h then
            if s then release(pc,index) end
            s=allocate(pc,index,w,h)
            rebind=true
        end
        if s.seq~=seq or s.frame~=frame then
            s.canvas:set_data(Bytearray(frame))
            s.canvas:update()
            s.updates=s.updates+1
            s.frame,s.seq=frame,seq
        end
    end
    if rebind then
        for _,g in ipairs(list) do bind(g,s) end
    end
end

-- A distant machine keeps running. Restore its last frame on return even if the program went to
-- sleep and never draws again.
local function near(pc,x,y,z)
    for i=0,1 do
        for _,g in ipairs(pc.monitors[i]) do
            local c=g.center
            local radius=16+math.max(g.w,g.h)/2
            if (c[1]-x)^2+(c[2]-y)^2+(c[3]-z)^2<radius*radius then return true end
        end
    end
    return false
end

function M.proximity(queue,entries,now)
    if not hud or now<nextCheck then return end
    nextCheck=now+.15
    local x,y,z=player.get_pos(hud.get_player())
    if not x then return end
    for _,id in ipairs(queue) do
        local pc=entries[id]
        local visible=pc.hasMonitors and near(pc,x,y,z)
        if visible~=pc.nearScreen then pc.refreshScreen=visible end
        if visible then M.restore(pc) end
        pc.nearScreen=visible
    end
end

function M.render(pc)
    if not pc.hasMonitors then return end
    refresh(pc,0)
    refresh(pc,1)
end

local function lamp(p,on)
    if multiplayer.client then return end
    if p.kind~="speakers" then return end
    local variant=on and (p.muted and 2 or 1) or 0
    if block.get(p.x,p.y,p.z)==block.index("peka:speakers")
        and block.get_variant(p.x,p.y,p.z)~=variant then
        block.set_variant(p.x,p.y,p.z,variant)
    end
end

function M.connect(pc)
    local focused=pc.focusPanel and pc.focusPanel.id
    pc.focusPanel=nil
    local lists={[0]={},[1]={}}
    pc.monitors=lists
    pc.hasMonitors,pc.nearScreen,pc.refreshScreen=false,false,false
    nextCheck=0
    pc.speakers=speakers[pc.box.key]
    if pc.speakers then
        for _,p in ipairs(pc.speakers) do lamp(p,pc.hardware.audio) end
    end
    for _,g in ipairs(groups) do
        if g.source and g.source.key==pc.box.key then
            if not g.off and g.output<pc.hardware.outputs then
                if focused==g.id then pc.focusPanel=g end
                local list=lists[g.output]
                list[#list+1]=g
                pc.hasMonitors=true
            else bind(g,nil) end
            if g.desktop and not speakers[pc.box.key] then
                pc.speakers=pc.speakers or {}
                pc.speakers[#pc.speakers+1]=g.cells[1]
            end
        end
    end
    mechanics.route(pc)
    if pc.focusOutput==1 and #lists[1]==0 then pc.focusOutput=0 end
    refresh(pc,0,true)
    refresh(pc,1,true)
end

function M.sync(x,y,z)
    if not next(dirty) and (not x or nodes[key(x,y,z)]) then return end
    local pending=dirty
    dirty={}
    if not contacts(nodes,pending,read,x,y,z) then return end
    sectors=nil
    local old={}
    for _,g in ipairs(groups) do old[g.id]=g end
    groups,byCell,speakers,buses=Panels.layout(nodes)
    for _,g in ipairs(groups) do
        g.glass=g.cells[1].glass
        if g.glass.tilt then
            -- Tilting the display leaves the block face normal horizontal.
            local c,s=math.cos(g.glass.tilt),math.sin(g.glass.tilt)
            local up=g.v
            g.face,g.normal,g.v=g.normal,{},{}
            for i=1,3 do
                g.v[i],g.normal[i]=c*up[i]+s*g.face[i],c*g.face[i]-s*up[i]
            end
        end
    end
    for _,p in pairs(nodes) do
        if p.kind=="speakers" then
            local source=byCell[p.key].source
            if not source or not computers[source.key] then lamp(p,false) end
        end
    end
    if vc.is_client() then
        for _,g in ipairs(groups) do
            local previous=old[g.id]
            old[g.id]=nil
            if previous and exists(previous.panel) then
                g.panel,g.texture=previous.panel,previous.texture
            else g.panel=spawn(g) end
            if not g.source or not computers[g.source.key] then bind(g,nil) end
        end
        for _,g in pairs(old) do if exists(g.panel) then g.panel:despawn() end end
    end
    for _,pc in pairs(computers) do M.connect(pc) end
end

function M.attach(pc)
    local p=pc.box
    if not p.hand then M.sync(p.x,p.y,p.z) end
    pc.displays={}
    computers[p.key]=pc
    M.connect(pc)
end

function M.detach(pc)
    if not pc or not pc.monitors then return end
    computers[pc.box.key]=nil
    if pc.speakers then
        for _,p in ipairs(pc.speakers) do lamp(p,false) end
        pc.speakers=nil
    end
    for i=0,1 do
        for _,g in ipairs(pc.monitors[i]) do bind(g,nil) end
        release(pc,i)
    end
    pc.monitors,pc.hasMonitors,pc.nearScreen,pc.refreshScreen=nil,nil,nil,nil
end

function M.at(x,y,z)
    M.sync(x,y,z)
    return byCell[key(x,y,z)]
end

function M.wiring(x,y,z)
    M.sync(x,y,z)
    return nodes,byCell,buses
end

-- Share the index across players and rebuild it on layout changes.
function M.nearby(x,z,radius,visit)
    if not sectors then
        sectors={}
        for _,p in pairs(nodes) do
            if p.kind~="cable" then
                local k=key(math.floor(p.x/32),0,math.floor(p.z/32))
                local list=sectors[k] or {}
                list[#list+1]=p
                sectors[k]=list
            end
        end
    end
    for i=math.floor((x-radius)/32),math.floor((x+radius)/32) do
        for j=math.floor((z-radius)/32),math.floor((z+radius)/32) do
            local list=sectors[key(i,0,j)]
            if list then
                for _,p in ipairs(list) do visit(p,byCell[p.key]) end
            end
        end
    end
end

-- Cast to the real surface. The block hitbox may include the bezel or a stand.
function M.projectFace(g,hit,ray,z)
    local face=g.face or g.normal
    local depth,slope=0,0
    for i=1,3 do
        if hit.normal[i]~=face[i] then return end
        depth=depth+(hit.endpoint[i]-g.center[i])*g.normal[i]
        slope=slope+ray[i]*g.normal[i]
    end
    if slope>=-1e-6 then return end
    local distance=(z-depth)/slope
    local dx,dy=0,0
    for i=1,3 do
        local delta=hit.endpoint[i]+distance*ray[i]-g.center[i]
        dx,dy=dx+delta*g.u[i],dy+delta*g.v[i]
    end
    return dx,dy
end

function M.glassPoint(hit,ray)
    if not hit then return end
    local p=hit.iendpoint
    local g=M.at(p[1],p[2],p[3])
    if not g or g.off or not g.glass then return end
    local dx,dy=M.projectFace(g,hit,ray,g.glass.z)
    if not dx then return end
    dy=dy-g.glass.y
    if math.abs(dx)<=g.w*g.glass.w/2 and math.abs(dy)<=g.h*g.glass.h/2 then return g,dx,dy end
end

-- Cast on clicks and motion requests, accounting for camera angle, bezel and letterboxing.
function M.pixel(pc)
    local camera=cameras.get(player.get_camera(hud.get_player()))
    if not camera or not camera:is_perspective() then return end
    local size,mouse=gui.get_viewport(),input.get_mouse_pos()
    local k=math.tan(math.rad(camera:get_fov()*camera:get_zoom())/2)/size[2]
    local a,b=(mouse[1]*2-size[1])*k,(size[2]-mouse[2]*2)*k
    local f,u,v=camera:get_front(),camera:get_right(),camera:get_up()
    local len=math.sqrt(1+a*a+b*b)
    local ray={}
    for i=1,3 do ray[i]=(f[i]+u[i]*a+v[i]*b)/len end
    local g,dx,dy=M.glassPoint(block.raycast(camera:get_pos(),ray,64),ray)
    if not g or not g.texture or not g.source or g.source.key~=pc.box.key then return end
    local s=pc.displays[g.output]
    local x,y=Panels.pixel(g,s.width,s.height,dx,dy)
    if x then return g.output,x,y end
end

function M.signal(g)
    if g and g.source then return computers[g.source.key] end
end

local function dual(p)
    local pc=computers[p.key]
    if pc and not multiplayer.client then return pc.hardware.outputs>1 end
    -- A remote display reserves two streams even on a single-output machine.
    local box=chassis.get(p.x,p.y,p.z)
    if not box and pc then return pc.outputs and pc.outputs[1]~=nil end
    local card=box and chassis.hardware.parts[box.parts[5]]
    return card and card[1]=="video" and card[3]>1
end

function M.assign(x,y,z,pin,output,allowed)
    local g=M.at(x,y,z)
    if not g or g.builtin or (output~=0 and output~=1) then return false end
    local source=pin and g.sources[pin]
    if pin and (not source or allowed and not allowed(source)) then return false end
    if g.kind=="speakers" or not pin then output=0 end
    if output==1 and not dual(source) then return false end
    if allowed then
        for _,cell in ipairs(g.cells) do
            if not allowed(cell) then return false end
        end
    end
    for _,cell in ipairs(g.cells) do
        local a,b,c=cell.x,cell.y,cell.z
        block.set_field(a,b,c,"src_x",source and source.x or 0)
        block.set_field(a,b,c,"src_z",source and source.z or 0)
        block.set_field(a,b,c,"src_y",source and source.y+1 or 0)
        if g.kind~="speakers" then block.set_field(a,b,c,"output",output) end
        M.mark(a,b,c)
    end
    M.sync()
    return true
end

function M.dual(p)
    return dual(p) or false
end

-- Store attenuation so newly placed displays start at full brightness and volume.
function M.adjust(g,control,value)
    if not g or not g.desktop or g.builtin then return false end
    local p=g.cells[1]
    if control=="power" then
        if value~=0 and value~=1 then return false end
        block.set_field(p.x,p.y,p.z,"off",1-value)
    elseif g.off then
        return false
    elseif control=="output" and (value==0 or value==1) then
        if value==1 and g.source and not dual(g.source) then return false end
        block.set_field(p.x,p.y,p.z,"output",value)
    elseif control=="brightness" and value>=20 and value<=100 then
        block.set_field(p.x,p.y,p.z,"dim",100-value)
    elseif control=="volume" and value>=0 and value<=100 then
        block.set_field(p.x,p.y,p.z,"quiet",100-value)
    else
        return false
    end
    M.mark(p.x,p.y,p.z)
    M.sync()
    return true
end

function M.switch(g)
    if g.builtin or g.kind or g.off then return false end
    if g.desktop then return M.adjust(g,"output",1-g.output) end
    -- A card swap can leave a stale binding to output 2.
    if g.output==0 and g.source and not dual(g.source) then return false end
    for _,cell in ipairs(g.cells) do
        block.set_field(cell.x,cell.y,cell.z,"output",1-g.output)
        M.mark(cell.x,cell.y,cell.z)
    end
    M.sync()
    return true
end

function M.primary(box,output)
    M.sync(box.x,box.y,box.z)
    return Panels.primary(groups,box.key,output,dual)
end

-- The keyboard must touch the front of this display.
function M.target(x,y,z)
    M.sync(x,y,z)
    local g=byCell[key(x,y,z)]
    if not g or not g.builtin then g=Panels.facing(byCell,x,y,z) end
    if not g or (g.output==1 and not dual(g.source)) then return end
    local point={}
    for i=1,3 do
        point[i]=g.center[i]+g.glass.y*g.v[i]+g.glass.z*g.normal[i]
    end
    return g,point
end

-- After manual camera adjustment, draw the cursor on the mirror the player chose.
function M.focus(pc,camera)
    local hit=block.raycast(camera:get_pos(),camera:get_front(),64)
    local p=hit and hit.iendpoint
    local g=p and M.at(p[1],p[2],p[3])
    if g and g.texture and g.source and g.source.key==pc.box.key then
        pc.focusOutput,pc.focusPanel=g.output,g
    else
        pc.focusPanel=pc.monitors[pc.focusOutput or 0][1]
    end
end

-- Map guest pixels back onto the glass.
function M.project(pc,index,x,y)
    local s=pc.displays and pc.displays[index]
    local list=pc.monitors and pc.monitors[index]
    if not s or not list then return end
    local g=pc.focusPanel or list[1]
    if not g or g.output~=index or not g.texture then return end
    local camera=cameras.get(player.get_camera(hud.get_player()))
    if not camera or not camera:is_perspective() then return end
    local w,h=area(g,s)
    local u=((x+.5)/s.width-.5)*g.w*w
    local v=(.5-(y+.5)/s.height)*g.h*h+g.glass.y
    local z=g.glass.z
    local eye=camera:get_pos()
    local front,right,up=camera:get_front(),camera:get_right(),camera:get_up()
    local depth,a,b,side=0,0,0,0
    for i=1,3 do
        local d=g.center[i]+u*g.u[i]+v*g.v[i]+z*g.normal[i]-eye[i]
        depth,a,b=depth+d*front[i],a+d*right[i],b+d*up[i]
        side=side+d*g.normal[i]
    end
    if depth<.04 or side>=0 then return end
    local size=gui.get_viewport()
    local k=size[2]/(2*depth*math.tan(math.rad(camera:get_fov()*camera:get_zoom())/2))
    return size[1]*.5+a*k,size[2]*.5-b*k,k*g.h*h/s.height
end

function M.mute(x,y,z)
    block.set_field(x,y,z,"muted",nodes[key(x,y,z)].muted and 0 or 1)
    M.mark(x,y,z)
    M.sync()
end

function M.interact(x,y,z)
    if multiplayer.server or not hud then return false end
    local g=M.at(x,y,z)
    if not g or g.off then return false end
    local modifier=input.is_pressed("key:left-ctrl") or input.is_pressed("key:right-ctrl")
        or input.is_pressed("key:left-shift") or input.is_pressed("key:right-shift")
    if multiplayer.client then
        if not g.kind and not g.desktop and not modifier then return false end
        return multiplayer.client:interact(x,y,z,modifier and "switch" or "monitor")
    end
    if g.kind=="speakers" then
        M.mute(x,y,z)
        return true
    end
    if not g.kind and modifier then return M.switch(g) end
    if not g.kind and not g.desktop then return false end
    local p=g.source
    if not p or (g.output==1 and not dual(p)) then return false end
    local mode=1
    if g.kind=="keyboard" then
        g=M.target(x,y,z) or M.primary(p,g.pin and g.output)
        if not g then return false end
        if modifier then
            local cell=g.cells[1]
            x,y,z=cell.x,cell.y,cell.z
        else mode=2 end
    end
    if mode~=2 then mode=g.glass.mode end
    hud.show_overlay("peka:display",false,{p.x,p.y,p.z,g.output,x,y,z,mode})
    return true
end

function M.reset()
    for _,pc in pairs(computers) do M.detach(pc) end
    for _,g in ipairs(groups) do
        if exists(g.panel) then g.panel:despawn() end
    end
    nodes,dirty,computers,groups,byCell,slots={},{},{},{},{},{}
    sectors=nil
    speakers,buses={},{}
    nextCheck=0
end

return M

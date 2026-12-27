-- Одна схема соединений для дисплеев, внешнего ввода и звука
local Panels=require("voxelcore.peka.modules.panels")
local contacts=require("peka:contacts")
local mechanics=require("peka:mechanics")
local M={}
local nodes,dirty,computers,groups,byCell,slots={},{},{},{},{},{}
local speakers={}
local nextCheck=0
local sectors
local chassis=require("peka:chassis")
local hinge=require("peka:hinge")
local multiplayer=require("peka:multiplayer")
-- Одни границы для рисунка, попадания луча, камеры и курсора
local dm={w=51/64,h=32/64,y=5.5/64,z=27.15/64,led="peka_dm_",mode=1}
local lm={w=61/64,h=38.125/64,y=5.75/64,z=15.1/64,led="peka_lm_",mode=4}
local wall={w=.95,h=.93,y=0,z=.508,mode=1}
local key=Panels.key

function M.mark(x,y,z)
    local k=key(x,y,z)
    if not dirty[k] then dirty[k]={key=k,x=x,y=y,z=z} end
end

-- on_placed может прийти до изменения блока. Читаем итоговое состояние на следующем тике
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
        p.output=block.get_field(x,y,z,"output")==1 and 1 or 0
    elseif id==block.index("peka:d_link") then
        p.kind="cable"
    elseif id==block.index("peka:keyboard") or id==block.index("peka:keyboard_t") then
        p.kind="keyboard"
    elseif id==block.index("peka:speakers") then
        p.kind="speakers"
        p.muted=block.get_field(x,y,z,"muted")==1
    end
    if p.glass then
        p.orientation=block.get_rotation(x,y,z)
        p.u,p.v,p.normal={block.get_X(x,y,z)},{block.get_Y(x,y,z)},{block.get_Z(x,y,z)}
    end
    if multiplayer.client then multiplayer.client:fields(p) end
    local old=nodes[p.key]
    if not p.kind then nodes[p.key]=nil return old~=nil end
    if old and old.glass==p.glass and old.kind==p.kind and old.output==p.output and old.orientation==p.orientation and old.muted==p.muted then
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
    -- Отсечение всех экранов использует хитбокс в мировых осях.
    -- Индикатор настенной панели выступает на 0,531 блока от центра
    local size={}
    for i=1,3 do
        size[i]=math.abs(u[i])*g.w+math.abs(v[i])*g.h+math.abs(n[i])*1.07
    end
    panel.rigidbody:set_size(size)
    panel.transform:set_rot({u[1],u[2],u[3],0,v[1],v[2],v[3],0,n[1],n[2],n[3],0,0,0,0,1})
    -- Рамка видеостены занимает всю ячейку. У моноблока она часть корпуса.
    if not g.desktop then panel.skeleton:set_model(0,"peka_trim") end
    panel.skeleton:set_visible(panel.skeleton:index("picture"),false)
    return panel
end

local function exists(panel)
    return panel and entities.exists(panel:get_uid())
end

local function area(g,s)
    local w,h=g.glass.w,g.glass.h
    local ratio=s.width/s.height*g.h/g.w
    if w>h*ratio then w=h*ratio else h=w/ratio end
    return w,h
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
        rig:set_model(0,g.glass.led..(s and "lit" or "off"))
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

-- Стекло может выгрузиться отдельно от блока. Кадр при этом остаётся в Canvas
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

-- Одну текстуру разделяют весь выход и открытый монитор игрока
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

-- Вдалеке ПК продолжает вычисления. При возвращении публикуем последний кадр,
-- даже если программа спит и больше не вызовет вывод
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
            if g.output<pc.hardware.outputs then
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
    for _,p in pairs(nodes) do
        if p.kind=="cable" and not multiplayer.client then
            local shape,rotation=Panels.cable(nodes,p)
            if block.get_variant(p.x,p.y,p.z)~=shape then block.set_variant(p.x,p.y,p.z,shape) end
            if block.get_rotation(p.x,p.y,p.z)~=rotation then block.set_rotation(p.x,p.y,p.z,rotation) end
        end
    end
    local old={}
    for _,g in ipairs(groups) do old[g.id]=g end
    groups,byCell,speakers=Panels.layout(nodes)
    for _,g in ipairs(groups) do
        g.glass=g.cells[1].glass
        if g.glass.tilt then
            -- Нормаль грани блока остаётся горизонтальной при наклоне матрицы.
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

-- Общий индекс для всех игроков. Перестраиваем только при смене схемы,
-- в выборку не включаем провода и клавиатуры без собственных полей.
function M.nearby(x,z,radius,visit)
    if not sectors then
        sectors={}
        for _,p in pairs(nodes) do
            if p.glass or p.kind=="computer" or p.kind=="speakers" then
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
                for _,p in ipairs(list) do visit(p) end
            end
        end
    end
end

-- Общая точка на стекле для прицела игрока и курсора гостевой ОС.
function M.glassPoint(hit,ray)
    if not hit then return end
    local p=hit.iendpoint
    local g=M.at(p[1],p[2],p[3])
    if not g or not g.glass then return end
    -- Граница выбора корпуса выступает перед стеклом. Продлеваем луч
    -- до плоскости изображения, иначе у боковых краёв появится параллакс
    local face=g.face or g.normal
    local depth,slope=0,0
    for i=1,3 do
        if hit.normal[i]~=face[i] then return end
        depth=depth+(hit.endpoint[i]-g.center[i])*g.normal[i]
        slope=slope+ray[i]*g.normal[i]
    end
    if slope>=-1e-6 then return end
    local distance=(g.glass.z-depth)/slope
    local dx,dy=0,0
    for i=1,3 do
        local delta=hit.endpoint[i]+distance*ray[i]-g.center[i]
        dx,dy=dx+delta*g.u[i],dy+delta*g.v[i]
    end
    dy=dy-g.glass.y
    if math.abs(dx)<=g.w*g.glass.w/2 and math.abs(dy)<=g.h*g.glass.h/2 then return g,dx,dy end
end

-- Луч нужен при нажатии и по запросу движений. Учитываем угол камеры, рамку и поля изображения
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
    local w,h=area(g,s)
    local x=math.floor((0.5+dx/(g.w*w))*s.width)
    local y=math.floor((0.5-dy/(g.h*h))*s.height)
    if x>=0 and x<s.width and y>=0 and y<s.height then return g.output,x,y end
end

local function dual(p)
    local pc=computers[p.key]
    if pc then return pc.hardware.outputs>1 end
    local box=chassis.get(p.x,p.y,p.z)
    local card=box and chassis.hardware.parts[box.parts[5]]
    return card and card[1]=="video" and card[3]>1
end

function M.switch(g)
    if g.builtin then return false end
    -- Старая привязка к выходу 2 может остаться после замены карты
    if g.output==0 and g.source and not dual(g.source) then return false end
    for _,cell in ipairs(g.cells) do
        block.set_field(cell.x,cell.y,cell.z,"output",1-g.output)
        M.mark(cell.x,cell.y,cell.z)
    end
    M.sync()
    return true
end

-- Детерминированный выбор при нескольких зеркалах. Настольный экран ближе
-- к клавиатуре по назначению, на втором выходе тоже можно работать
function M.primary(box)
    M.sync(box.x,box.y,box.z)
    local best
    for _,g in ipairs(groups) do
        if g.source and g.source.key==box.key and (g.output==0 or dual(g.source)) then
            if g.builtin then return g end
            if not best or g.output<best.output or (g.output==best.output and g.desktop and not best.desktop) then
                best=g
            end
        end
    end
    return best
end

-- Клавиатура должна стоять вплотную к лицевой стороне конкретного экрана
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

-- После ручной настройки вида курсор нужен на выбранном игроком зеркале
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

-- Обратное преобразование для указателя на стекле. Позиция задаётся в пикселях гостя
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
    if not g then return false end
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
        g=M.primary(p)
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
    speakers={}
    nextCheck=0
end

return M

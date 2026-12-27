-- Координаты органов управления в той же сетке 64x64, что и у модели корпуса
local chassis=require("peka:chassis")
local hardware=chassis.hardware
local terminal=require("peka:terminal")
local controls=require("peka:controls")
local mechanics=require("peka:mechanics")
local front={}
local interior=require("peka:interior")
local usb=require("peka:usb")
local devices=require("peka:usb_api")
local floppy=require("peka:floppy")
local hinge=require("peka:hinge")
local monitors=require("peka:monitors")
local held,motion

local function inside(r,x,y)
    return x>=r[1] and x<=r[2] and y>=r[3] and y<=r[4]
end

local function drive(box,x,y)
    local d=box.layout.drive
    if not hardware.floppy(box.parts[hardware.bay]) or math.abs(x-d.x)>d.width/2 then return end
    if y and (y<d.y-5.5 or y>d.y+3.5) then return end
    if not box.parts.medium and (not y or y<=d.y-1.5) and math.abs(x-d.x-d.width*25/72)<=3.5 then return "eject" end
    return "drive"
end

-- Сверху доступны те же гнёзда по меткам вдоль клавиатуры.
local function deck(box,x,z,insert)
    local panel=box.layout
    if inside(panel.power,x,z) then return "power" end
    if inside(panel.reset,x,z) then return "reset" end
    if x<=11.5 then
        for port,center in ipairs(panel.usb) do
            if math.abs(z-center)<=4.5 then return "usb",port end
        end
    end
    if x>=52.5 then
        local action=drive(box,64-z)
        if action then return action end
    end
    if insert then return "usb",usb.free(box) end
    return "keyboard"
end

local function target(box,pid,insert)
    local camera=cameras.get(player.get_camera(pid))
    if not camera or not camera:is_perspective() then return end
    local ray=camera:get_front()
    local hit=block.raycast(camera:get_pos(),ray,12)
    if not hit then return end
    local p=hit.iendpoint
    if p[1]~=box.x or p[2]~=box.y or p[3]~=box.z then return end
    local n,u={block.get_Z(box.x,box.y,box.z)},{block.get_X(box.x,box.y,box.z)}
    local face,side,a,b,z=0,0,32,(hit.endpoint[2]-box.y)*64,32
    for i=1,3 do
        face=face+n[i]*hit.normal[i]
        side=side+u[i]*hit.normal[i]
        local d=(hit.endpoint[i]-p[i]-.5)*64
        a,z=a+d*u[i],z+d*n[i]
    end
    if box.layout.portable then
        if b>9.76 then
            if face==1 and monitors.glassPoint(hit,ray) then return "screen" end
            return "lid"
        end
        if hit.normal[2]==1 then return deck(box,a,z,insert) end
        if side==-1 then
            local port=usb.target(box,z,b,ray,n,{-u[1],0,-u[3]},insert,64-a)
            if port or insert then return "usb",port end
        elseif side==1 then
            return drive(box,64-z,b)
        elseif insert and face==1 then
            return "usb",usb.free(box)
        end
        return
    end
    if side==-1 then return "cover" end
    if face~=1 then return end
    if box.layout.glass and monitors.glassPoint(hit,ray) then return "screen" end
    local port=usb.target(box,a,b,ray,u,n,insert)
    if port or insert then return "usb",port end
    local panel=box.layout
    local action=drive(box,a,b)
    if action then return action end
    if inside(panel.power,a,b) then return "power" end
    if inside(panel.reset,a,b) then return "reset" end
end

local function remote(box,action)
    return require("peka:multiplayer").client:interact(box.x,box.y,box.z,action)
end

function front.clear()
    if motion then motion.move(0) end
    held,motion=nil,nil
end

-- При удержании ПКМ повторное событие не должно выключить ПК или забрать закрывшийся ноутбук.
function front.latch()
    if input.is_pressed("mouse:right") then held=true end
end

function front.busy()
    return held~=nil
end

function front.press(box,pid,choice)
    local insert=choice and devices.accepts(choice.id)
    if choice and not insert and not box.layout.glass then return end
    local action,port=target(box,pid,insert)
    -- Клик по экрану не должен менять носитель, оставшийся в руке.
    if action=="screen" then
        front.latch()
        monitors.interact(box.x,box.y,box.z)
        return true
    end
    if action=="lid" or action=="keyboard" then
        front.latch()
        if action=="keyboard" and choice and hardware.media[choice.part] then return end
        if choice then return true end
        if action=="lid" then
            local _,reason=require("peka:notebook").toggle(box)
            if reason then gui.alert(reason) end
        else
            hud.show_overlay("peka:display",false,{box.x,box.y,box.z,0,box.x,box.y,box.z,2})
        end
        return true
    end
    if choice and not insert then return end
    if action=="usb" then
        front.latch()
        if box.remote then return port and remote(box,"usb"..port) or true end
        terminal.flash(box,pid,port,insert)
        return true
    end
    if insert then return end
    if not action then return end
    front.latch()
    if box.remote and (action=="cover" or action=="drive") then return remote(box,action) end
    if action=="cover" then return chassis.cover(box,not box.open) end
    if action=="eject" then
        interior.emptyDrive(box,mechanics.play)
        return true
    end
    if action=="drive" then
        if box.parts.medium then return terminal.exchange(box,pid,hardware.bay) end
        return
    end
    if motion then motion.move(0) end
    motion={move=interior.press(box,action),start=time.precise_time()}
    local powered=terminal.powered(box)
    -- При холодном запуске щелчок уже есть в записи включения
    if action=="reset" then
        mechanics.play(box,"socket",1.24,.92)
    elseif powered or box.remote or terminal.asleep(box) or not terminal.plan(box) then
        mechanics.play(box,"monitor",.88,1.1)
    end
    if held and powered then
        held={box=box,pid=pid,action=action,start=time.precise_time()}
        return true
    end
    if box.remote then return action=="reset" or remote(box,action) end
    return terminal.button(box,action,false)
end

function front.tick()
    hinge.tick()
    usb.tick()
    floppy.tick()
    local h=held
    if not h and not motion then return end
    local down=input.is_pressed("mouse:right")
    if motion then
        local now=time.precise_time()
        if not down then motion.release=motion.release or math.max(now,motion.start+.09) end
        local depth=math.min(1,(now-motion.start)/.04)
        if motion.release then depth=math.min(depth,1-(now-motion.release)/.075) end
        if depth~=motion.depth then
            motion.move(math.max(0,depth))
            motion.depth=depth
        end
        if depth<=0 and motion.release and now>=motion.release then motion=nil end
    end
    if not h then return end
    if not down then held=nil end
    if h==true then return end
    local box,pid=h.box,h.pid
    if hud.get_player()~=pid or controls.interrupted() or hud.is_inventory_open()
        or not chassis.valid(box)
        or not terminal.powered(box) or target(box,pid)~=h.action then
        held=down or nil
        return
    end
    local long=time.precise_time()-h.start>=(h.action=="power" and 1 or .65)
    if long or not down then
        held=down or nil
        if box.remote then
            if h.action=="power" then remote(box,long and "force" or "power")
            elseif long then remote(box,"reset") end
        else terminal.button(box,h.action,long) end
    end
end

return front

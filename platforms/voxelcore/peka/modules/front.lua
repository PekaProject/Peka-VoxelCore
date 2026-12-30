-- Controls use the same 64x64 grid as the case model.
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
local mount=require("peka:mount")
local inspect=require("peka:inspect")
local held,motion,rightDown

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

-- The markings along the keyboard expose the same sockets from above.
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

local function target(box,pid,insert,choice)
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
    local rear=box.layout.rear
    if rear and face==-1 or not rear and side==-1 then
        if box.open then
            local x1,z1=rear and z or a,rear and 64-a or z
            if b>6 and b<60 and z1>5 and z1<56 then
                local slot=mount.pick(box,x1,b,z1,ray,choice and choice.part)
                if slot then return "part",slot end
            end
        end
        return "cover"
    end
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
    inspect.close()
    interior.preview()
    if motion then motion.move(0) end
    held,motion,rightDown=nil,nil,nil
end

-- Repeated clicks must preserve the power button timer.
function front.latch()
    if not held and input.is_pressed("mouse:right") then held=true end
end

function front.busy()
    return held~=nil or inspect.active()
end

local function shift()
    return input.is_pressed("key:left-shift") or input.is_pressed("key:right-shift")
end

local function pickup(box,pid)
    front.latch()
    if box.remote then return remote(box,"pickup") end
    require("peka:carry").take(box,pid)
    return true
end

function front.press(box,pid,choice)
    if not choice and not box.layout.portable and shift() then return pickup(box,pid) end
    if inspect.open(box,pid) then
        front.latch()
        return true
    end
    local insert=choice and devices.accepts(choice.id)
    local action,port=target(box,pid,insert,choice)
    if action=="part" then
        front.latch()
        if box.remote then return remote(box,"slot"..port) end
        terminal.exchange(box,pid,port,choice)
        return true
    end
    if action=="cover" and choice and hardware.parts[choice.part] then
        front.latch()
        if not box.open then
            if box.remote then return remote(box,"cover") end
            return chassis.cover(box,true)
        end
        return true
    end
    -- A screen click must leave held media alone.
    if action=="screen" then
        inspect.close()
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
            if reason then gui.alert(require("peka:text")(reason)) end
        else
            hud.show_overlay("peka:display",false,{box.x,box.y,box.z,0,box.x,box.y,box.z,2})
        end
        return true
    end
    if choice and hardware.parts[choice.part] then
        -- Missing the socket must not put a disk or a DIMM in a different one.
        front.latch()
        return true
    end
    if choice and not insert then
        if inspect.active() and hardware.media[choice.part] and (action=="drive" or action=="eject") then
            if box.remote then return remote(box,"use") end
            return terminal.install(box,pid,choice)
        end
        return
    end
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
    -- The cold boot recording already includes the click.
    if action=="reset" then
        mechanics.play(box,"socket",1.24,.92)
    elseif powered or box.remote or terminal.asleep(box) or not terminal.plan(box) then
        mechanics.play(box,"monitor",.88,1.1)
    end
    if action=="reset" then
        if powered then
            if box.remote then remote(box,"reset") else terminal.resetKey(box,pid,true) end
            held={box=box,pid=pid,action=action,start=time.precise_time()}
        end
        return true
    end
    if held then
        held={box=box,pid=pid,action=action,start=time.precise_time(),starting=not powered}
        if powered then return true end
    end
    if box.remote then return remote(box,action) end
    terminal.button(box,action,false)
    return true
end

local function aim()
    local box=inspect.tick()
    local down=input.is_pressed("mouse:right")
    local click=down and not rightDown and not held
    rightDown=down
    local pid=hud.get_player()
    if not pid or hud.is_inventory_open() or controls.interrupted() then return interior.preview() end
    local x,y,z
    if not box then
        x,y,z=player.get_selected_block(pid)
        if not x then return interior.preview() end
        if click and shift() then
            local bag,slot=player.get_inventory(pid)
            local id=inventory.get(bag,slot)
            if id~=0 and chassis.caseBlock(id) then
                local cam=cameras.get(player.get_camera(pid))
                local hit=block.raycast(cam:get_pos(),cam:get_front(),12)
                if hit and hit.iendpoint[1]==x and hit.iendpoint[2]==y and hit.iendpoint[3]==z then
                    require("peka:carry").request(pid,x,y,z,hit.normal,true)
                end
                return interior.preview()
            end
        end
        if not chassis.style(block.get(x,y,z)) then return interior.preview() end
    end
    local bag,slot=player.get_inventory(pid)
    local choice=chassis.choice(bag,slot)
    -- Crouching bypasses the engine's on_interact callback.
    if not box and click and not choice and shift() then
        local selected=chassis.get(x,y,z)
        if selected and not selected.layout.portable then pickup(selected,pid) end
    elseif box then
        if click then
            front.latch()
            front.press(box,pid,choice)
            return interior.preview()
        end
    elseif choice and hardware.parts[choice.part] then
        box=chassis.get(x,y,z)
    end
    if box and box.open and choice and hardware.parts[choice.part] then
        local action,index=target(box,pid,false,choice)
        if action=="part" then return interior.preview(box,index,choice.part) end
    end
    interior.preview()
end

function front.tick()
    aim()
    interior.tick()
    hinge.tick()
    usb.tick()
    floppy.tick()
    local h=held
    if not h and not motion then return end
    local down=input.is_pressed("mouse:right")
    local interrupted=controls.interrupted() or hud.is_inventory_open()
    if motion then
        local now=time.precise_time()
        if interrupted or not down then motion.release=motion.release or math.max(now,motion.start+.09) end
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
    local now=time.precise_time()
    local cancelled=interrupted or hud.get_player()~=pid or not chassis.valid(box)
        or target(box,pid)~=h.action or not terminal.powered(box) and not (box.remote and h.starting)
    if cancelled and motion then motion.release=now end
    if h.action=="reset" then
        if not down or cancelled then
            held=down or nil
            if box.remote then remote(box,"resetUp") else terminal.resetKey(box,pid,false) end
        elseif box.remote and now-h.start>=.6 then
            remote(box,"reset")
            h.start=now
        end
        return
    end
    if cancelled then
        held=down or nil
        return
    end
    local long=now-h.start>=3
    if long or not down then
        held=down or nil
        if not long and h.starting then return end
        if box.remote then remote(box,long and "force" or "power")
        else terminal.button(box,"power",long) end
    end
end

return front

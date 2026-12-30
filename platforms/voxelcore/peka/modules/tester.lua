local monitors=require("peka:monitors")
local network=require("peka:ethernet")
local view=require("peka:cable_view")
local trace=require("voxelcore.peka.modules.trace")
local key=require("voxelcore.peka.modules.panels").key
local multiplayer=require("peka:multiplayer")
local controls=require("peka:controls")
local front=require("peka:front")
local screen=require("peka:tester_screen")
local tester={}
local selected,down,last,active,warning,untilTime
local output=0

local function message(id)
    warning=gui.str("t1 "..id,"peka")
    untilTime=time.precise_time()+1.1
end

local function click(x,y,z,pc,g)
    local shift=input.is_pressed("key:left-shift") or input.is_pressed("key:right-shift")
    front.latch()
    last,warning=nil,nil
    if pc then
        selected={x=x,y=y,z=z,key=pc.key,name=screen.name(pc)}
        output=0
    elseif g and not g.builtin then
        local source=not shift and selected or nil
        if not shift and not source then return message("choose") end
        if source and not g.sources[source.key] then return message("offline") end
        if source and g.kind~="speakers" and output==1 and not monitors.dual(source) then
            return message("output")
        end
        if multiplayer.client then
            multiplayer.client:assign(x,y,z,source,output)
        elseif not monitors.assign(x,y,z,source and source.key,output) then
            return message("offline")
        end
    elseif not x then
        if not shift then selected,output=nil,0
        elseif selected then
            if output==0 and not monitors.dual(selected) then return message("output") end
            output=1-output
        end
    end
end

local function read(pid,pressed)
    local cam=cameras.get(player.get_camera(pid))
    local x,y,z=player.get_selected_block(pid)
    local id=x and block.get(x,y,z)
    if not id or id<=0 or block.name(id):sub(1,5)~="peka:" then x=nil end
    local lane=x and (id==block.index("peka:router") and 2 or view.pick(x,y,z,cam) or 1)
    local k=x and key(x,y,z)
    local nodes,map,buses
    if x then
        if lane==2 then nodes,map=network.wiring(x,y,z)
        else nodes,map,buses=monitors.wiring(x,y,z) end
    end
    local p=nodes and nodes[k]
    if pressed then
        click(x,y,z,p and p.kind=="computer" and p,lane==1 and map[k])
        if lane==1 then nodes,map,buses=monitors.wiring(x,y,z) end
    end
    if warning and time.precise_time()>untilTime then warning,last=nil,nil end
    if not x and selected then
        nodes,map,buses=monitors.wiring()
        p=nodes[selected.key]
        if p and p.kind~="computer" then p=nil end
    end
    local version=view.revision()
    if last and last.cell==k and last.map==map and last.version==version then return end
    last={cell=k,map=map,version=version}
    local result
    if p then
        if lane==2 then result=trace.ethernet(nodes,map,p)
        else
            result=trace.link(nodes,map,buses,p,selected and selected.key,output)
            if result.source and result.output==1 and not monitors.dual(result.source) then result.error="head" end
        end
    end
    if result then view.light(result,cam:get_pos()) else view.unlight() end
    screen.update(x and result,selected,output,warning)
end

function tester.close(reset)
    if active then screen.close() view.unlight() end
    last,active,warning,down=nil,nil,nil,nil
    if reset then selected,output=nil,0 end
end

function tester.tick()
    local pid=hud.get_player()
    local bag,slot=player.get_inventory(pid)
    if inventory.get(bag,slot)~=item.index("peka:tester") or hud.is_inventory_open()
            or hud.hand_controller or controls.interrupted() then
        if active then tester.close() end
        return false
    end
    if not active then view.aim() end
    local now=input.is_pressed("mouse:right")
    local pressed=now and not down and not front.busy()
    active,down=true,now
    read(pid,pressed)
    screen.hold()
    return true
end

return tester

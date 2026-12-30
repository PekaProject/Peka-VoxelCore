local view = require("peka:cable_view")
local multiplayer = require("peka:multiplayer")
local path = require("voxelcore.peka.modules.cable_path")
local cable = {}
local names = {"peka:d_link","peka:net_cable","peka:cable_pair"}
local cutting

function cable.item(id)
    if id==item.index("peka:d_link.item") then return 1 end
    if id==item.index("peka:net_cable.item") then return 2 end
end

local function click(x,y,z,plug)
    if vc.is_client() then
        require("peka:mechanics").play({x=x,y=y,z=z},"socket",plug and 1.48 or 1.25,.48)
    end
end

local function rotation(normal)
    local id=block.index(names[1])
    for i=0,5 do
        local x,y,z=block.get_Y(id,i)
        if x==normal[1] and y==normal[2] and z==normal[3] then return i end
    end
end

local function supported(x,y,z,rot)
    local a,b,c=block.get_Y(block.index(names[1]),rot)
    if block.get(x-a,y-b,z-c)>0 then return true end
    for _,side in ipairs(path.sides) do
        local id=block.get(x+side[1],y+side[2],z+side[3])
        if id>0 and block.name(id):sub(1,5)=="peka:" then return true end
    end
end

function cable.place(x,y,z,pid,rot,expected)
    local bag,slot=player.get_inventory(pid)
    local id,count=inventory.get(bag,slot)
    local lane=cable.item(id)
    if not lane or id~=expected or count<1 or rot<0 or rot>5 then return end
    local prev=block.get(x,y,z)
    local kind=view.kind(prev)
    if kind then
        if kind==3 or kind==lane then return end
        lane=3
        rot=block.get_rotation(x,y,z)
    elseif prev~=0 or not supported(x,y,z,rot) then return end
    local new=block.index(names[lane])
    block.place(x,y,z,new,rot,pid)
    if block.get(x,y,z)~=new then return end
    if not player.is_infinite_items(pid) then inventory.set(bag,slot,id,count-1) end
    click(x,y,z,true)
    return true
end

function cable.remove(x,y,z,pid,lane)
    local kind=view.kind(block.get(x,y,z))
    if kind~=3 and kind~=lane then return end
    local replace=kind==3 and block.index(names[3-lane]) or 0
    block.place(x,y,z,replace,kind==3 and block.get_rotation(x,y,z) or 0,pid)
    if block.get(x,y,z)~=replace then return end
    if not player.is_infinite_items(pid) then
        local id=block.get_picking_item(block.index(names[lane]))
        local bag=player.get_inventory(pid)
        if inventory.add(bag,id,1)>0 then
            require("base:util").drop({x+.5,y+.35,z+.5},id,1)
        end
    end
    click(x,y,z,false)
    return true
end

function cable.attach(x,y,z,pid,normal)
    if not hud or multiplayer.server then return true end
    local front=require("peka:front")
    if front.busy() then return true end
    local bag,slot=player.get_inventory(pid)
    local held=inventory.get(bag,slot)
    local lane=cable.item(held)
    if not lane then return false end
    local id=block.get(x,y,z)
    local kind=view.kind(id)
    local rot=rotation(normal)
    if not rot then return true end
    if not kind or kind==lane or kind==3 then
        if kind then rot=block.get_rotation(x,y,z) end
        x,y,z=x+normal[1],y+normal[2],z+normal[3]
        if not kind and path.port(block.name(id):match("^peka:(.+)$"),lane==2)
            and normal[2]==0 and block.get(x,y-1,z)>0 then rot=4 end
    end
    front.latch()
    if multiplayer.client then
        return multiplayer.client:interact(x,y,z,"lay"..rot)
    end
    cable.place(x,y,z,pid,rot,held)
    return true
end

function cable.unplug(x,y,z,pid,hit)
    if not hud or multiplayer.server or pid~=hud.get_player() then return end
    local front=require("peka:front")
    if front.busy() then return true end
    if hit then
        if cutting or view.kind(block.get(x,y,z))~=3 then return end
    else
        local bag,slot=player.get_inventory(pid)
        if inventory.get(bag,slot)~=0 then return false end
    end
    local lane=view.pick(x,y,z,cameras.get(player.get_camera(pid)))
    if not lane then return true end
    if hit and input.is_pressed("mouse:left") then
        -- A held attack must not break the second wire on the next repeat.
        cutting=true
        input.set_enabled("player.destroy",false)
    else front.latch() end
    if multiplayer.client then
        return multiplayer.client:interact(x,y,z,"cut"..lane)
    end
    cable.remove(x,y,z,pid,lane)
    return true
end

function cable.tick(close,testing)
    if not close and not testing and not hud.is_inventory_open() and not hud.hand_controller then
        local pid=hud.get_player()
        local x,y,z=player.get_selected_block(pid)
        if x and view.kind(block.get(x,y,z))==3 then
            view.aim(x,y,z,cameras.get(player.get_camera(pid)))
        else view.aim() end
    else view.aim() end
    if cutting and (close or not input.is_pressed("mouse:left")) then
        cutting=nil
        input.set_enabled("player.destroy",true)
    end
end

return cable

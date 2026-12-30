-- Work in 64ths of a block, looking through the open side. On A14 the same
-- frame faces the rear and the board sits above the front drive.
local M = {}
local models = {d2_m1="board", d2_bay32="hd32", d2_bay128="hdd"}

function M.model(part)
    return "peka_" .. (models[part] or part:sub(4))
end

function M.axes(box)
    local x,y,z = box.x,box.y,box.z
    local u,_,v = block.get_X(x,y,z)
    local w,_,t = block.get_Z(x,y,z)
    if box.layout.rear then return w,t,-u,-v end
    return u,v,w,t
end

function M.orient(box,rig)
    local u,v,w,t = M.axes(box)
    rig:set_matrix(0,{u,0,v,0, 0,1,0,0, w,0,t,0, 0,0,0,1})
end

local function transform(box,slot,fdd)
    local z = slot==4 and 5.2 or 0
    local lift = slot==8 and not fdd and 14 or 0
    if box.layout.rear then
        if slot<=6 then return .78,13.2,1,z end
        if slot==8 then
            if fdd then return .84,-16.68,1.55,-48.55 end
            return 1,-10.65,1,-24
        end
    end
    return 1,lift,1,z
end

-- The ray enters the block at the cover. Compare depths at the actual sockets,
-- including the offset of the second DIMM, instead of dividing the cover into tiles.
local bounds = {
    {31,12,6,36,58,38},
    {18.7,34,9,32,49.5,24},
    {23.3,32,24.15,32,55.5,28.85},
    {23.3,32,24.15,32,55.5,28.85},
    {15.6,23.5,5,32,31.1,34},
    {15.6,14.5,5,32,21.5,34},
    {15.9,22.4,39.2,34,32.4,55.5},
    {15.3,35,37.9,34,46.6,55.75}
}

local function clip(p,d,lo,hi,first,last)
    if math.abs(d)<.00001 then
        if p>=lo and p<=hi then return first,last end
        return nil
    end
    local a,b=(lo-p)/d,(hi-p)/d
    if a>b then a,b=b,a end
    if a>last or b<first then return nil end
    return math.max(a,first),math.min(b,last)
end

local function hit(box,i,part,x,y,z,dy,dz)
    local fdd=part=="d2_fdd"
    local b=bounds[i==8 and not fdd and 7 or i]
    local sy,oy,sz,oz=transform(box,i,fdd)
    local a,t=clip(y,dy,b[2]*sy+oy,b[5]*sy+oy,math.max(b[1]-x,0),b[4]-x)
    if a then return (clip(z,dz,b[3]*sz+oz,b[6]*sz+oz,a,t)) end
end

function M.pick(box,x,y,z,ray,part)
    local ux,uz,wx,wz=M.axes(box)
    local dx=ray[1]*ux+ray[3]*uz
    if dx<=.001 then return end
    local dy,dz=ray[2]/dx,(ray[1]*wx+ray[3]*wz)/dx
    local nearest,slot=math.huge
    local chassis=require("peka:chassis")
    for i=1,#bounds do
        local installed=box.parts[i]
        if installed or (part and chassis.action(box,i,part)=="part") then
            local d=hit(box,i,installed or part,x,y,z,dy,dz)
            if d and d<nearest then
                nearest=d
                if installed and part or not installed and not part then slot=nil else slot=i end
            end
        end
    end
    return slot
end

function M.pose(box,slot,part,travel)
    local sy,y,sz,z=transform(box,slot,part=="d2_fdd")
    return {1,0,0,0, 0,sy,0,0, 0,0,sz,0, -(travel or 0)/64,(y+32*sy-32)/64,(z+32*sz-32)/64,1}
end

function M.rotor(box,rig,name,x,y,z,size,angle,travel)
    local scale=size/64
    local c,s=math.cos(angle)*scale,math.sin(angle)*scale
    local sy,dy=1,0
    if name=="cooler" then sy,dy=transform(box,2) end
    rig:set_matrix(rig:index(name),{scale,0,0,0, 0,sy*c,s,0, 0,-sy*s,c,0,
        (x-32-(travel or 0))/64,(y*sy+dy-32)/64,(z-32)/64,1})
end

return M

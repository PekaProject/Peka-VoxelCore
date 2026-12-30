local path = require("voxelcore.peka.modules.cable_path")
local key = require("voxelcore.peka.modules.panels").key
local multiplayer = require("peka:multiplayer")
local view = {}
local dirty,visible = {},{}
local marks={}
local revision=0
local prefix = {"peka_link_", "peka_lan_"}

local function remove(list)
    if list then
        for _,e in ipairs(list) do
            if entities.exists(e:get_uid()) then e:despawn() end
        end
    end
end

local function matrix(a,b,stretch,normal)
    local x,y,z=b[1]-a[1],b[2]-a[2],b[3]-a[3]
    local len=math.sqrt(x*x+y*y+z*z)
    x,y,z=x/len,y/len,z/len
    local nx,ny,nz=normal[1],normal[2],normal[3]
    if math.abs(x*nx+y*ny+z*nz)>.95 then
        nx,ny,nz=0,0,1
        if math.abs(z)>.95 then nx,nz=1,0 end
    end
    local u,v,w=y*nz-z*ny,z*nx-x*nz,x*ny-y*nx
    local k=math.sqrt(u*u+v*v+w*w)
    u,v,w=u/k,v/k,w/k
    local s=stretch and (len+.68)/64 or 1
    local pad=stretch and .34 or 0
    return {x*s,y*s,z*s,0, v*z-w*y,w*x-u*z,u*y-v*x,0, u,v,w,0,
        (a[1]-32-pad*x)/64,(a[2]-32-pad*y)/64,(a[3]-32-pad*z)/64,1}
end

local function draw(list,p,parts,lane,normal,tint)
    local rig=list.rig
    local used=list.used or 12
    for _,seg in ipairs(parts) do
        if used==12 then
            local e=entities.spawn("peka:lead",{p.x+.5,p.y+.5,p.z+.5})
            list[#list+1]=e
            e.rigidbody:set_selectable(false)
            e.rigidbody:set_size({2.95,2.95,2.95})
            rig=e.skeleton
            used=0
            rig:set_interpolated(false)
        end
        used=used+1
        local bone=rig:index("s"..used)
        if tint then
            local model=seg.name=="point" and "peka_test_point" or "peka_trace"
            rig:set_model(bone,model)
            rig:set_color(tint,bone)
        else
            rig:set_model(bone,prefix[lane]..seg.name)
        end
        rig:set_matrix(bone,matrix(seg.a,seg.b,seg.name=="run",seg.name=="plug" and path.sides[3] or normal))
    end
    if not tint then list.rig,list.used=rig,used end
end

function view.kind(id)
    if id==block.index("peka:d_link") then return 1 end
    if id==block.index("peka:net_cable") then return 2 end
    if id==block.index("peka:cable_pair") then return 3 end
end

function view.mark(x,y,z)
    local k=key(x,y,z)
    if not dirty[k] then dirty[k]={key=k,x=x,y=y,z=z} end
end

-- A block type and rotation determine its axes and socket for the whole world.
local frames={}
local function frame(x,y,z,id,socket)
    local rotations=frames[id]
    if not rotations then rotations={} frames[id]=rotations end
    local r=block.get_rotation(x,y,z)
    if not rotations[r] then
        rotations[r]={u={block.get_X(x,y,z)},n={block.get_Y(x,y,z)},v={block.get_Z(x,y,z)},socket=socket}
    end
    return rotations[r]
end

local function inspect(p,kind,id)
    local f=frame(p.x,p.y,p.z,id)
    local neighbors={{},{}}
    for i,d in ipairs(path.sides) do
        local x,y,z=p.x+d[1],p.y+d[2],p.z+d[3]
        local id=block.get(x,y,z)
        if id>0 then
            local other=view.kind(id)
            local name=not other and block.name(id):match("^peka:(.+)$")
            for lane=1,2 do
                if kind==lane or kind==3 then
                    if other==lane or other==3 or name and path.port(name,lane==2) then
                        neighbors[lane][i]=frame(x,y,z,id,name or nil)
                    end
                end
            end
        end
    end
    local mask,dynamic=path.mask(f,neighbors[kind==3 and 1 or kind])
    p.f,p.neighbors,p.kind=f,neighbors,kind
    p.shape=dynamic and 0 or mask
    if kind==3 then
        local lan,flex=path.mask(f,neighbors[2])
        p.bridge=path.cross(mask,lan)
        if not flex and not dynamic and lan==mask then
            p.shape=mask==3 and 1 or mask==12 and 2 or 0
        else p.shape=0 end
    end
    return p
end

local function runs(p,lane)
    if not p[lane] then
        p[lane]=path.build(p.f,p.neighbors[lane],lane==2,p.kind==3,lane==2 and p.bridge)
    end
    return p[lane]
end

local function unchanged(old,p)
    if old.f~=p.f or old.kind~=p.kind then return false end
    for lane=1,2 do
        for i=1,#path.sides do
            if old.neighbors[lane][i]~=p.neighbors[lane][i] then return false end
        end
    end
    for _,e in ipairs(old.entities) do
        if not entities.exists(e:get_uid()) then return false end
    end
    return true
end

local function refresh(p)
    local old=visible[p.key]
    local id=block.get(p.x,p.y,p.z)
    local kind=view.kind(id)
    if kind then
        inspect(p,kind,id)
        if not multiplayer.client and block.get_variant(p.x,p.y,p.z)~=p.shape then
            block.set_variant(p.x,p.y,p.z,p.shape)
        end
        if old and unchanged(old,p) then return end
    end
    if old then remove(old.entities) visible[p.key]=nil end
    if not kind or not vc.is_client() or p.shape~=0 then return end
    visible[p.key]=p
    p.entities={}
    for lane=1,2 do
        if kind==3 or lane==kind then draw(p.entities,p,runs(p,lane),lane,p.f.n) end
    end
end

function view.flush()
    if not next(dirty) then return end
    local pending=dirty
    dirty={}
    revision=revision+1
    for _,p in pairs(pending) do refresh(p) end
end

function view.at(x,y,z)
    local k=key(x,y,z)
    if visible[k] and not dirty[k] then return visible[k] end
    local id=block.get(x,y,z)
    local kind=view.kind(id)
    if kind then return inspect({x=x,y=y,z=z,key=k},kind,id) end
end

function view.pick(x,y,z,cam)
    local p=view.at(x,y,z)
    if not p or p.kind~=3 then return p and p.kind end
    if not cam then return end
    local pos=cam:get_pos()
    local eye={(pos[1]-x)*64,(pos[2]-y)*64,(pos[3]-z)*64}
    local ray=cam:get_front()
    local a,da=path.pick(runs(p,1),eye,ray)
    local b,db=path.pick(runs(p,2),eye,ray)
    if a==b then return da<db and 1 or 2 end
    return a<b and 1 or 2
end

function view.revision()
    return revision
end

local amber={1,.69,.19,1}
local blue={.25,.84,1,1}
local mint={.25,1,.65,1}
local red={1,.32,.13,1}
local yOffset={keyboard=9,speakers=24,router=41}
local function locator(p,tint)
    local height=yOffset[p.kind] or 68
    local point={name="point",a={32,height,32},b={33,height,32}}
    draw(marks,p,{point},1,path.sides[3],tint)
end

function view.unlight()
    if #marks==0 then return end
    remove(marks)
    marks={}
end

local function light(p,lane,tint)
    local cell=view.at(p.x,p.y,p.z)
    if not cell or cell.kind~=3 and cell.kind~=lane then return end
    local parts={}
    for _,seg in ipairs(runs(cell,lane)) do
        if seg.name=="run" then parts[#parts+1]=seg end
    end
    draw(marks,p,parts,lane,cell.f.n,tint)
end

function view.light(result,eye)
    view.unlight()
    local lane=result.network and 2 or 1
    local tint=lane==2 and blue or amber
    for _,p in ipairs(result.list) do
        if result.marked[p] and (p.x+.5-eye[1])^2+(p.y+.5-eye[2])^2+(p.z+.5-eye[3])^2<=18^2 then
            if p.kind=="cable" then light(p,lane,tint)
            else locator(p,result.error and red or mint) end
            if #marks>=96 then break end
        end
    end
end

local focus,lane,version
function view.aim(x,y,z,cam)
    local k=x and key(x,y,z)
    local picked=k and view.pick(x,y,z,cam)
    if k==focus and picked==lane and version==revision then return end
    if focus then view.unlight() end
    focus,lane,version=k,picked,revision
    if picked then light({x=x,y=y,z=z},lane,lane==2 and blue or amber) end
end

function view.clear()
    view.unlight()
    focus,lane,version=nil,nil,nil
    for _,p in pairs(visible) do remove(p.entities) end
    dirty,visible,frames={},{},{}
end

return view

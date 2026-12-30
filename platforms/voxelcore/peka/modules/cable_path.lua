-- Positions are relative to the cable cell, in 64ths of a block.
local path = {}
path.sides = {{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}}
local function dot(a,b)
    return a[1]*b[1]+a[2]*b[2]+a[3]*b[3]
end
local function sub(a,b)
    return {a[1]-b[1],a[2]-b[2],a[3]-b[3]}
end
local function along(a,dir,k)
    return {a[1]+dir[1]*k,a[2]+dir[2]*k,a[3]+dir[3]*k}
end
local function mix(a,b,t)
    return along(a,sub(b,a),t)
end
local function point(f,x,y,z)
    local p={}
    for i=1,3 do p[i]=32+(x-32)*f.u[i]+(y-32)*f.n[i]+(z-32)*f.v[i] end
    return p
end
local function hub(f,lan)
    return point(f,lan and 37 or 27,2.1,lan and 27 or 37)
end

-- Bit order in the four-bit chunk mesh is +X, -X, +Z, -Z in the mounting plane.
local function side(f,d)
    local x,z=dot(f.u,d),dot(f.v,d)
    return x==1 and 1 or x==-1 and 2 or z==1 and 4 or z==-1 and 8 or 0
end

function path.mask(frame,neighbors)
    local mask,dynamic=0,false
    for at,n in pairs(neighbors) do
        local flag=side(frame,path.sides[at])
        mask=mask+flag
        if flag==0 or n.socket or dot(frame.n,n.n)~=1 then dynamic=true end
    end
    return mask,dynamic
end

function path.cross(a,b)
    return bit.band(a,1)~=0 and bit.band(b,4)~=0 or bit.band(a,8)~=0 and bit.band(b,2)~=0
end

-- Both cells compute the same crossing point, including floor-to-wall transitions.
local function seam(f,other,base,dir,lan)
    local b=hub(other,lan)
    local p={}
    for i=1,3 do
        if dir[i]~=0 then p[i]=32+32*dir[i]
        elseif f.n[i]~=0 and other.n[i]==0 then p[i]=base[i]
        elseif other.n[i]~=0 and f.n[i]==0 then p[i]=b[i]
        elseif base[i]==b[i] then p[i]=base[i]
        else p[i]=lan and 37 or 27 end
    end
    return p
end

-- Plug centers and facing directions match the device models.
local ports={
    computer={{27,29,.26},{37,29,.26}},
    t40={{27,29,.26},{37,29,.26}},
    a14={{59.65,9.5,30},{59.65,9.5,40}},
    n12={{48.5,4.85,13.1},{39.35,4.85,13.1}},
    desktop={{32.65,23,1.94}},
    lcd={{14,28,37.94}},
    keyboard={{8.3,2.77,.2}},
    speakers={{27.5,10.35,18.94}},
    router={false,{20.5,6.1,14.95}},
}
ports.keyboard_t=ports.keyboard
ports.n12_open=ports.n12
function path.port(name,lan)
    local pair=ports[name]
    return pair and pair[lan and 2 or 1] or name=="monitor" and not lan
end

local function add(parts,name,a,b)
    local d=sub(b,a)
    if dot(d,d)>.005 then parts[#parts+1]={name=name,a=a,b=b} end
end
local function run(parts,a,b)
    add(parts,"run",a,b)
end

local function curve(parts,points)
    local last=points[1]
    for i=2,#points-1 do
        local a,b,c=points[i-1],points[i],points[i+1]
        local u,v=sub(a,b),sub(c,b)
        local l1,l2=math.sqrt(dot(u,u)),math.sqrt(dot(v,v))
        if l1>1 and l2>1 then
            local r=math.min(8,l1*.4,l2*.4)
            local p,q=along(b,u,r/l1),along(b,v,r/l2)
            run(parts,last,p)
            run(parts,p,q)
            last=q
        end
    end
    run(parts,last,points[#points])
end

local function connector(parts,base,at,n,lan)
    local d=path.sides[at]
    local o={32+64*d[1],32+64*d[2],32+64*d[3]}
    if n.socket=="monitor" then
        local jack=along(base,d,(32-base[1])*d[1]+(32-base[2])*d[2]+(32-base[3])*d[3]+32)
        run(parts,base,along(jack,d,-7))
        add(parts,"plug",jack,along(jack,d,1))
        return
    end
    local loc=path.port(n.socket,lan)
    local face=n.socket=="a14" and n.u or {-n.v[1],0,-n.v[3]}
    local lateral={-face[3],0,face[1]}
    local x=loc[1]
    if n.socket=="router" then
        local k=dot(d,n.u)
        x=x+7.7*(k==1 and 0 or k==-1 and 3 or dot(d,face)<0 and 1 or 2)
    end
    local port=along(along(o,n.u,x-32),n.v,loc[3]-32)
    port[2]=o[2]+loc[2]-32
    local depth=dot(sub(port,o),face)
    local tip=along(port,face,8.2)
    local approach=along(port,face,lan and 17 or 13)
    local way={base}
    local dir=dot(d,face)
    if dir>=0 then
        local k=dot(sub(base,o),lateral)
        local offset=(k<0 and -1 or 1)*(lan and 42 or 36)
        local side=along(o,lateral,offset)
        side[2]=base[2]
        if dir>0 then way[#way+1]=along(side,face,-39) end
        local corner=along(side,face,math.max(36,depth+(lan and 17 or 13)))
        corner[2]=math.max(o[2]-29.9,math.min(o[2]+29.9,base[2]))
        way[#way+1]=corner
    end
    way[#way+1]=approach
    way[#way+1]=tip
    curve(parts,way)
    add(parts,"plug",port,along(port,face,-1))
end

-- Match the chunk mesh on turns so the probe can follow the jacket exactly.
local function bend(parts,f,base,mask,lan,bridge)
    local x,z=lan and 37 or 27,lan and 27 or 37
    local ix,iz=bit.band(mask,1)>0 and 1 or -1,bit.band(mask,4)>0 and 1 or -1
    local r=10+(ix-iz)*(lan and -2 or 2)
    local function step(a,b)
        return along(along(base,f.u,ix*a),f.v,iz*b)
    end
    local a,b=step(ix==1 and 64-x or x,0),step(0,iz==1 and 64-z or z)
    local top=bridge and 6.4 or 0
    local p=step(r,0)
    local q=step(0,r)
    if bridge then
        local h=along(p,f.n,top)
        local k=along(q,f.n,top)
        local l,m=mix(p,a,.56),mix(q,b,.56)
        run(parts,a,l)
        run(parts,l,h)
        run(parts,k,m)
        run(parts,m,b)
        p,q=h,k
    else
        run(parts,a,p)
        run(parts,q,b)
    end
    local u,v=along(step(.35*r,.16*r),f.n,top),along(step(.16*r,.35*r),f.n,top)
    run(parts,p,u)
    run(parts,u,v)
    run(parts,v,q)
end

local function transition(parts,f,n,center,d,edge)
    local corner={}
    for i=1,3 do
        if d[i]==0 then corner[i]=edge[i]
        elseif dot(f.n,d)~=0 then corner[i]=center[i]
        elseif dot(n.n,d)~=0 then corner[i]=edge[i]
        else corner[i]=edge[i]-d[i]*8 end
    end
    curve(parts,{center,corner,edge})
end

function path.build(frame,neighbors,lan,pair,bridge)
    local parts={}
    local base=hub(frame,lan)
    local center=bridge and along(base,frame.n,6.4) or base
    local mask,dynamic=path.mask(frame,neighbors)
    if not dynamic and (mask==5 or mask==6 or mask==9 or mask==10) then
        bend(parts,frame,base,mask,lan,bridge)
        return parts
    end
    local count=0
    local first
    for at,n in pairs(neighbors) do
        local d=path.sides[at]
        count=count+1
        first=d
        if n.socket then
            connector(parts,center,at,n,lan)
        else
            local edge=seam(frame,n,base,d,lan)
            if dot(frame.n,n.n)==0 then
                transition(parts,frame,n,center,d,edge)
            elseif bridge and dot(d,frame.n)==0 then
                local top=along(mix(base,edge,.49),frame.n,6.4)
                local bottom=mix(base,edge,.88)
                run(parts,center,top)
                run(parts,top,bottom)
                run(parts,bottom,edge)
            else
                run(parts,center,edge)
            end
        end
    end
    if pair then add(parts,"joint",center,along(center,frame.u,1)) end
    if count==0 then
        for sign=-1,1,2 do
            local tip=along(along(center,frame.u,sign*19),frame.n,1.2)
            run(parts,center,along(tip,frame.u,-sign*8))
            add(parts,"plug",tip,along(tip,frame.u,sign))
        end
    elseif count==1 and dot(first,frame.n)==0 then
        local tip=along(along(center,first,-16),frame.n,1)
        run(parts,center,along(tip,first,8))
        add(parts,"plug",tip,along(tip,first,-1))
    end
    return parts
end

-- Distance from a view ray to a finite cable segment.
local function distance(origin,ray,seg)
    local u,v=sub(seg.b,seg.a),sub(origin,seg.a)
    local l=dot(u,u)
    local cos=dot(ray,u)
    local k=l-cos*cos
    local t=k>.0001 and (dot(u,v)-dot(v,ray)*cos)/k or dot(u,v)/l
    if seg.name=="plug" then t=math.max(-8,math.min(1,t))
    else t=math.max(0,math.min(1,t)) end
    local w=along(v,u,-t)
    local q=dot(w,ray)
    return math.max(0,dot(w,w)-q*q),-q
end

function path.pick(parts,origin,ray)
    local best,min=math.huge,math.huge
    for _,seg in ipairs(parts) do
        local gap,depth=distance(origin,ray,seg)
        if depth>0 then
            local r=seg.name=="run" and 1.65 or 3.2
            local hit=gap<=r*r and depth-math.sqrt(r*r-gap) or math.huge
            if gap<min then min=gap end
            if hit<best then best=hit end
        end
    end
    return best,min
end

return path

-- Rebuild wiring only when blocks change.
local Panels={}
local sides={{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}}
local peripherals={keyboard=true,speakers=true}

function Panels.key(x,y,z)
    return x.."/"..y.."/"..z
end

local function neighbor(nodes,p,d,k)
    return nodes[Panels.key(p.x+k*d[1],p.y+k*d[2],p.z+k*d[3])]
end

local function project(p,axis)
    return p.x*axis[1]+p.y*axis[2]+p.z*axis[3]
end

local function choose(sources,pin)
    if pin then return sources[pin] end
    local id,p=next(sources)
    if not id then return end
    if next(sources,id) then return false end
    return p
end

-- Keep all sources on the line. An unassigned device works only with a unique source.
local function wires(nodes)
    local buses={}
    for _,start in pairs(nodes) do
        if (start.kind=="cable" or start.kind=="desktop") and not buses[start] then
            local line,queue={sources={}},{start}
            buses[start]=line
            local i=1
            while i<=#queue do
                local p=queue[i]
                i=i+1
                for _,d in ipairs(sides) do
                    local n=neighbor(nodes,p,d,1)
                    if n and n.kind=="computer" then line.sources[n.key]=n
                    elseif n and not buses[n] and (n.kind=="cable" or
                            (p.kind=="cable" and n.kind=="desktop")) then
                        buses[n]=line
                        queue[#queue+1]=n
                    end
                end
            end
            line.source=choose(line.sources)
        end
    end
    return buses
end

local function signal(sources,buses,p,n)
    if n.kind=="computer" then sources[n.key]=n
    elseif n.kind=="cable" or (peripherals[p.kind] and n.kind=="desktop") then
        for id,pc in pairs(buses[n].sources) do sources[id]=pc end
    end
end

local function plane(nodes,buses,first,seen)
    local queue={first}
    local u,v=first.u,first.v
    seen[first]=true
    local minx,miny=project(first,u),project(first,v)
    local maxx,maxy=minx,miny
    local sources,anchor,pinned={},first
    local i=1
    while i<=#queue do
        local p=queue[i]
        i=i+1
        local x,y=project(p,u),project(p,v)
        minx,maxx=math.min(minx,x),math.max(maxx,x)
        miny,maxy=math.min(miny,y),math.max(maxy,y)
        if p.key<anchor.key then anchor=p end
        if p.pin and (not pinned or p.key<pinned.key) then pinned=p end
        for _,d in ipairs(sides) do
            local n=neighbor(nodes,p,d,1)
            if n then
                signal(sources,buses,p,n)
                if n.kind=="monitor" and not seen[n] and n.orientation==first.orientation and
                    d[1]*p.normal[1]+d[2]*p.normal[2]+d[3]*p.normal[3]==0 then
                    seen[n]=true
                    queue[#queue+1]=n
                end
            end
        end
    end
    local w,h=maxx-minx+1,maxy-miny+1
    if w*h~=#queue then return end
    local dx=(minx+maxx)/2-project(first,u)
    local dy=(miny+maxy)/2-project(first,v)
    local center={first.x+0.5,first.y+0.5,first.z+0.5}
    for k=1,3 do center[k]=center[k]+dx*u[k]+dy*v[k] end
    local id=anchor.key..":"..first.orientation..":"..w.."x"..h
    anchor=pinned or anchor
    return {id=id,w=w,h=h,cells=queue,center=center,u=u,v=v,normal=first.normal,
            source=choose(sources,anchor.pin),sources=sources,pin=anchor.pin,output=anchor.output or 0}
end

-- Adjacent DM 140 monitors stay independent. D-Link can relay the signal from one monitor to a
-- cable or keyboard.
local function desktop(p,line)
    local sources=line and line.sources or {[p.key]=p}
    local source=choose(sources,p.pin)
    return {id=p.kind..":"..p.key..":"..p.orientation,desktop=true,off=p.off,builtin=source==p,w=1,h=1,cells={p},
        center={p.x+0.5,p.y+0.5,p.z+0.5},u=p.u,v=p.v,normal=p.normal,source=source,sources=sources,pin=p.pin,output=p.output or 0}
end

function Panels.layout(nodes)
    local seen,buses={},wires(nodes)
    local groups,map,speakers={},{},{}
    for _,p in pairs(nodes) do
        if p.kind=="desktop" or (p.kind=="computer" and p.glass) then
            -- The built-in display stays connected to its board even when the external line
            -- conflicts.
            local g=desktop(p,buses[p])
            groups[#groups+1]=g
            map[p.key]=g
        end
    end
    for _,p in pairs(nodes) do
        if p.kind=="monitor" and not seen[p] then
            local g=plane(nodes,buses,p,seen)
            if g then
                groups[#groups+1]=g
                for _,cell in ipairs(g.cells) do map[cell.key]=g end
            end
        elseif peripherals[p.kind] then
            local sources={}
            for _,d in ipairs(sides) do
                local n=neighbor(nodes,p,d,1)
                if n then signal(sources,buses,p,n) end
            end
            local source=choose(sources,p.pin)
            map[p.key]={kind=p.kind,cells={p},source=source,sources=sources,pin=p.pin,output=p.output or 0}
            if source and p.kind=="speakers" then
                local list=speakers[source.key] or {}
                list[#list+1]=p
                speakers[source.key]=list
            end
        end
    end
    table.sort(groups,function(a,b) return a.id<b.id end)
    return groups,map,speakers,buses
end

-- Prefer the built-in display, then A before B and a desktop before a wall.
-- The input handler passes a list, the tester has the same groups indexed by cell.
function Panels.primary(groups,source,output,dual)
    local best,rank
    for _,g in pairs(groups) do
        if not g.kind and not g.off and g.source and g.source.key==source and (not output or output==g.output)
                and (g.output==0 or not dual or dual(g.source)) then
            if g.builtin then return g end
            local score=2*g.output+(g.desktop and 0 or 1)
            if not best or score<rank or score==rank and g.id<best.id then
                best,rank=g,score
            end
        end
    end
    return best
end

-- Check only the four blocks touching the keyboard. Both screens rotate horizontally and any wall
-- tile can match.
function Panels.facing(map,x,y,z)
    local k=map[Panels.key(x,y,z)]
    if not k or k.kind~="keyboard" or not k.source then return end
    for _,d in ipairs(sides) do
        if d[2]==0 then
            local g=map[Panels.key(x-d[1],y,z-d[3])]
            local face=g and (g.face or g.normal)
            if face and not g.off and g.source==k.source and (not k.pin or k.output==g.output)
                    and face[1]==d[1] and face[3]==d[3] then
                return g
            end
        end
    end
end

-- Prefer the display used in close-up. In the world, two copies of a signal
-- must not double its loudness.
function Panels.gain(speakers,selected,x,y,z)
    if not speakers then return x and 0 or 1 end
    local best=0
    for _,p in ipairs(speakers) do
        local level=(p.off or p.muted) and 0 or (p.volume or 100)/100
        if selected and p.key==selected then return level end
        if x and level>0 then
            local d=math.sqrt((p.x+.5-x)^2+(p.y+.5-y)^2+(p.z+.5-z)^2)
            level=level*math.min(1,(12-d)/10)
        end
        best=math.max(best,level)
    end
    return best
end

-- Rendering, the keyboard cursor and wall touches use the same letterbox.
function Panels.area(g,width,height)
    local w,h=g.glass.w,g.glass.h
    local ratio=width/height*g.h/g.w
    if w>h*ratio then w=h*ratio else h=w/ratio end
    return w,h
end

function Panels.pixel(g,width,height,dx,dy)
    local w,h=Panels.area(g,width,height)
    local x=math.floor((.5+dx/(g.w*w))*width)
    local y=math.floor((.5-dy/(g.h*h))*height)
    if x>=0 and x<width and y>=0 and y<height then return x,y end
end

return Panels

-- The tester walks the same loaded devices as the video and network buses.
local panels=require("voxelcore.peka.modules.panels")
local key=panels.key
local sides=require("voxelcore.peka.modules.cable_path").sides
local trace={}

local function adjacent(a,b)
    if a=="cable" or b=="cable" or a=="router" or b=="router" then return true end
    if a=="computer" or b=="computer" then return a~=b end
    if a=="desktop" or b=="desktop" then
        local other=a=="desktop" and b or a
        return other=="keyboard" or other=="speakers"
    end
    return false
end

-- Seed every tile of a display wall. Other walls and computers terminate the path.
local function walk(nodes,seeds)
    local seen,queue={},{}
    for _,p in ipairs(seeds) do
        seen[p]=p
        queue[#queue+1]=p
    end
    local i=1
    while i<=#queue do
        local p=queue[i]
        if i<=#seeds or p.kind=="cable" or p.kind=="desktop" or p.kind=="router" then
            for _,d in ipairs(sides) do
                local n=nodes[key(p.x+d[1],p.y+d[2],p.z+d[3])]
                if n and not seen[n] and adjacent(p.kind,n.kind) then
                    seen[n]=p
                    queue[#queue+1]=n
                end
            end
        end
        i=i+1
    end
    return seen,queue
end

local function route(r,p)
    while p and not r.marked[p] do
        r.marked[p]=true
        if p.kind=="cable" then r.length=r.length+1 end
        if p==r.parents[p] then break end
        p=r.parents[p]
    end
end

local function inspect(nodes,start,seeds)
    local parents,list=walk(nodes,seeds)
    local r={start=start,parents=parents,list=list,marked={},length=0,devices=0,pcs={}}
    for _,n in ipairs(list) do
        if n.kind=="computer" then r.pcs[#r.pcs+1]=n end
        if n.kind=="router" then r.router=r.router or n end
    end
    return r
end

local function showLine(r)
    for _,p in ipairs(r.list) do route(r,p) end
end

function trace.ethernet(nodes,lines,p)
    local r=inspect(nodes,p,{p})
    local line=lines[p.key]
    r.network=true
    if line==false then r.error="ports"
    elseif not line then r.error="open"
    elseif line.multiple then r.error="routers"
    elseif line.overload then r.error="ports"
    elseif (#r.pcs==0 or not line.router and #r.pcs<2) then r.error="open" end
    for _,pc in ipairs(r.pcs) do
        if lines[pc.key]==false then r.error="ports" end
    end
    showLine(r)
    return r
end

function trace.link(nodes,map,buses,p,pin,head)
    local g=map[p.key]
    local r=inspect(nodes,p,g and g.cells or {p})
    r.output=head or 0
    local line=buses[p]
    if p.kind=="computer" then
        r.source=p
        if p.key~=pin then pin=nil end
    elseif g then
        r.source,r.pin=g.source,g.pin
        if not g.kind or g.pin and g.kind=="keyboard" then r.output=g.output end
        if not g.kind then r.screen=p end
        if g.kind=="keyboard" then r.keyboard=p end
    elseif line then r.source=line.source
    else r.error="wall" end

    local chosen=pin and nodes[pin]
    if pin and p.kind~="computer" then
        if not chosen or chosen.kind~="computer" or not r.parents[chosen] then
            r.error="open"
        elseif not g then
            r.source=chosen
        elseif g.source~=chosen then
            r.candidate=chosen
        end
    end
    if not r.error and not r.source then
        r.error=r.source==false and "conflict" or "open"
    end
    if r.error then
        showLine(r)
        return r
    end

    -- The keyboard and its screen need not be on the same side of the computer.
    local primary
    local function keyboardScreen(d)
        local k=d.cells[1]
        local facing=panels.facing(map,k.x,k.y,k.z)
        if facing then return facing end
        if primary==nil then primary=panels.primary(map,r.source.key) or false end
        return primary
    end
    local function linked(d)
        if not d or d.source~=r.source then return false end
        if d.kind=="speakers" then return true end
        if d.kind=="keyboard" and not d.pin then
            local screen=keyboardScreen(d)
            return (screen and screen.output or 0)==r.output
        end
        return d.output==r.output
    end
    if p.kind=="keyboard" and not g.pin then
        local screen=keyboardScreen(g)
        r.screen=screen and screen.cells[1]
        r.output=screen and screen.output or 0
    elseif not pin and not r.screen and not r.pin then
        local best,keys
        for _,n in ipairs(r.list) do
            local d=map[n.key]
            if d and d.source==r.source then
                if not d.kind then
                    best=math.min(best or 1,d.output)
                elseif d.kind=="keyboard" then
                    local screen=not d.pin and keyboardScreen(d)
                    keys=math.min(keys or 1,screen and screen.output or d.output)
                end
            end
        end
        r.output=best or keys or 0
    end
    local distinct={}
    for _,n in ipairs(r.list) do
        local device=map[n.key]
        if linked(device) and not device.builtin and not distinct[device] then
            distinct[device]=true
            r.devices=r.devices+1
            if device.kind=="keyboard" then r.keyboard=r.keyboard or n
            elseif not device.kind then r.screen=r.screen or n end
            if p==r.source then route(r,n) end
        end
    end
    route(r,r.source)
    if p.kind=="cable" or p.kind=="keyboard" then route(r,r.screen or r.keyboard) end
    if p.kind=="cable" and not r.screen and not r.keyboard then showLine(r) end
    if r.candidate then route(r,r.candidate) end
    if not r.keyboard or not r.screen then
        for _,d in pairs(map) do
            if linked(d) then
                if d.kind=="keyboard" then r.keyboard=r.keyboard or d.cells[1]
                elseif not d.kind then r.screen=r.screen or d.cells[1] end
                if r.keyboard and r.screen then break end
            end
        end
    end
    return r
end

return trace

return function(lab)
    local Wires=require(lab.game and "peka:wires" or "voxelcore.peka.modules.wires")
    local trace=require(lab.game and "peka:trace" or "voxelcore.peka.modules.trace")
    local nodes={}
    local function put(x,z,kind)
        local key=x.."/0/"..z
        nodes[key]=kind and {key=key,x=x,y=0,z=z,kind=kind} or nil
        return key
    end
    local a,b,c=put(0,0,"computer"),put(4,0,"computer"),put(2,2,"computer")
    for x=1,3 do put(x,0,"cable") end
    local links=Wires.trace(nodes)
    assert(links[a].count==2 and links[a]==links[b] and not links[c])
    local r=trace.ethernet(nodes,links,nodes["2/0/0"])
    assert(not r.error and r.length==3 and #r.pcs==2)
    put(2,0,nil)
    links=Wires.trace(nodes)
    assert(links[a]~=links[b] and links[a].count==1 and links[b].count==1)
    put(2,0,"cable")
    put(2,1,"cable")
    links=Wires.trace(nodes)
    assert(links[a]==links[c] and links[a].overload)
    local router=put(2,0,"router")
    put(1,1,"cable")
    links=Wires.trace(nodes)
    -- Both paths through the loop must lead to the same three ports.
    assert(links[router]==links[a] and links[a].router==router and not links[a].multiple)
    assert(not links[a].overload and links[a].count==3)
    put(2,1,nil)
    links=Wires.trace(nodes)
    assert(not links[c] and links[a].count==2)
    put(2,-1,"router")
    assert(trace.ethernet(nodes,Wires.trace(nodes),nodes[router]).error=="routers")
    put(2,-1,nil)
    assert(not Wires.trace(nodes)[a].multiple)
    lab.record("Ethernet","разрыв кабеля, перегрузка, кольцо, два роутера")
end

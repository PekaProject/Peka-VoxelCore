return function(lab)
    local panels=lab.game and require("peka:panels") or require("voxelcore.peka.modules.panels")
    local nodes={}
    local function add(kind,x,y,z,rot)
        local id=panels.key(x,y,z)
        nodes[id]={x=x,y=y,z=z,kind=kind,key=id,u={1,0,0},v={0,1,0},normal={0,0,1},orientation=rot or 0}
        return nodes[id]
    end
    local pc=add("computer",-3,0,0)
    add("cable",-2,0,0)
    add("cable",-1,0,0)
    add("cable",-2,1,0)
    add("cable",-1,1,0)
    local master=add("monitor",0,0,0)
    local function check(count)
        local groups,map=panels.layout(nodes)
        assert(#groups==count)
        return map[master.key]
    end
    assert(check(1).source==pc)
    for x=0,15 do
        for y=0,9 do
            if x+y>0 then add("monitor",x,y,0) end
        end
    end
    master.output=1
    local g=check(1)
    assert(g.w==16 and g.h==10 and g.output==1 and g.source==pc)
    assert(g.center[1]==8 and g.center[2]==5 and g.center[3]==0.5)
    g.glass={w=.95,h=.93}
    for _,size in ipairs({{320,200},{640,400},{800,600},{1280,720}}) do
        local w,h=panels.area(g,size[1],size[2])
        local left,top=8*w,5*h
        local x,y=panels.pixel(g,size[1],size[2],0,0)
        assert(x==size[1]/2 and y==size[2]/2)
        assert(panels.pixel(g,size[1],size[2],-left,top)==0)
        assert(not panels.pixel(g,size[1],size[2],left,0))
        assert(not panels.pixel(g,size[1],size[2],0,-top))
    end
    nodes[panels.key(2,2,0)]=nil
    check(0)
    for y=0,9 do nodes[panels.key(2,y,0)]=nil end
    assert(check(2).w==2)
    add("monitor",2,2,0,1)
    add("monitor",2,2,1,1)
    assert(check(4).source==pc)
    local other=add("computer",-2,0,-1)
    assert(check(4).source==false)
    master.pin=other.key
    g=check(4)
    assert(g.source==other and g.output==1 and g.sources[pc.key]==pc)
    nodes[other.key]=nil
    assert(check(4).source==nil,"Потерянный источник не подменяется соседним ПК")
    master.pin=nil
    nodes[panels.key(-1,0,0)]=nil
    assert(check(4).source==pc)
    nodes[panels.key(-1,1,0)]=nil
    assert(check(4).source==nil)
    local path=require(lab.game and "peka:cable_path" or "voxelcore.peka.modules.cable_path")
    local trace=require(lab.game and "peka:trace" or "voxelcore.peka.modules.trace")
    local frame={u={1,0,0},n={0,1,0},v={0,0,1}}
    for mask=0,63 do
        local neighbors={}
        for i=1,6 do
            if bit.band(mask,2^(i-1))~=0 then neighbors[i]=frame end
        end
        local shape,dynamic=path.mask(frame,neighbors)
        assert(shape==bit.band(mask,3)+bit.rshift(bit.band(mask,48),2))
        assert(dynamic==(bit.band(mask,12)~=0))
    end
    local cross=path.cross(3,12)
    assert(cross and not path.cross(3,3))
    local d=path.build(frame,{frame,frame},false,true,false)
    local e=path.build(frame,{[5]=frame,[6]=frame},true,true,cross)
    local down={0,-1,0}
    assert(path.pick(e,{37,80,37},down)<path.pick(d,{37,80,37},down))
    assert(path.pick(d,{26,80,37},down)<path.pick(e,{26,80,37},down))
    nodes={}
    pc=add("computer",0,0,0)
    local link=add("cable",0,0,1)
    local keys=add("keyboard",0,0,2)
    local sound=add("speakers",1,0,1)
    add("cable",-1,0,1)
    local screen=add("monitor",-1,0,2)
    local _,map,speakers=panels.layout(nodes)
    assert(map[keys.key].source==pc and speakers[pc.key][1]==sound and map[screen.key].source==pc)
    add("cable",-1,0,0)
    other=add("computer",0,1,1)
    _,map,speakers=panels.layout(nodes)
    assert(map[keys.key].source==false and not next(speakers) and map[screen.key].source==false)
    nodes[link.key]=nil
    add("keyboard",0,0,1)
    nodes[other.key]=nil
    _,map=panels.layout(nodes)
    assert(map[link.key].source==pc and not map[keys.key].source)
    nodes={}
    pc=add("computer",-1,0,0)
    master=add("desktop",0,0,0)
    keys=add("keyboard",0,0,1)
    add("desktop",1,0,0)
    add("monitor",0,1,0)
    local groups
    groups,map=panels.layout(nodes)
    assert(#groups==3 and map[master.key].desktop and map[keys.key].source==pc)
    assert(panels.facing(map,0,0,1)==map[master.key])
    master.off=true
    groups,map=panels.layout(nodes)
    assert(not panels.facing(map,0,0,1) and not panels.primary(groups,pc.key))
    assert(map[keys.key].source==pc and panels.gain({master})==0)
    master.off,master.volume=false,65
    assert(panels.gain({master,master})==.65)
    assert(panels.gain({master},nil,.5,.5,12.5)==0)
    for _,n in ipairs({{1,0,0},{-1,0,0},{0,0,-1}}) do
        master.normal=n
        groups,map=panels.layout(nodes)
        assert(not panels.facing(map,0,0,1),"Развёрнутый монитор перехватил камеру")
    end
    master.normal={0,0,1}
    assert(not map["1/0/0"].source and not map["0/1/0"].source)
    add("cable",0,0,-1)
    sound=add("speakers",0,0,-2)
    _,map,speakers=panels.layout(nodes)
    assert(speakers[pc.key][1]==sound and map[keys.key].source==pc)
    other=add("computer",0,-1,0)
    _,map,speakers=panels.layout(nodes)
    assert(map[keys.key].source==false and not next(speakers))
    assert(not panels.facing(map,0,0,1))
    assert(trace.link(nodes,map,{},keys).error=="conflict")
    master.pin,keys.pin,sound.pin=other.key,other.key,pc.key
    master.output=1
    _,map,speakers=panels.layout(nodes)
    assert(not panels.facing(map,0,0,1) and speakers[pc.key][1]==sound)
    keys.output=1
    _,map=panels.layout(nodes)
    local route=trace.link(nodes,map,{},keys)
    assert(route.source==other and route.screen==master and route.output==1)
    assert(panels.facing(map,0,0,1)==map[master.key])
    nodes[master.key]=nil
    _,map=panels.layout(nodes)
    assert(not map[keys.key].source)
    add("monitor",0,0,0)
    _,map=panels.layout(nodes)
    assert(not map[keys.key].source)
    lab.record("DM 140","клавиатура спереди, колонки по кабелю, отдельный экран, конфликт и снятие")
    nodes={}
    pc=add("computer",0,0,0)
    local input=add("cable",-1,0,0)
    add("cable",1,0,0)
    keys=add("keyboard",-2,0,0)
    master=add("desktop",2,0,0)
    master.output=1
    local buses
    groups,map,speakers,buses=panels.layout(nodes)
    route=trace.link(nodes,map,buses,input)
    assert(route.output==1 and route.screen==master and route.keyboard==keys)
    route=trace.link(nodes,map,buses,keys)
    assert(route.screen==master and route.output==1,"T1 не видит выход B на соседней ветке")
    add("cable",-1,0,-1)
    local front=add("desktop",-2,0,-1)
    _,map=panels.layout(nodes)
    route=trace.link(nodes,map,{},keys)
    assert(route.screen==front and route.output==0)
    assert(not trace.link(nodes,map,{},master).keyboard)
    nodes={}
    local builtin=add("computer",0,0,0)
    builtin.glass={}
    keys=add("keyboard",0,0,1)
    local mirror=add("desktop",-1,0,0)
    sound=add("speakers",1,0,0)
    groups,map,speakers=panels.layout(nodes)
    assert(#groups==2 and map[builtin.key].source==builtin and map[builtin.key].output==0)
    assert(map[mirror.key].source==builtin and speakers[builtin.key][1]==sound)
    assert(panels.facing(map,0,0,1)==map[builtin.key])
    other=add("computer",-2,0,0)
    other.glass={}
    groups,map=panels.layout(nodes)
    assert(#groups==3 and map[mirror.key].source==false)
    assert(map[builtin.key].source==builtin and map[other.key].source==other)
    nodes[builtin.key]=nil
    groups,map=panels.layout(nodes)
    assert(#groups==2 and not map[builtin.key] and not map[keys.key].source and map[mirror.key].source==other)
    lab.record("A14","встроенный экран, клавиатура и колонки, конфликт двух ПК на внешнем мониторе")
    lab.record("Периферия","D-Link, 64 окружения, выбор на пересечении, привязка экрана и клавиатуры к B")
    lab.record("Мониторы","стена 16×10, отверстие, разделение, поворот, два пути, конфликт ПК и разрыв кабеля")
end

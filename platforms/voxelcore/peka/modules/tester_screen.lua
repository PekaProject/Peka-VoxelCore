local screen={}
local font=require("machine.font").new(function() return file.read("peka:fonts/unifont.bitmap") end)
local canvas,rig,previous
local width,height=148,72
local paper=string.char(188,211,165,255)
local ink=string.char(29,51,44,255)
local function render(font,lines)
    local bytes={}
    for i=1,width*height do bytes[i]=paper end
    for i=1,width*18 do bytes[i]=ink end
    for k,line in ipairs(lines) do
        if utf8.length(line)>17 then line=utf8.sub(line,1,16).."…" end
        for i=1,utf8.length(line) do
            local c=utf8.codepoint(utf8.sub(line,i,i))
            local _,bits=font:get(c)
            local p=((k-1)*17+1)*width+6+(i-1)*8
            for y=0,15 do
                local b=bits:byte(y*2+1)
                for x=1,8 do
                    if bit.band(b,2^(8-x))~=0 then bytes[p+x]=k==1 and paper or ink end
                end
                p=p+width
            end
        end
    end
    return Bytearray(table.concat(bytes))
end

local function hold(rig)
    local cam=cameras.get("core:first-person")
    local w,h=unpack(gui.get_viewport())
    local d=.34
    local factor=math.tan(.45)*2*d/h
    local size=math.min(w*.22,h*.355)
    local x=math.min(.575*h,w/2-.79*size)
    local y=h/2-.66*size-22
    local mat=mat4.translate(mat4.idt(),{x*factor,-y*factor,-d})
    mat4.rotate(mat,{0,0,1},-4,mat)
    mat4.rotate(mat,{0,1,0},-16,mat)
    mat4.rotate(mat,{1,0,0},-12,mat)
    local s=size*factor*64/45
    mat4.scale(mat,{s,s,s},mat)
    mat4.mul(cam:get_rot(),mat,mat)
    local bone=rig:index("item")
    rig:set_matrix(bone,mat)
    rig:set_model(bone,"peka_tester")
    rig:set_texture("$meter","peka_meter")
end

local names={computer="D2",t40="T40",a14="A14",n12="N12",n12_open="N12",desktop="DM 140",lcd="LM 200"}
local function name(p)
    local id=block.get(p.x,p.y,p.z)
    return id>0 and names[block.name(id):sub(6)] or "?"
end

local function row(a,b)
    local gap=17-utf8.length(a)-utf8.length(b)
    if gap<1 then return b end
    return a..string.rep(" ",gap)..b
end

local function position(p)
    return p.x.." "..p.y.." "..p.z
end

local function text(id)
    return gui.str("t1 "..id,"peka")
end

local function sectionCount(n)
    local suffix="many"
    if n%100<11 or n%100>14 then
        if n%10==1 then suffix=n==1 and "one" or "ending"
        elseif n%10>=2 and n%10<=4 then suffix="few" end
    end
    return n.." "..text(suffix)
end

local function readings(r,selected,head,message)
    local mode="D-LINK"
    if r and r.pin then mode=mode.."  "..text("fixed")
    elseif selected then mode=mode.."  "..selected.name end
    local title=row(mode,(r and r.output or head)==1 and "B" or "A")
    local details=selected and row(selected.name,position(selected))
    local length=r and (r.length==0 and text("adjacent")
        or row(text("cable"),sectionCount(r.length)))
    if message then return {title,message,details or ""} end
    if not r then
        if selected then
            return {title,details,text("selected"), row("Shift + "..text("right"),"A/B")}
        end
        return {row("PEKA","T1"), text("idle"),
            text("aim"),text("lead")}
    end
    if r.network then
        local state=r.error=="routers" and text("routers")
            or r.error=="ports" and text("ports")
            or r.error and text("open")
            or r.router and text("via")
            or text("peer")
        return {"ETHERNET",state,row(text("computers"),tostring(#r.pcs)),length}
    end
    if r.error=="conflict" then
        local a,b=r.pcs[1],r.pcs[2]
        local ids=a and b and name(a).." + "..name(b) or ""
        if #r.pcs>2 then ids=ids.." + "..(#r.pcs-2) end
        return {title,text("conflict"),ids,r.candidate and text("assign") or text("choose")}
    elseif r.error=="wall" then
        return {title,text("wall"),text("panels")}
    elseif r.error=="head" then
        return {title,text("output"),details or ""}
    elseif r.error then
        local point=r.pin and r.pin:gsub("/"," ") or details
        return {title,text("break"),point or text("source"),
            r.length==0 and text("unplug") or length}
    end
    local target=r.start.kind=="speakers" and text("audio")
        or r.screen and (r.screen.kind=="monitor" and text("display") or name(r.screen))
        or text("missing")
    local path=name(r.source).." → "..target
    local keyboard=row(text("keyboard"),r.keyboard and "OK" or "-")
    if r.candidate then return {title,path,text("change"),row(text("to"),name(r.candidate))} end
    if r.start==r.source then return {title,row(name(r.source),position(r.source)),keyboard,
        row(text("devices"),tostring(r.devices))} end
    return {title,path,keyboard,length}
end

function screen.update(r,selected,head,message)
    local lines=readings(r,selected,head,message)
    local stamp=table.concat(lines,"\n")
    if stamp==previous then return end
    if not canvas then
        rig=gfx.skeletons.get("hand")
        canvas=Canvas({width,height})
        canvas:create_texture("peka_meter")
    end
    canvas:set_data(render(font,lines))
    canvas:update()
    previous=stamp
end

function screen.hold()
    if rig then hold(rig) end
end

function screen.close()
    if not canvas then return end
    rig:set_texture("$meter","blocks:peka_ink")
    canvas:unbind_texture()
    canvas,rig,previous=nil,nil,nil
end

screen.name=name
return screen

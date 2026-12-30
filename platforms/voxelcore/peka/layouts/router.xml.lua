local text=require("peka:text")
local ethernet=require("peka:ethernet")
local multiplayer=require("peka:multiplayer")
local key=require("voxelcore.peka.modules.panels").key
local target,index,access,viewing,request,grant
local internet,unlock,savedKey,result

function leave()
    hud.close_inventory()
end

local function refresh()
    if not target then return end
    local v=ethernet.view(target,index)
    if not v then return leave() end
    document.save.enabled=v.name~=""
    if v.total==0 then viewing=false end
    if index>(viewing and v.total or #v.peers) then index=1 end
    document.count.text=v.count>0 and text("router.requests").."   "..v.count or text("router.clients").."   "..#v.peers
    document.access.text=access and text("router.settings") or v.count>0 and text("router.requests").."   "..v.count or text("router.access").."   "..v.total
    document.access.enabled=not multiplayer.client
    document.settings.visible=not access
    document.save.visible=not access
    document.rights.visible=access
    document.list.visible=access
    if not access then
        local n=v.peers[index]
        document.peer.text=n and (n.name.."    "..n.ip.."    "..(n.wifi and "Wi-Fi" or "Ethernet").."     "..index.." / "..#v.peers)
            or text("router.empty")
        document.peer.enabled=#v.peers>1
        -- VoxelCore returns the placeholder as .text for an empty field. Show hints in the notice
        -- only.
        document.internet.text=internet and text("router.on") or text("router.off")
        document.internet.enabled=v.online or internet
        document.notice.text=text(v.error or result) or (v.multiple and text("router.multiple")
            or multiplayer.client and (savedKey~="" and text("router.keepLAN") or text("router.openLAN"))
            or not v.online and text("router.offline")
            or savedKey~="" and text("router.keep")
            or text("router.open"))
        return
    end
    local q=viewing and v.grant or v.request
    local nextId=not viewing and q and q.id or nil
    if nextId and request~=nextId then unlock=time.precise_time()+.45 end
    request=nextId
    grant=viewing and q and q.id or nil
    document.no.visible=request~=nil
    document.yes.visible=request~=nil
    document.yes.enabled=time.precise_time()>=unlock
    document.list.enabled=v.total>0
    document.list.text=viewing and text("router.back") or text("router.grants").."   "..v.total
    document.next.visible=viewing and v.total>1
    document.next.text=text("router.next").."   "..index.." / "..v.total
    document.revoke.visible=viewing
    if q then ethernet.describe(document,q)
    else
        document.source.text=text("router.none")
        document.direction.text=""
        document.target.text=v.internet and text("router.permission") or text("router.disabled")
        document.details.text=""
        document.warning.text=""
    end
end

function clear_key()
    savedKey=""
    document.password.text=""
    result="router.willOpen"
    refresh()
end

function toggle_internet()
    internet=not internet
    result=internet and "router.willAsk" or "router.willClose"
    refresh()
end

function apply()
    local password=document.password.text
    if multiplayer.client then
        result=multiplayer.client:configure(document.ssid.text,password,password=="" and savedKey~="")
        return refresh()
    end
    if password=="" then password=savedKey end
    local ok,message=ethernet.configure(target,document.ssid.text,password,internet)
    result=message or "Настройки сохранены"
    if ok then
        savedKey=password
        document.password.text=""
        document.ssid.text=ethernet.view(target).name
    end
    refresh()
end

function remote_update(v)
    if not target then return end
    if v.error=="Настройки сохранены" then
        document.ssid.text=v.name
        document.password.text=""
        savedKey=v.password
        result=v.error
    end
    refresh()
end

function decide(allow)
    if allow and time.precise_time()<unlock then return end
    if request then ethernet.decide(target,request,allow) end
    refresh()
end

function page()
    access,index=not access,1
    local v=ethernet.view(target)
    viewing=v and v.count==0 and v.total>0
    refresh()
end

function permissions()
    viewing,index=not viewing,1
    refresh()
end

function revoke()
    if grant then ethernet.revoke(target,grant) end
    refresh()
end

function advance()
    index=index+1
    refresh()
end

function on_open(x,y,z)
    document.title.text=text("router.title")
    document.ssidLabel.text=text("router.ssid")
    document.passwordLabel.text=text("router.password")
    document.clear.text=text("router.clear")
    document.netLabel.text=text("router.internet")
    document.consentLabel.text=text("router.consent")
    document.no.text=text("router.deny")
    document.yes.text=text("router.allow")
    document.revoke.text=text("router.revoke")
    document.save.text=text("router.apply")
    target,index,viewing,unlock=key(x,y,z),1,false,0
    local v=ethernet.view(target)
    if not v then return leave() end
    internet,savedKey,access,result=v.internet,v.password,v.count>0,nil
    document.ssid.text=v.name
    document.password.text=""
    ethernet.watch(refresh)
    refresh()
end

function on_close()
    if multiplayer.client then multiplayer.client:close() end
    document.password.text=""
    target,request,grant,savedKey=nil,nil,nil,nil
    ethernet.watch(nil)
end

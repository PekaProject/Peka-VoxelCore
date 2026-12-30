-- Create the world with the normal inventories, block events and case panel.
local case,hardware,terminal,pid
local x,y,z=0,27,0

local function ticks(n)
    for i=1,n do
        app.tick()
        -- The engine opens the pause menu for a background window.
        if not vc.is_headless() and os.getenv("D2_PLAY")~="yes" and hud.is_paused() then hud.resume() end
    end
end

local function env(name)
    return gui.get_env("peka:"..name)
end

local function waitBlock()
    app.sleep_until(function() return block.get(x,y,z)~=-1 end)
end

local diskPack=os.getenv("D2_DISK_PACK")
if diskPack=="" then diskPack=nil end
local dev=os.getenv("D2_DEV_DISKS")=="yes"

local persistent=os.getenv("D2_WORLD_NAME")

local function play()
    print("D2_OK","Ctrl + ПКМ по корпусу открывает инвентарь, по DM 140 - экран. PT 80 в слоте 7. Shift + Esc - выход, F8 - завершение")
    app.sleep_until(function() return not world.is_open() or input.is_pressed("key:f8") end)
    if world.is_open() then app.close_world(persistent~=nil) end
end

local function prepare()
    local packs={"base","peka"}
    if os.getenv("D2_USB_EXAMPLE")=="yes" then packs[#packs+1]="usb_clock" end
    if diskPack then packs[#packs+1]=diskPack end
    local addon=os.getenv("D2_ADDON")
    if addon and addon~="" then packs[#packs+1]=addon end
    app.config_packs(packs)
    app.set_setting("chunks.load-distance",os.getenv("D2_NET")=="display" and 7 or 3)
    if os.getenv("D2_NO_VSYNC")=="yes" then
        app.set_setting("display.framerate",0)
        assert(app.get_setting("display.framerate")==0)
    end
    if persistent and world.exists(persistent) then
        app.open_world(persistent)
        assert(world.is_open())
        return
    end
    app.new_world(persistent or "PekaTest","217","base:flat_grass")
    assert(world.is_open())
    if vc.is_headless() then pid=player.create("Builder") else pid=hud.get_player() end
    player.set_pos(pid,x-1.6,y-0.1,z+2.25)
    player.set_rot(pid,-67,-2)
    waitBlock()
    ticks(8)
    player.set_pos(pid,x-1.6,y-0.1,z+2.25)
    player.set_rot(pid,-67,-2)
    case=require("peka:chassis")
    hardware=case.hardware
    terminal=require("peka:terminal")
    for k=-2,4 do block.set(x,y-1,k,block.index("base:planks"),0) end
    block.place(x,y,z,block.index("peka:computer"),0,pid)
    block.place(x,y,z+2,block.index("peka:t40"),case.emptyState,pid)
    local inventoryId=player.get_inventory(pid)
    for i,name in ipairs({"ram8","ram16","ram32","cpu200","cpu50","pcm","disk",
                          "video","m1","hdd","fm","fdd","cpu100"}) do
        inventory.set(inventoryId,9+i,assert(item.index("peka:d2_"..name)),1)
    end
    inventory.set(inventoryId,33,item.index("peka:d2_hd32"),1)
    if diskPack then
        local api=require("peka:disk_api")
        for i,name in ipairs({"tools","source"}) do
            local id=diskPack..":disk_"..name
            assert(api.image(id))
            inventory.set(inventoryId,6+i,assert(item.index(id)),1)
        end
    end
    if not vc.is_headless() then
        inventory.set(inventoryId,5,assert(item.index("peka:tester")),1)
        inventory.set(inventoryId,6,assert(item.index("peka:d2_pt80")),1)
        for i,name in ipairs({"desktop","keyboard","speakers","monitor","d_link"}) do
            local kind=block.index("peka:"..name)
            inventory.set(inventoryId,i-1,block.get_picking_item(kind),1)
        end
        player.set_selected_slot(pid,7)
    end
    ticks(12)
    local ready=assert(case.get(x,y,z))
    local blank=assert(case.get(x,y,z+2))
    assert(ready.inv~=blank.inv and blank.id==block.index("peka:t40") and ready.id==block.index("peka:computer"))
    assert(blank.open and not ready.open)
    assert(inventory.size(ready.inv)==10 and #hardware.slots==8)
    assert(ready.parts.medium==case.factory.medium and not blank.parts.medium)
    for i,part in ipairs(case.factory) do
        assert(ready.parts[i]==part and not blank.parts[i])
    end
    assert(case.cover(ready,true))
    return ready,blank
end

local function choose(box,index,model)
    for _,choice in ipairs(case.available(pid,index)) do
        if choice.part==model then
            assert(terminal.exchange(box,pid,index,choice))
            return
        end
    end
    error("Нет детали "..model)
end

local function checkRecovery(box)
    local shared=require("peka:shared")
    local f=assert(shared.open(box,2))
    local path=f.root.."/note.txt"
    local text="Запись до выхода"
    file.write(path,text)
    -- Unplug after writing the first block through a VoxelCore stream.
    assert(f:scan(true)>0)
    local entry=next(f.files)
    assert(f:stage(entry,0,string.rep("x",65536),true)==0 and f:stage(entry,65536,"y",false)==0)
    local job=coroutine.create(function()
        return f:commit({[entry]={parent=0,type=1,size=65537,name="note.txt"}},function()
            if f.active and f.active.state then coroutine.yield() end
        end)
    end)
    assert(coroutine.resume(job) and coroutine.status(job)=="suspended")
    f:close()
    f=assert(shared.open(box,2))
    assert(file.read(path)==text)

    for pass=1,3 do
        assert(f:scan(true)>0)
        local id=next(f.files)
        assert(f:read(id,0,#text)==text)
        assert(f:stage(id,0,"final",true)==0)
        local write=file.write_bytes
        file.write_bytes=function(p,bytes)
            if p==path and pass==1 then
                if #bytes==5 then return write(p,Bytearray("fi")) end
                return write(p,bytes)
            end
            if p==path then write(p,Bytearray("xx")) return false end
            return write(p,bytes)
        end
        local rc=f:commit({[id]={parent=0,type=1,size=5,name="note.txt"}})
        file.write_bytes=write
        assert(rc==-5)
        if pass==1 then assert(file.read(path)==text and f:scan(true)>0)
        else assert(f:scan(true)==-5) end
        f:close()
        if pass==3 then file.write(path,"other") end
        f=assert(shared.open(box,2))
        if pass==3 then
            assert(file.read(path)=="other" and file.read(f.root.."/restored-1.txt")==text)
            file.write(path,text)
        else assert(file.read(path)==text) end
    end
    f:close()
    return f.id
end

local function checkNotebook()
    local book=require("peka:notebook")
    local id=block.index("peka:n12")
    local laptop=item.index("peka:n12.item")
    local bag,slot=player.get_inventory(pid)
    assert(block.get_picking_item(id)==laptop and item.stack_size(laptop)==1)
    assert(inventory.get(bag,slot)==0)
    block.place(x+4,y,z,id,0,pid)
    local box=assert(case.get(x+4,y,z))
    local serial=box.serial
    assert(box.folded and not box.open and not terminal.start(box))
    assert(book.toggle(box) and not case.get(x+4,y,z).folded)
    assert(not case.cover(box,true) and not case.get(x+4,y,z).open)
    assert(case.saveSettings(box,3) and case.background(box,2))
    assert(terminal.exchange(box,pid,hardware.bay) and not box.parts.medium)
    for i=1,#hardware.slots do assert(not terminal.exchange(box,pid,i)) end
    local boot=inventory.find_by_item(bag,item.index("peka:"..case.factory.medium))
    inventory.set_data(bag,boot,"test:label","В пути")
    assert(terminal.exchange(box,pid,hardware.bay,case.choice(bag,boot)))
    inventory.set(bag,slot,item.index("peka:d2_usb"),1)
    assert(case.flash(box,pid,1,true))
    local usb=assert(inventory.get_data(box.inv,8,"peka:shared"))
    assert(not book.take(box,pid) and case.valid(box) and not case.get(x+4,y,z).folded)
    local free={}
    for i=0,inventory.size(bag)-1 do
        if inventory.get(bag,i)==0 then
            inventory.set(bag,i,item.index("peka:d2_ram8"),1)
            free[#free+1]=i
        end
    end
    assert(book.toggle(box) and case.valid(box) and case.get(x+4,y,z).folded)
    local ok,reason=book.take(box,pid)
    assert(not ok and reason=="Нет свободного места" and case.valid(box) and case.get(x+4,y,z).folded)
    for _,i in ipairs(free) do inventory.set(bag,i,0,0) end
    assert(book.take(box,pid) and block.get(x+4,y,z)==0 and not case.valid(box))
    assert(inventory.get(bag,slot)==laptop and not book.take(box,pid))
    assert(not book.place(x,y-1,z,pid,{0,1,0}) and not book.place(x+5,y-1,z,pid,{0,0,1}))
    assert(inventory.get(bag,slot)==laptop)
    block.set(x+5,y-1,z,block.index("base:planks"),0)
    box=assert(book.place(x+5,y-1,z,pid,{0,1,0}))
    assert(inventory.get(bag,slot)==0 and box.folded and box.serial==serial and box.inv~=serial)
    assert(case.settings(box)==3 and case.background(box)==2 and not box.open)
    assert(require("peka:bay").get(box,"test:label")=="В пути" and inventory.get_data(box.inv,8,"peka:shared")==usb)
    for i,part in ipairs(case.factory) do assert(box.parts[i]==part) end
    block.set_rotation(box.x,box.y,box.z,3)
    for i=1,5 do
        assert(book.toggle(box))
        local current=assert(case.get(box.x,box.y,box.z))
        assert(current.inv==box.inv and current.serial==serial and current.folded==(i%2==0))
        assert(block.get_rotation(box.x,box.y,box.z)==3 and block.get_picking_item(current.id)==laptop)
    end
    print("D2_OK","Готовый N12, несъёмные детали, полный инвентарь, перенос BIOS, дискеты и USB")
    return serial
end

local function checkInventory(a,b)
    local bay=require("peka:bay")
    local usb=require("peka:usb")
    local serial=checkNotebook()
    assert(usb.slot(1)==8 and usb.slot(2)==9)
    for _,name in ipairs({"computer","t40","a14"}) do
        local id=block.index("peka:"..name)
        local pick=block.get_picking_item(id)
        assert(item.name(pick)=="peka:"..name..".item" and case.caseBlock(pick)==id and item.placing_block(pick)==0,name)
    end
    -- The cover toggles only its own bit. Installing parts must leave all bits intact.
    block.set_user_bits(x,y,z,1,3,5)
    block.set_user_bits(x,y,z+2,1,3,4)
    assert(case.cover(b,false) and not case.get(x,y,z+2).open and case.cover(b,true))
    assert(block.get_user_bits(x,y,z+2,1,3)==4)
    local storage=require("peka:storage")
    local message=string.rep("D2",512)
    local hdd=assert(storage.mount(a,7,262144))
    local header=assert(hdd:transfer(0,1))
    assert(header==string.rep("\0",512) and not inventory.get_data(a.inv,6,"peka:medium"))
    assert(hdd:transfer(31,2,string.rep("A",1024)))
    local id=assert(inventory.get_data(a.inv,6,"peka:medium"))
    -- Rewrite both indices through open streams. The other case must see the latest data after
    -- transfer.
    assert(hdd:transfer(31,2,string.rep("B",1024)))
    assert(hdd:transfer(31,2,message))
    inventory.set(b.inv,6,inventory.get(a.inv,6),1,inventory.get_all_data(a.inv,6))
    assert(not storage.mount(b,7,262144),"Копия предмета открыла занятый диск")
    inventory.set(b.inv,6,0,0)
    hdd:close()
    local inv=player.get_inventory(pid)
    local diskSlot=inventory.find_by_item(inv,item.index("peka:d2_disk"))
    local diskChoice=assert(case.choice(inv,diskSlot))
    assert(not case.exchange(b,pid,8,diskChoice,false))
    assert(not b.parts[8] and not b.parts.medium and inventory.get(inv,diskSlot)==diskChoice.id)
    local stale=case.available(pid,2)[1]
    local first=inventory.get(inv,stale.slot)
    inventory.set(inv,stale.slot,item.index("peka:d2_pcm"),1)
    assert(not case.exchange(b,pid,2,stale,false) and not b.parts[2])
    inventory.set(inv,stale.slot,first,1)
    assert(not case.exchange(b,pid,3,stale,false))
    -- Build from scratch, swap the CPU and move the drive.
    choose(b,1,"d2_m1")
    assert(case.saveSettings(b,3) and case.settings(a)==0)
    assert(not case.exchange(a,pid,1,nil,false),"Нельзя снять плату вместе с процессором")
    for i=2,6 do
        if a.parts[i] then assert(case.exchange(a,pid,i,nil,false)) end
    end
    assert(case.exchange(a,pid,1,nil,false))
    choose(b,1,"d2_m1")
    assert(case.settings(b)==0)
    choose(b,1,"d2_m1")
    assert(case.settings(b)==3)
    choose(b,2,"d2_cpu50")
    choose(b,3,"d2_ram8")
    choose(b,7,"d2_hd32")
    local basic=assert(hardware.configure(b.parts))
    assert(basic.speed==50 and basic.outputs==1 and basic.hdd==65536)
    local small=assert(storage.mount(b,7,basic.hdd))
    assert(small:transfer(65534,2,message) and small:transfer(65534,2)==message and not small:transfer(65535,2))
    small:close()
    assert(case.target(b.parts,"d2_hdd")==8)
    assert(case.exchange(b,pid,7))
    choose(b,8,"d2_hd32")
    local aux=assert(hardware.configure(case.get(b.x,b.y,b.z).parts))
    assert(aux.secondary==65536 and not aux.fdd and not aux.hdd)
    small=assert(storage.mount(b,8,aux.secondary))
    assert(small:transfer(65534,2)==message and small:transfer(4,2,message))
    small:close()
    assert(case.exchange(b,pid,8))
    choose(b,7,"d2_hd32")
    small=assert(storage.mount(b,7,basic.hdd))
    assert(small:transfer(4,2)==message)
    small:close()
    choose(b,5,"d2_video")
    assert(hardware.configure(b.parts).outputs==2 and hardware.configure(b.parts).raster)
    choose(b,2,"d2_cpu200")
    assert(inventory.get(inv,stale.slot)==item.index("peka:d2_cpu50"))
    choose(b,4,"d2_ram32")
    local stateBefore=block.get_states(x,y,z+2)
    choose(b,8,"d2_fdd")
    choose(b,8,"d2_disk")
    assert(block.get_states(x,y,z+2)==stateBefore)
    assert(b.parts[8]=="d2_fdd" and b.parts.medium=="d2_disk")
    assert(not hardware.change(b.parts,8,nil))
    bay.set(b,"test:label","Данные")
    assert(hardware.configure(b.parts).ram==40*1024*1024)
    inventory.set_data(a.inv,6,"test:volume",731)
    assert(case.exchange(a,pid,7,nil,false))
    choose(b,7,"d2_hdd")
    assert(inventory.get_data(b.inv,6,"test:volume")==731)
    hdd=assert(storage.mount(b,7,262144))
    assert(hdd:transfer(31,2)==message and hdd:transfer(262143,1)==string.rep("\0",512))
    hdd:close()
    -- Two identical HDD items hold different data.
    choose(b,7,"d2_hdd")
    local empty=assert(storage.mount(b,7,262144))
    assert(empty:transfer(0,1)==string.rep("\0",512))
    empty:close()
    choose(b,7,"d2_hdd")
    assert(inventory.get_data(b.inv,6,"peka:medium")==id)
    local floppy=assert(storage.mount(b,8,2880))
    assert(floppy:transfer(2878,2,message:reverse()))
    floppy:close()
    local volume=assert(bay.get(b,"peka:medium"))
    assert(case.exchange(a,pid,8,nil,false))
    assert(a.parts[8]=="d2_fdd" and not a.parts.medium)
    for i=#hardware.slots,1,-1 do
        if a.parts[i] then assert(case.exchange(a,pid,i,nil,false)) end
    end
    local _,hand=player.get_inventory(pid)
    local free=assert(inventory.find_by_item(inv,0))
    inventory.move(inv,hand,inv,free)
    if os.getenv("D2_USB_EXAMPLE")=="yes" then
        assert(loadstring(file.read("script:usb.lua"),"@tests/usb.lua"))()(b,pid,case,ticks)
    end
    inventory.set(inv,hand,item.index("peka:d2_usb"),1)
    assert(case.flash(b,pid,2,true) and inventory.get(inv,hand)==0)
    local flash=checkRecovery(b)
    local saved={}
    for i=0,inventory.size(inv)-1 do
        if inventory.get(inv,i)==0 then
            inventory.set(inv,i,item.index("peka:d2_ram8"),1)
            saved[#saved+1]=i
        end
    end
    assert(not case.exchange(b,pid,4,nil,false) and b.parts[4]=="d2_ram32")
    assert(not case.flash(b,pid,2,false) and inventory.get_data(b.inv,usb.slot(2),"peka:shared")==flash)
    assert(not case.exchange(b,pid,8,nil,false) and bay.get(b,"peka:medium")==volume)
    for _,i in ipairs(saved) do inventory.set(inv,i,0,0) end
    print("D2_OK","Два корпуса, видео M1 и D2 Graphics, HDD 32 и 128 МиБ, обмен, полный инвентарь")
    -- Move every part, including the loaded drive, into an empty A14.
    block.place(x+2,y,z,block.index("peka:a14"),0,pid)
    block.place(x+3,y,z,block.index("peka:a14"),case.emptyState,pid)
    local donor=assert(case.get(x+2,y,z))
    local recipient=assert(case.get(x+3,y,z))
    assert(donor.layout==recipient.layout and not donor.open and recipient.open)
    for i,part in ipairs(case.factory) do
        assert(donor.parts[i]==part and not recipient.parts[i])
        if part then inventory.move(donor.inv,i-1,recipient.inv,i-1) end
    end
    case.changed(donor)
    case.changed(recipient)
    app.save_world()
    app.close_world(true)
    app.open_world("PekaTest")
    waitBlock()
    ticks(8)
    case=require("peka:chassis")
    local old=assert(case.get(x,y,z))
    local restored=assert(case.get(x,y,z+2))
    donor=assert(case.get(x+2,y,z))
    recipient=assert(case.get(x+3,y,z))
    for i,part in ipairs(case.factory) do assert(recipient.parts[i]==part and not donor.parts[i]) end
    assert(not donor.parts.medium and recipient.parts.medium==case.factory.medium)
    local monitors=require("peka:monitors")
    assert(monitors.primary(recipient).source.key==recipient.key)
    assert(monitors.primary(donor).source.key==donor.key)
    print("D2_OK","Два A14. Перенос всех деталей и загрузочной дискеты, сохранение, независимые экраны")
    assert(old.open and restored.open)
    assert(not old.parts.medium and restored.parts.medium=="d2_disk")
    assert(bay.get(restored,"test:label")=="Данные" and bay.get(restored,"peka:medium")==volume)
    assert(block.get_user_bits(x,y,z,1,3)==5 and block.get_states(x,y,z+2)==stateBefore)
    assert(case.settings(restored)==3)
    for i=1,#hardware.slots do
        assert(not old.parts[i],"Заводской ПК повторно выдал детали")
        assert(b.parts[i]==restored.parts[i])
    end
    assert(inventory.get_data(restored.inv,6,"test:volume")==731)
    local folder=assert(require("peka:shared").open(restored,2))
    assert(folder.id==flash and file.read(folder.root.."/note.txt")=="Запись до выхода")
    folder:close()
    storage=require("peka:storage")
    assert(inventory.get_data(restored.inv,6,"peka:medium")==id)
    local drive=assert(storage.mount(restored,7,262144))
    assert(drive:transfer(31,2)==message and drive:transfer(0,1)==header)
    drive:close()
    drive=assert(storage.mount(restored,8,2880))
    assert(drive:transfer(2878,2)==message:reverse())
    drive:close()
    print("D2_OK","Данные HDD, дискеты и Shared USB сохранились в мире. Одновременная запись заблокирована")
    -- After rejoining, change only a slot on an already saved block.
    terminal=require("peka:terminal")
    local state=block.get_states(x,y,z+2)
    choose(restored,2,"d2_cpu50")
    assert(block.get_states(x,y,z+2)==state)
    app.close_world(true)
    app.open_world("PekaTest")
    waitBlock()
    ticks(8)
    case=require("peka:chassis")
    restored=assert(case.get(x,y,z+2))
    assert(restored.parts[2]=="d2_cpu50","Замена CPU не сохранилась")
    local config=require("peka:config")
    local original=config.dropOnBreak
    config.dropOnBreak=false
    local empty=assert(case.get(x,y,z))
    inventory.set(empty.inv,0,item.index("peka:d2_m1"),1)
    block.destruct(x,y,z,pid)
    assert(not case.valid(empty))
    for _,e in pairs(entities.get_all()) do
        assert(e:def_name()~="base:drop","Выпадение предметов отключено")
    end
    config.dropOnBreak=true
    local expected={["peka:t40.item"]=1,["peka:a14.item"]=1,["peka:d2_usb"]=1,["peka:d2_disk"]=1}
    expected["peka:n12.item"]=1
    for _,part in ipairs(restored.parts) do
        if part then expected["peka:"..part]=1 end
    end
    local carry=require("peka:carry")
    local bag,slot=player.get_inventory(pid)
    if inventory.get(bag,slot)~=0 then inventory.move(bag,slot,bag,inventory.find_by_item(bag,0)) end
    assert(not carry.take(restored,pid))
    assert(case.cover(restored,false) and carry.take(restored,pid))
    assert(not case.valid(restored) and not carry.place(x+2,y,z,pid,0))
    -- Keeping Shift down must not discard the packed contents.
    local moved=assert(carry.place(x,y,z+3,pid,2,inventory.get(bag,slot),true))
    assert(not moved.open and not moved.serial and case.settings(moved)==3)
    assert(inventory.get(bag,slot)==0 and not carry.place(x,y,z+2,pid,0))
    assert(bay.get(moved,"peka:medium")==volume and inventory.get_data(moved.inv,usb.slot(2),"peka:shared")==flash)
    block.destruct(x,y,z+3,pid)
    block.destruct(x+2,y,z,pid)
    local notebook=assert(case.get(x+5,y,z))
    assert(notebook.serial==serial and not notebook.folded and case.settings(notebook)==3)
    assert(block.get_rotation(x+5,y,z)==3 and bay.get(notebook,"test:label")=="В пути")
    assert(require("peka:monitors").primary(notebook).builtin)
    block.destruct(x+5,y,z,pid)
    config.dropOnBreak=original
    for _,e in pairs(entities.get_all()) do
        if e:def_name()=="base:drop" then
            local drop=e:get_component("base:drop").dropitem
            local name=item.name(drop.id)
            assert(expected[name]==1 and drop.count==1,name)
            if name=="peka:t40.item" or name=="peka:a14.item" then assert(drop.data["peka:empty"]) end
            if name=="peka:n12.item" then assert(drop.data["peka:notebook"].serial==serial) end
            if name=="peka:d2_usb" then assert(drop.data["peka:shared"]==flash) end
            if name=="peka:d2_fdd" then assert(not drop.data or not drop.data["peka:inserted"]) end
            if name=="peka:d2_disk" then
                assert(drop.data["peka:medium"]==volume and drop.data["test:label"]=="Данные")
            end
            if name=="peka:d2_hdd" then
                assert(drop.data["test:volume"]==731 and drop.data["peka:medium"]==id)
            end
            expected[name]=nil
        end
    end
    assert(not next(expected),"Не все детали возвращены")
    assert(not case.valid(restored))
    print("D2_OK","Сохранение и повторная загрузка мира, снятая крышка, разрушение ПК без выпадения и с возвратом деталей без дубликатов")
end

local function panel(box)
    local rig
    for _,e in pairs(entities.get_all()) do
        if e:def_name()=="peka:switches" then
            local p=e.transform:get_pos()
            if p[1]==box.x+.5 and p[2]==box.y+.5 and p[3]==box.z+.5 then
                assert(not rig,"Лишняя передняя панель")
                rig=e.skeleton
            end
        end
    end
    return assert(rig,"Нет передней панели")
end

local function shoot(name)
    ticks(3)
    file.write_bytes("export:"..name..".png",gui.screenshot():encode("png"))
end

-- Seed the command-line image only on a blank test disk.
local function loadHdd(box)
    local data=Bytearray_as_string(file.read_bytes("user:system1.img"))
    local storage=require("peka:storage")
    local disk=assert(storage.mount(box,7,hardware.configure(box.parts).hdd))
    local chunk=require("peka:machine/sectors").limit*512
    for offset=0,#data-1,chunk do
        local bytes=data:sub(offset+1,offset+chunk)
        assert(disk:transfer(offset/512,#bytes/512,bytes))
    end
    disk:close()
end

local function main()
    local a,b=prepare()
    if persistent and not a then return play() end
    if os.getenv("D2_NET") then
        assert(loadstring(file.read("script:network_world.lua"),"@tests/network_world.lua"))()(a,b,pid,ticks,shoot,loadHdd,app,test,choose)
        if world.is_open() then app.close_world(false) end
        return
    end
    local scenario=file.isfile("user:scenario.lua")
    local bios=os.getenv("D2_BIOS")=="yes"
    local system=os.getenv("D2_OS")=="yes"
    local desk=os.getenv("D2_DESK")=="yes"
    if os.getenv("D2_MONITORS")=="yes" then
        assert(loadstring(file.read("script:monitors.lua"),"@tests/monitors.lua"))().setup(a,pid,ticks)
    elseif not vc.is_headless() and (system or desk or (not scenario and os.getenv("D2_PLAY")=="yes")) then
        if system then block.set(x,y,z+2,0,0) end
        for dx=-1,2 do
            for dz=-1,1 do block.set(x+dx,y-1,z+dz,block.index("base:planks"),0) end
        end
        block.place(x+1,y,z,block.index("peka:desktop"),0,pid)
        block.place(x+1,y,z+1,block.index("peka:keyboard"),0,pid)
        ticks(3)
    end
    if os.getenv("D2_RASTER")=="no" then assert(terminal.exchange(a,pid,5)) end
    if bios then
        local inv=player.get_inventory(pid)
        if not system then
            if file.isfile("user:system1.img") then loadHdd(a) end
            if os.getenv("D2_BOOT_HDD")=="yes" then
                assert(terminal.exchange(a,pid,8))
            else
                inventory.set(inv,23,item.index("peka:d2_service"),1)
                choose(a,8,"d2_service")
            end
        end
        for i=1,tonumber(os.getenv("D2_MEDIA") or "0") do
            local wide=(os.getenv("D2_MEDIA_LARGE") or ""):sub(i,i)=="1"
            inventory.set(inv,23+i,assert(item.index(wide and "peka:d2_data32" or "peka:d2_data")),1)
            inventory.set_data(inv,23+i,"peka:source",i)
        end
    end
    if scenario then
        local run=assert(loadstring(file.read("user:scenario.lua"),"@scenario.lua"))()
        run(a,b,{
            pid=pid,app=app,test=test,case=case,terminal=terminal,
            ticks=ticks,shoot=shoot,env=env,choose=choose,waitBlock=waitBlock,loadHdd=loadHdd,panel=panel
        })
    elseif vc.is_headless() then
        if dev then
            -- Check that the issued floppies survive a reload without issuing them again.
            app.close_world(true)
            app.open_world("PekaTest")
            waitBlock()
            ticks(8)
            case=require("peka:chassis")
            a=assert(case.get(x,y,z))
            assert(loadstring(file.read("script:devkit.lua"),"@tests/devkit.lua"))()(a,pid,case,diskPack)
        elseif diskPack then
            assert(loadstring(file.read("script:disk_api.lua"),"@tests/disk_api.lua"))()(a,pid,case,choose,diskPack)
        else
            for name in pairs(hardware.media) do
                assert(not name:find(":"))
            end
            checkInventory(a,b)
        end
    elseif os.getenv("D2_PLAY")=="yes" then
        if not bios and os.getenv("D2_DIRECT")=="yes" then
            terminal.configure({direct=true,tip="1 и 2  носитель     F  записать метку     Esc  выход     F8  завершить"})
        elseif not bios then
            local inv=player.get_inventory(pid)
            inventory.set(inv,24,item.index("peka:d2_service"),1)
        end
        if persistent then app.save_world() end
        return play()
    elseif system or desk then
        assert(loadstring(file.read("script:desktop.lua"),"@tests/desktop.lua"))()(a,pid,shoot,app,test,ticks)
    else
        error("Нет сценария проверки ПК")
    end
    if world.is_open() then app.close_world(false) end
end

local ok, failure=xpcall(main,debug.traceback)
if ok then print("D2_DONE") else print("D2_FAIL",failure) end

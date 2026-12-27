-- Два небольших образа из tools/development.py. Настоящие диски для этой проверки не нужны
return function(box,pid,case,choose,pack)
    local api=require("peka:disk_api")
    local storage=require("peka:storage")
    local archive=require("peka:machine/archive")
    local bus=require("peka:machine/bus")
    local hardware=case.hardware
    local tools,source=pack..":disk_tools",pack..":disk_source"
    assert(api.VERSION==1 and api.image(tools)==pack..":disks/tools.img")
    assert(hardware.accepts(box.parts,tools) and hardware.accepts(box.parts,source) and not hardware.fits(7,source))
    assert(item.icon(item.index(tools))=="items:d2dev_tools" and item.icon(item.index(source))=="items:d2dev_source")
    local spec={item=tools,image="tools.img",sectors=32768,label="Peka Dev"}
    assert(api.register(spec))
    -- У штатных дисков одинаковая ёмкость. Для проверки замены задаём SRC 32 МиБ.
    local large={item=source,label="Исходники PekOS",image="source.img",sectors=65536}
    assert(api.image(source)==pack..":disks/source.img")
    api.clear()
    assert(api.register(spec) and api.register(large))
    spec.image="other.img"
    assert(not api.register(spec))
    assert(api.image(tools)==pack..":disks/tools.img")
    choose(box,8,tools)
    local config=assert(hardware.configure(box.parts))
    assert(config.disk==32768)
    local disk=assert(storage.mount(box,8,config.disk))
    assert(not disk.data and not disk.store.base)
    local a,b,zero=string.rep("A",512),string.rep("B",512),string.rep("\0",512)
    assert(disk:transfer(31,2)==a..b and #disk.data==16384)
    assert(disk:transfer(32,2)==b..zero and disk:transfer(0,1)==a)
    assert(disk:transfer(32767,1)==zero and select(2,disk:transfer(0,1,a))==-5)
    local size,sum=disk.store.fingerprint()
    assert(size==16896 and sum==archive.sum(a:rep(32)..b))
    local second=assert(storage.mount(box,8,config.disk))
    assert(second:transfer(32,1)==b)
    second:close()
    assert(disk:transfer(0,1)==a)
    local pc={resources={},hardware=config}
    pc.bus=bus.new(pc,config,nil,disk)
    local bag=player.get_inventory(pid)
    local choice=assert(case.choice(bag,8))
    assert(case.exchange(box,pid,8,choice,pc))
    assert(not disk.store and not disk.data and select(2,disk:transfer(0,1))==-4)
    local drive=pc.bus.drive
    assert(drive.caps==5 and drive.value==65536 and box.parts.medium==source)
    local active=drive.disk
    assert(active:transfer(0,1)==string.rep("Q",512))
    -- Если в паке пропал файл, обмен возвращает обе вещи на прежние места
    api.clear()
    assert(not api.image(tools) and not hardware.accepts(box.parts,source))
    for _,bad in ipairs({"../tools.img","other:tools.img","a/b.img",""}) do
        spec.image=bad
        assert(not api.register(spec))
    end
    spec.image="missing.img"
    assert(api.register(spec))
    assert(api.register(large))
    assert(not case.exchange(box,pid,8,case.choice(bag,8),pc))
    assert(item.name(inventory.get(bag,8))==tools and require("peka:bay").read(box).name==source)
    assert(drive.disk==active and active:transfer(0,1)==string.rep("Q",512))
    assert(case.exchange(box,pid,8,nil,pc) and not active.store and not drive.disk)
    -- С тем же паком оба обычных носителя должны остаться чистыми и доступными для записи
    for _,name in ipairs({"d2_data","d2_data32"}) do
        local id=item.index("peka:"..name)
        inventory.set(bag,7,id,1)
        assert(case.exchange(box,pid,8,case.choice(bag,7),pc))
        local blank=drive.disk
        assert(drive.caps==7 and blank:transfer(0,1)==zero and blank:transfer(0,1,b))
        assert(case.exchange(box,pid,8,nil,pc) and not blank.store)
        local slot=inventory.find_by_item(bag,id)
        assert(case.exchange(box,pid,8,case.choice(bag,slot),pc))
        assert(drive.disk:transfer(0,1)==b and case.exchange(box,pid,8,nil,pc))
    end
    print("D2_OK","Диски отдельного пака, границы страниц, защита от записи, замена и извлечение")
    print("D2_OK","Чистые диски 16 и 32 МиБ сохраняют данные при подключённом паке")
end

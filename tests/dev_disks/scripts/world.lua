local disks=require("peka:disk_api")
assert(disks.VERSION==1,"Нужен Peka с Disk API 1")

local function disk(name,label)
    assert(disks.register{
        item="peka_media:disk_"..name, label=label, image=name..".img", sectors=32768
    })
end

disk("tools","Peka Dev")
disk("source","Исходники PekOS")

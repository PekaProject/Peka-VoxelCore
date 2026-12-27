-- Пак регистрирует предмет. Образ читается только при обращении к приводу
local hardware=require("machine.hardware")
local api={VERSION=1}
local images={}

local function register(spec,builtin)
    if type(spec)~="table" then return nil,"Нужно описание диска" end
    local name=spec.item
    local owner=type(name)=="string" and name:match("^([a-z0-9_%-]+):[a-z0-9_%-]+$")
    if not owner or (owner=="peka")~=builtin or #name>64 then return nil,"Неверное имя предмета" end
    if type(spec.image)~="string" or not spec.image:match("^[%w_%-]+%.img$") then
        return nil,"Нужно имя файла .img из каталога disks своего пака"
    end
    if type(spec.label)~="string" or not spec.label:find("%S") then return nil,"Нет названия диска" end
    local n=spec.sectors
    if type(n)~="number" or n%1~=0 or n<1 or n>65536 then return nil,"Размер диска от 1 до 65536 секторов" end
    local path=owner..":disks/"..spec.image
    local model=builtin and name:sub(6) or name
    local old=hardware.media[model]
    if old then
        if images[name]==path and old.label==spec.label and old.sectors==n then return true end
        return nil,"Диск уже зарегистрирован   "..name
    end
    local ok,id=pcall(item.index,name)
    if not ok or not id or id==0 or item.stack_size(id)~=1 then
        return nil,"Нужен отдельный предмет с размером стопки 1   "..name
    end
    hardware.media[model]={kind="floppy",label=spec.label,sectors=n}
    images[name]=path
    return true
end

function api.register(spec)
    return register(spec,false)
end

function api.image(name)
    return images[name]
end

function api.clear()
    for name in pairs(images) do
        if name:sub(1,5)~="peka:" then
            hardware.media[name],images[name]=nil,nil
        end
    end
end

api.boot="d2_boot"
assert(register({item="peka:"..api.boot,label="{boot}",image="boot.img",sectors=32768},true))
assert(register({item="peka:d2_service",label="Диагностика",image="service.img",sectors=2880},true))

return api

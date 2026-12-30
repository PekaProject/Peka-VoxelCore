-- An external pack supplies the handheld model, controls and initial disk image.
local api = { VERSION = 1 }
local chassis = require("peka:chassis")
local handheld = require("peka:handheld")
local storage = require("peka:storage")
local sharedSlot = require("peka:usb").slot(1)
local drivers = {}

local function loadFirmware(path)
    if not file.isfile(path) or file.length(path) > require("vm.isa").limits.file then
        error("Нет прошивки или файл слишком большой   " .. path, 0)
    end
    local vm = require("peka:platform").vm
    local image = vm.prepare(Bytearray_as_string(file.read_bytes(path)))
    assert(image.funcs[image.entry].params == 0, "Точка входа прошивки должна быть без параметров")
    return image
end

local function positive(n)
    return type(n) == "number" and n > 0 and n < math.huge
end

local function angle(n)
    return type(n) == "number" and math.abs(n) <= 180
end

local function rect(r, spec)
    return type(r) == "table" and type(r.x) == "number" and type(r.y) == "number"
        and positive(r.w) and positive(r.h) and r.x >= 0 and r.y >= 0
        and r.x + r.w <= spec.width and r.y + r.h <= spec.height
end

local function prepare(box)
    local spec = box.device
    for i, part in ipairs(spec.parts) do
        if part then inventory.set(box.inv, i - 1, item.index("peka:" .. part), 1) end
    end
    chassis.assemble(box, false)
    local ok, reason = storage.install(box, spec.image)
    if not ok then return nil, reason end
    if spec.shared then
        inventory.set(box.inv, sharedSlot, item.index("peka:d2_usb"), 1)
        if not require("peka:shared").prepare(box.inv, sharedSlot) then
            return nil, "Не удалось создать папку обмена"
        end
    end
    return true
end

function api.register(spec)
    if type(spec) ~= "table" or type(spec.item) ~= "string" then return nil, "Нужно имя предмета" end
    local packId = spec.item:match("^([a-z0-9_%-]+):[a-z0-9_%.%-]+$")
    if not packId or packId == "peka" or #spec.item > 64 then return nil, "Нужно имя предмета своего пака" end
    local ok, id = pcall(item.index, spec.item)
    if not ok or not id or id <= 0 or item.stack_size(id) ~= 1 then
        return nil, "Нужен предмет со стопкой 1   " .. spec.item
    end
    if drivers[id] then return nil, "Устройство уже зарегистрировано   " .. spec.item end
    if type(spec.image) ~= "string" or not spec.image:match("^[%w_%-]+%.img$") then
        return nil, "Нужно имя образа из каталога disks"
    end
    local image = packId .. ":disks/" .. spec.image
    if not file.isfile(image) then return nil, "Нет образа   " .. image end
    local parts = spec.parts or {"d2_m1","d2_cpu100","d2_ram16",false,"d2_video","d2_fm","d2_hdd"}
    if type(parts) ~= "table" or #parts ~= 7 then return nil, "Нужны семь позиций от M1 до HDD" end
    for i = 1, 7 do
        if parts[i] ~= false and (type(parts[i]) ~= "string" or not chassis.hardware.fits(i, parts[i])) then
            return nil, "Проверьте комплектующую " .. i
        end
    end
    local firmware
    if spec.firmware ~= nil then
        if type(spec.firmware) ~= "string" or not spec.firmware:match("^[%w_%-]+%.d2$") then
            return nil, "Нужно имя прошивки из каталога programs"
        end
        local loaded, result = pcall(loadFirmware, packId .. ":programs/" .. spec.firmware)
        if not loaded then return nil, "Ошибка прошивки   " .. tostring(result) end
        firmware = result
    end
    local profile, err = chassis.hardware.configure(parts, firmware and firmware.ram)
    if not profile or not profile.hdd then return nil, err or "Нужен HDD" end
    if type(spec.model) ~= "string" or not spec.model:match("^[%w_%-]+$")
        or not positive(spec.width) or not positive(spec.height) or not rect(spec.screen, spec)
        or spec.screen.pixels ~= nil and (not positive(spec.screen.pixels) or spec.screen.pixels % 1 ~= 0) then
        return nil, "Нужны модель, размеры корпуса и область экрана"
    end
    if spec.title ~= nil and type(spec.title) ~= "string" then return nil, "Нужно название устройства" end
    local grip = spec.grip
    if grip ~= nil and (type(grip) ~= "table" or not positive(grip.scale)
        or not angle(grip.pitch) or not angle(grip.yaw) or not angle(grip.roll)) then
        return nil, "Проверьте масштаб и углы предмета в руке"
    end
    local ratio = spec.screen.w / spec.screen.h
    if ratio < .25 or ratio > 4 then return nil, "Слишком вытянутая область экрана" end
    if spec.shared ~= nil and type(spec.shared) ~= "boolean" then return nil, "Нужен флаг shared" end
    if spec.buttons ~= nil and type(spec.buttons) ~= "table" then return nil, "Нужен список кнопок" end
    local keys = {signal = true}
    for i, b in ipairs(spec.buttons or {}) do
        if not rect(b, spec) or type(b.key) ~= "string" or not b.key:match("^[%w%-]+$") or keys[b.key]
            or b.pulse ~= nil and not positive(b.pulse)
            or b.texture and (type(b.texture) ~= "string" or type(b.down) ~= "string") then
            return nil, "Проверьте кнопку " .. i
        end
        keys[b.key] = true
    end
    drivers[id] = {
        item = spec.item, parts = parts, image = image, firmware = firmware,
        shared = spec.shared, prepare = prepare,
        layout = { title = spec.title or spec.item, portable = true, quiet = true },
        model = spec.model, width = spec.width, height = spec.height, screen = spec.screen,
        buttons = spec.buttons or {}, grip = grip
    }
    return true
end

function api.selected()
    if not next(drivers) then return end
    local bag, slot = player.get_inventory(hud.get_player())
    return drivers[inventory.get(bag, slot)]
end

function api.use(pid)
    local bag, slot = player.get_inventory(pid)
    local id = inventory.get(bag, slot)
    local spec = drivers[id]
    if not spec or not hud then return false end
    local front = require("peka:front")
    if front.busy() then return true end
    front.latch()
    local opened, reason = handheld.use(pid, spec.item, "peka:device", nil, spec)
    if opened and spec.shared then
        local folder = inventory.get_data(handheld.held().inv, sharedSlot, "peka:shared")
        if folder then
            local path = string.format("data/peka/shared/USB-%04d", folder)
            inventory.set_description(bag, slot, item.description(id) .. "\n" .. path)
        end
    end
    if reason then gui.alert(require("peka:text")(reason)) end
    return true
end

function api.clear()
    drivers = {}
end

return api

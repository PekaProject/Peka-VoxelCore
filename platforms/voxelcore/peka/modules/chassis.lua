-- Read components from the block inventory even for prebuilt machines.
local config = require("peka:config")
local hardware = require("machine.hardware")
local interior = require("peka:interior")
local mechanics = require("peka:mechanics")
local bay = require("peka:bay")
local M = { hardware = hardware, factory = { unpack(hardware.factory) } }
M.factory.medium = require("peka:disk_api").boot
local lights = {}
local usb = require("peka:usb")
local devices = require("peka:usb_api")
local multiplayer = require("peka:multiplayer")
local capacity = #hardware.slots + usb.count

local function modelName(name)
    return name:match("^peka:(d2_%w+)$") or (hardware.media[name] and name) or "unknown"
end

-- Disks keep the same item and volume ID in either slot.
local secondary = { d2_hd32 = "d2_bay32", d2_hdd = "d2_bay128" }
local function fitted(index, part)
    if index == hardware.bay then return secondary[part] or part end
    return part
end

function M.target(parts, part)
    if parts[7] and not parts[hardware.bay] and secondary[part] then return hardware.bay end
    return hardware.target(parts, part)
end

local function model(id, index)
    if id == 0 then return false end
    return fitted(index, modelName(item.name(id)))
end
M.model = model

function M.choice(inv, slot)
    if not slot or slot < 0 or slot >= inventory.size(inv) then return end
    local id, count = inventory.get(inv, slot)
    if id ~= 0 then return { part = model(id), slot = slot, count = count, id = id } end
end

function M.key(x, y, z)
    return x .. "/" .. y .. "/" .. z
end

function M.valid(box)
    if box.hand then return box.hand.valid() end
    if box.remote then return block.get(box.x, box.y, box.z) == box.id end
    return block.get(box.x, box.y, box.z) == box.id and inventory.get_block(box.x, box.y, box.z) == box.inv
end

-- inventory.set does not mark the chunk dirty. Write a field even when a swap leaves the case
-- looking the same.
function M.changed(box)
    if box.hand then return box.hand.sync() end
    block.set_field(box.x, box.y, box.z, "installed", 1)
end

-- Settings travel with the motherboard.
local setupKey = "peka:bios"

function M.settings(box)
    local n = inventory.get_data(box.inv, 0, setupKey)
    if type(n) == "number" and n >= 0 and n <= 3 and n % 1 == 0 then return n end
    return 0
end

local function writeBoard(box, key, n)
    if not M.valid(box) or model((inventory.get(box.inv, 0))) ~= box.parts[1] then return false end
    if not pcall(inventory.set_data, box.inv, 0, key, n) or inventory.get_data(box.inv, 0, key) ~= n then
        return false
    end
    M.changed(box)
    return true
end

function M.saveSettings(box, n)
    return writeBoard(box, setupKey, n)
end

-- 0: normal, 1: use spare frame time, 2: pause when closed
function M.background(box, mode)
    if box.remote then return box.mode end
    local key = "peka:background"
    if mode ~= nil then return mode >= 0 and mode <= 2 and mode % 1 == 0 and writeBoard(box, key, mode) end
    local n = inventory.get_data(box.inv, 0, key)
    return (n == 1 or n == 2) and n or 0
end

local function refresh(box)
    for i = 1, #hardware.slots do
        box.parts[i] = model((inventory.get(box.inv, i - 1)), i)
    end
    local medium = bay.read(box)
    box.parts.medium = medium and modelName(medium.name) or false
    return box
end

-- Case geometry in 1/64 blocks. Both configurations share the same sockets and bays. The board
-- decides which parts fit.
local styles = {}
local function cabinet(name, layout)
    styles["peka:" .. name] = { layout = layout }
end

cabinet("computer", {
    edge = 10, prefix = "peka_", usb = {20, 27, y=48, z=63.5},
    drive = {x=32, y=39.5, width=36},
    power = {43, 50, 22.5, 29.5}, reset = {37.5, 42.5, 23.5, 28.5}
})
cabinet("t40", {
    edge = 14, window = true, prefix = "peka_t_", usb = {20, 27, y=49.5, z=63}, quiet = true,
    drive = {x=32, y=39.5, width=32},
    power = {40, 47.5, 45.75, 53.25}, reset = {35, 40, 47, 52}
})
cabinet("a14", {
    prefix = "peka_a14_", title = "Моноблок A14",
    usb = {8.5, 15.5, y=16, z=63},
    drive = {x=40, y=16.5, width=36},
    power = {51.5, 58.5, 4, 11}, reset = {45, 50, 5, 10},
    glass = {w=50/64, h=31.25/64, y=10/64, z=28.2/64, mode=5},
    rear = true, edge = 2
})
local notebook = {
    prefix = "peka_n12_", title = "Ноутбук N12", portable = true, quiet = true,
    -- View each face head-on. Top buttons use X and Z.
    usb = {34, 43, y=5, z=57, left=true},
    drive = {x=27, y=5.75, width=30, right=56.5},
    power = {48, 55, 17.8, 23.6}, reset = {42, 47.5, 18, 23.2},
    glass = require("peka:hinge").glass
}
styles["peka:n12"] = { layout = notebook, folded = true }
styles["peka:n12_open"] = { layout = notebook }

function M.style(id)
    return id >= 0 and styles[block.name(id)]
end

-- Use the same slots and factory parts in hand and on the desk.
function M.assemble(box, factory)
    if factory then
        for i, part in ipairs(M.factory) do
            if part then inventory.set(box.inv, i - 1, assert(item.index("peka:" .. part)), 1) end
        end
        bay.write(box, { name = "peka:" .. M.factory.medium })
    end
    return refresh(box)
end

function M.get(x, y, z)
    if multiplayer.client then return multiplayer.client:box(x, y, z) end
    local id = block.get(x, y, z)
    local style = M.style(id)
    if not style then return end
    local inv = inventory.get_block(x, y, z)
    if inv == 0 or inventory.size(inv) ~= capacity then return end
    local open = not style.layout.portable and block.get_user_bits(x, y, z, 0, 1) == 1
    local box = {
        id = id,
        x = x,
        y = y,
        z = z,
        inv = inv,
        key = M.key(x, y, z),
        parts = {},
        layout = style.layout,
        open = open
    }
    if box.layout.portable then
        -- The first inventory supplies a stable ID within this world.
        box.serial = block.get_field(x, y, z, "serial")
        if not box.serial or box.serial <= 0 then
            box.serial = inv
            block.set_field(x, y, z, "serial", inv)
        end
        box.folded = style.folded == true
    end
    if block.get_field(x, y, z, "installed") ~= 1 then
        local factory = not open
        for i = 1, #hardware.slots do
            if inventory.get(inv, i - 1) ~= 0 then
                factory = false
                break
            end
        end
        M.assemble(box, factory)
        M.changed(box)
        return box
    end
    return refresh(box)
end

local function lit(box)
    return lights[box.key] == box.inv
end

local function appearance(box, exchange)
    return interior.update(box, lit(box), exchange)
end

function M.power(box, on)
    if box.hand then return end
    if not on and not lit(box) then return end
    lights[box.key] = on and box.inv or nil
    -- The cover may have been removed after power-on.
    if M.valid(box) then M.present(box.x, box.y, box.z) end
end

function M.present(x, y, z)
    local box = M.get(x, y, z)
    if multiplayer.client then
        if box then return interior.update(box, box.powered) end
        return
    end
    if box then return appearance(box) end
end

-- The low user bit means the cover is off. Only the first placement also interprets it as an
-- empty case.
M.emptyState = 0x100

-- Desktop cases use scripted placement so the item keeps its data until the block is ready.
function M.caseBlock(id)
    local name = item.name(id):match("^(peka:%w+)%.item$")
    local style = styles[name]
    if style and not style.layout.portable then return block.index(name) end
end

function M.cover(box, open)
    if box.layout.portable then return nil, "Корпус не разбирается" end
    if not M.valid(box) then return nil, "Корпус недоступен" end
    local bit = open and 1 or 0
    box.open = open
    if block.get_user_bits(box.x, box.y, box.z, 0, 1) == bit then return true end
    block.set_user_bits(box.x, box.y, box.z, 0, 1, bit)
    mechanics.play(box, "latch", open and 1.06 or 0.94)
    interior.cover(box)
    appearance(refresh(box))
    return true
end

function M.available(pid, index)
    local inv = player.get_inventory(pid)
    local items = {}
    for slot = 0, inventory.size(inv) - 1 do
        local id, count = inventory.get(inv, slot)
        local part = model(id)
        if count == 1 and (hardware.fits(index, fitted(index, part)) or index == hardware.bay and hardware.media[part]) then
            items[#items + 1] = { slot = slot, part = part }
        end
    end
    return items
end

local function put(inv, slot, id, data)
    if data then
        inventory.set(inv, slot, id, 1, data)
    else
        inventory.set(inv, slot, id, id == 0 and 0 or 1)
    end
end

-- Take one item per click. Eject the medium before removing a loaded drive.
function M.action(box, index, part)
    local parts = box.parts
    if index == hardware.bay and (hardware.media[part] or not part and parts.medium) then
        if not parts[index] then return nil, "Сначала установите дисковод" end
        if part and not hardware.accepts(parts, part) then return nil, "Носитель не подходит к приводу" end
        return "medium"
    end
    if box.layout.portable then return nil, "Корпус не разбирается" end
    local ok, reason = hardware.change(parts, index, fitted(index, part))
    if not ok then return nil, reason end
    return "part"
end

-- The held part and the slot may have changed while the panel was open.
function M.exchange(box, pid, index, choice, pc, hand)
    if not M.valid(box) or not hardware.slots[index] then return nil, "Корпус недоступен" end
    if pc and pc.stalled then pc = nil end
    local bag, selected = player.get_inventory(pid)
    local inv = hand or bag
    local before, inserted = box.parts[index], box.parts.medium
    refresh(box)
    if before ~= box.parts[index] or (index == hardware.bay and inserted ~= box.parts.medium) then
        return nil, "Состав изменился"
    end
    local part = choice and choice.part
    local action, why = M.action(box, index, part)
    if not action then return nil, why end
    local media = action == "medium"
    if pc and media and not pc.bus.drive then return nil, "Дисковод недоступен" end
    local from = choice and choice.slot
    if not from then
        from = not hand and selected and inventory.get(bag,selected)==0 and selected or inventory.find_by_item(inv,0)
    end
    if not from or from < 0 or from >= inventory.size(inv) then return nil, "Нет свободного места" end
    local old, saved
    if media then
        local disk = bay.read(box)
        old, saved = disk and item.index(disk.name) or 0, disk and disk.data
    else
        local id, count = inventory.get(box.inv, index - 1)
        if id ~= 0 and count ~= 1 then return nil, "Проверьте количество деталей" end
        old, saved = id, inventory.get_all_data(box.inv, index - 1)
    end
    -- VoxelCore moves the cursor item to a free slot when the panel closes.
    if hand and old ~= 0 then
        local free = inventory.find_by_item(bag, 0)
        if not free or free < 0 then return nil, "Освободите место в инвентаре" end
    end
    local new, n = inventory.get(inv, from)
    if choice then
        if n ~= 1 or model(new) ~= part then
            return nil, "Проверьте выбранную деталь"
        end
    elseif old == 0 or new ~= 0 then
        return nil, "Слот пуст"
    end
    local incoming = inventory.get_all_data(inv, from)
    local function install(id, data)
        if media then
            bay.write(box, id ~= 0 and {name = item.name(id), data = data} or nil)
        else
            put(box.inv, index - 1, id, data)
        end
    end
    install(new, incoming)
    local ok = pcall(put, inv, from, old, saved)
    if not ok then
        install(old, saved)
        return nil, "Не удалось обменять предметы"
    end
    if pc and (index == 7 or media or index == hardware.bay) then
        local disk, reason
        local sectors = part and (media and hardware.media[part].sectors or hardware.parts[part][3])
        if sectors then
            disk, reason = require("peka:storage").mount(box, index, sectors)
            if not disk then
                put(inv, from, new, incoming)
                install(old, saved)
                return nil, reason
            end
        end
        if media then hardware.replaceMedium(pc, disk)
        else hardware.replace(pc, index, fitted(index, part), disk) end
    end
    M.changed(box)
    if media then
        appearance(refresh(box), {before=inserted, play=mechanics.play,
            bag=inv, slot=from, id=old})
    else
        mechanics.play(box, "socket", choice and 1 or 0.93)
        appearance(refresh(box))
        interior.transfer(box, index, before, inv, from, old)
    end
    return true
end

-- Case ports are independent of the motherboard and floppy drive.
function M.flash(box, pid, port, insert, pc)
    local slot = usb.slot(port)
    if not slot or not M.valid(box) then return false end
    local bag, hand = player.get_inventory(pid)
    local src, from, dst, to = bag, hand, box.inv, slot
    if not insert then src, from, dst, to = dst, to, src, from end
    local id, n = inventory.get(src, from)
    if id == 0 or n ~= 1 or inventory.get(dst, to) ~= 0 then return false end
    if insert and not devices.prepare(id, bag, hand) then return false end
    inventory.move(src, from, dst, to)
    if inventory.get(dst, to) ~= id then return false end
    M.changed(box)
    if pc and pc.bus and pc.bus.usb then
        pc.bus:plug(port, devices.device(box, port))
    end
    mechanics.play(box, "socket", insert and 1.32 or 1.1, .72)
    interior.flash(box, port, insert, lit(box), id)
    return true
end

function M.broken(x, y, z)
    if not config.dropOnBreak then return M.remove(x, y, z) end
    local box = M.get(x, y, z)
    if not box then return end
    local drop = require("base:util").drop
    if box.layout.portable then
        drop({ x + 0.5, y + 0.5, z + 0.5 }, block.get_picking_item(box.id), 1,
            require("peka:notebook").packed(box))
        for i = 0, capacity - 1 do inventory.set(box.inv, i, 0, 0) end
        return M.remove(x, y, z)
    end
    local medium = bay.read(box)
    if medium then
        drop({ x + 0.5, y + 0.5, z + 0.5 }, item.index(medium.name), 1, medium.data)
        bay.write(box, nil)
    end
    for i = 1, capacity do
        local id, count = inventory.get(box.inv, i - 1)
        if id ~= 0 then
            local data = inventory.get_all_data(box.inv, i - 1)
            drop({ x + 0.5, y + 0.5, z + 0.5 }, id, count, data)
            inventory.set(box.inv, i - 1, 0, 0)
        end
    end
    -- Placing a case again must not grant a second set of parts.
    drop({ x + 0.5, y + 0.5, z + 0.5 }, block.get_picking_item(box.id), 1, { ["peka:empty"] = true })
    M.remove(x,y,z)
end

function M.remove(x, y, z)
    local key = M.key(x, y, z)
    mechanics.remove(key)
    interior.remove(key)
end

function M.clear()
    lights = {}
    interior.clear()
end

return M

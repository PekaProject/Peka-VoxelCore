-- У переносного ПК временный инвентарь. Его номер при первом включении
-- становится номером устройства в мире и сохраняется при смене слота.
local chassis = require("peka:chassis")
local terminal = require("peka:terminal")
local mechanics = require("peka:mechanics")
local capacity = #chassis.hardware.slots + require("peka:usb").count
local handheld = {}
local active

function handheld.contents(box)
    local data = { serial = box.serial }
    for i = 0, capacity - 1 do
        local id = inventory.get(box.inv, i)
        if id ~= 0 then
            data["s" .. i] = { name = item.name(id), data = inventory.get_all_data(box.inv, i) }
        end
    end
    return data
end

-- Порядок предметов при загрузке паков может измениться. Проверяем имена до переноса.
function handheld.selected(pid, name, key)
    local bag, slot = player.get_inventory(pid)
    local id, count = inventory.get(bag, slot)
    if count ~= 1 or id ~= item.index(name) then return end
    local data = inventory.get_data(bag, slot, key)
    if data then
        if type(data) ~= "table" or type(data.serial) ~= "number" or data.serial < 1
            or data.serial % 1 ~= 0 then return end
        for i = 0, capacity - 1 do
            local part = data["s" .. i]
            if part then
                if type(part) ~= "table" or type(part.name) ~= "string" then return end
                local ok, index = pcall(item.index, part.name)
                if not ok or not index or index <= 0 then return end
            end
        end
    end
    return id, data, bag, slot
end

function handheld.restore(box, data)
    if data then
        box.serial = data.serial
        for i = 0, capacity - 1 do
            local part = data["s" .. i]
            if part then inventory.set(box.inv, i, item.index(part.name), 1, part.data)
            else inventory.set(box.inv, i, 0, 0) end
        end
    end
    chassis.assemble(box, not data)
end

function handheld.held()
    if active and active.hand.open then return active end
end

function handheld.release(serial)
    if active and active.hand.open then return false end
    if active and active.serial == serial then return handheld.close() end
    return true
end

function handheld.use(pid, name, key, blockId, device)
    if require("peka:multiplayer").transport then return nil, "Устройство доступно в одиночной игре" end
    if not hud or hud.is_inventory_open() then return end
    local itemId, data, bag, slot = handheld.selected(pid, name, key)
    if not itemId then return end
    if active and (not data or data.serial ~= active.serial or device ~= active.device) then
        local ok, reason = handheld.close()
        if not ok then return nil, reason end
    end
    if not active then
        local layout = device and device.layout or chassis.style(blockId).layout
        local inv = inventory.create(capacity)
        local x, y, z = player.get_pos(pid)
        local box = {
            x = math.floor(x), y = math.floor(y), z = math.floor(z), id = blockId,
            inv = inv, serial = inv, key = "hand/" .. inv, parts = {}, layout = layout,
            open = false, hand = {}, device = device
        }
        local function matches(i)
            if inventory.get(bag, i) ~= itemId then return false end
            local record = inventory.get_data(bag, i, key)
            return record and record.serial == box.serial
        end
        function box.hand.valid()
            if active ~= box or player.get_inventory(pid) ~= bag then return false end
            if matches(slot) then return true end
            -- После отказа записи игрок мог переложить предмет в другой слот.
            for i = 0, inventory.size(bag) - 1 do
                if matches(i) then slot = i return true end
            end
            return false
        end
        function box.hand.sync()
            if box.hand.valid() then inventory.set_data(bag, slot, key, handheld.contents(box)) end
        end
        if device and not data then
            local ok, ready, reason = pcall(device.prepare, box)
            if not ok or not ready then
                inventory.remove(inv)
                return nil, ok and reason or tostring(ready)
            end
        else
            handheld.restore(box, data)
        end
        inventory.set_data(bag, slot, key, handheld.contents(box))
        if not matches(slot) then
            inventory.remove(inv)
            return nil, "Не удалось записать состояние предмета"
        end
        active = box
    end
    if not active.hand.valid() then return end
    active.hand.open = true
    if not device then mechanics.play(active, "latch", 1.12) end
    hud.show_overlay("peka:display", false, {active.x, active.y, active.z, 0, 0, 0, 0, 7})
    return true
end

function handheld.close()
    local box = active
    if not box then return true end
    box.hand.open = false
    box.hand.sync()
    local ok, reason = terminal.fold(box)
    if not ok then
        print("Peka", box.layout.title, "Оставлен в памяти", reason)
        time.post_runnable(function()
            if active == box and not box.hand.open then
                gui.alert(box.layout.title .. " не перешёл в сон. " .. reason ..
                    "\nСеанс остался в памяти. Откройте устройство в руках и повторите попытку.")
            end
        end)
        return nil, reason
    end
    inventory.remove(box.inv)
    if not box.device then mechanics.play(box, "latch", .90) end
    active = nil
    return true
end

function handheld.reset()
    active = nil
end

return handheld

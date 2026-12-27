-- Содержимое переносится вместе с предметом, а диски и снимок остаются в мире.
local chassis = require("peka:chassis")
local terminal = require("peka:terminal")
local monitors = require("peka:monitors")
local mechanics = require("peka:mechanics")
local hinge = require("peka:hinge")
local key = "peka:notebook"
local capacity = #chassis.hardware.slots + require("peka:usb").count
local notebook = {}
local active

local function contents(box)
    local data = { serial = box.serial }
    for i = 0, capacity - 1 do
        local id = inventory.get(box.inv, i)
        if id ~= 0 then
            data["s" .. i] = { name = item.name(id), data = inventory.get_all_data(box.inv, i) }
        end
    end
    return data
end

function notebook.packed(box)
    return { [key] = contents(box) }
end

-- Порядок предметов при загрузке паков может измениться. Проверяем имена до переноса.
local function selected(pid)
    local bag, slot = player.get_inventory(pid)
    local id, count = inventory.get(bag, slot)
    if count ~= 1 or id ~= item.index("peka:n12.item") then return end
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
    return block.index("peka:n12"), data, bag, slot, id
end

local function restore(box, data)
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

-- ПКМ по столу. Движок списывает обычный предмет до on_placed, когда его
-- метаданные уже недоступны. Ноутбук списываем после установки, даже в Creative.
function notebook.place(x, y, z, pid, normal)
    if normal[2] ~= 1 or (active and active.hand.open) then return end
    y = y + 1
    if block.get(x, y, z) ~= 0 or #entities.get_all_in_box({x+.02, y, z+.02}, {.96, .91, .96}) > 0 then return end
    local id, data, bag, slot = selected(pid)
    if not id then return end
    if active and data and active.serial == data.serial then
        if not notebook.close() then return end
        data = inventory.get_data(bag, slot, key)
    end
    local camera = vc.is_client() and cameras.get(player.get_camera(pid))
    local front = camera and camera:get_front() or {0, 0, -1}
    local rotation, best = 0, 1
    for i = 0, 3 do
        local dx, _, dz = block.get_Z(id, i)
        local d = dx * front[1] + dz * front[3]
        if d < best then rotation, best = i, d end
    end
    block.place(x, y, z, id, rotation, pid)
    local box = chassis.get(x, y, z)
    if not box or box.id ~= id then return end
    if data then
        restore(box, data)
        block.set_field(x, y, z, "serial", box.serial)
        chassis.changed(box)
        chassis.present(x, y, z)
    end
    inventory.set(bag, slot, 0, 0)
    return box
end

local function ready(box)
    return box.layout.portable and not box.hand and not hinge.busy(box.key) and chassis.valid(box)
end

function notebook.take(box, pid)
    if not box.folded or not ready(box) then return end
    local bag, slot = player.get_inventory(pid)
    if inventory.get(bag, slot) ~= 0 then slot = inventory.find_by_item(bag, 0) end
    if not slot or slot < 0 or slot >= inventory.size(bag) then return nil, "Нет свободного места" end
    local id = block.get_picking_item(box.id)
    inventory.set(bag, slot, id, 1, notebook.packed(box))
    local saved = inventory.get_data(bag, slot, key)
    if not saved or saved.serial ~= box.serial then
        inventory.set(bag, slot, 0, 0)
        return nil, "Не удалось забрать ноутбук"
    end
    local x, y, z = box.x, box.y, box.z
    block.set(x, y, z, 0, 0)
    if block.get(x, y, z) ~= 0 then
        inventory.set(bag, slot, 0, 0)
        return nil, "Не удалось забрать ноутбук"
    end
    inventory.remove(box.inv)
    chassis.remove(x, y, z)
    monitors.mark(x, y, z)
    require("peka:ethernet").mark(x, y, z)
    mechanics.play(box, "socket", .85)
    return true
end

function notebook.toggle(box)
    if not ready(box) then return end
    if not box.folded then
        local ok, reason = terminal.fold(box)
        if not ok then return nil, reason end
    end
    -- В VoxelCore у блока неизменяемые границы выбора. Меняем только форму,
    -- сохраняя тот же инвентарь, поворот и номер ноутбука.
    local x, y, z = box.x, box.y, box.z
    local id = block.index(box.folded and "peka:n12_open" or "peka:n12")
    block.set(x, y, z, id, block.get_states(x, y, z), true)
    if block.get(x, y, z) ~= id then return nil, "Крышка недоступна" end
    inventory.bind_block(box.inv, x, y, z)
    box.id, box.folded = id, not box.folded
    block.set_field(x, y, z, "serial", box.serial)
    chassis.changed(box)
    if vc.is_client() then require("peka:interior").turn(box) end
    monitors.mark(box.x, box.y, box.z)
    if not box.folded then
        mechanics.play(box, "latch", 1.12)
        if terminal.asleep(box) then return terminal.start(box) end
    end
    return true
end

-- В руках у ноутбука временный инвентарь, без невидимого блока под игроком.
function notebook.held()
    if active and active.hand.open then return active end
end

function notebook.use(pid)
    if not hud or hud.is_inventory_open() then return end
    local id, data, bag, slot, itemId = selected(pid)
    if not id then return end
    if active and (not data or data.serial ~= active.serial) and not notebook.close() then return end
    if not active then
        local style = chassis.style(id)
        local inv = inventory.create(capacity)
        local x, y, z = player.get_pos(pid)
        local box = {
            x = math.floor(x), y = math.floor(y), z = math.floor(z), id = id,
            inv = inv, serial = inv, key = "hand/" .. inv, parts = {}, layout = style.layout,
            open = false, hand = {}
        }
        restore(box, data)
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
            if box.hand.valid() then inventory.set_data(bag, slot, key, contents(box)) end
        end
        inventory.set_data(bag, slot, key, contents(box))
        active = box
    end
    if not active.hand.valid() then return end
    active.hand.open = true
    mechanics.play(active, "latch", 1.12)
    hud.show_overlay("peka:display", false, {active.x, active.y, active.z, 0, 0, 0, 0, 7})
    return true
end

function notebook.close()
    local box = active
    if not box then return true end
    box.hand.open = false
    box.hand.sync()
    local ok, reason = terminal.fold(box)
    if not ok then
        print("Peka", "Ноутбук остался в памяти", reason)
        time.post_runnable(function()
            if active == box and not box.hand.open then
                gui.alert("Ноутбук не перешёл в сон. " .. reason ..
                    "\nСеанс остался в памяти. Откройте ноутбук в руках и повторите попытку.")
            end
        end)
        return nil, reason
    end
    inventory.remove(box.inv)
    mechanics.play(box, "latch", .90)
    active = nil
    return true
end

function notebook.reset()
    active = nil
end

return notebook

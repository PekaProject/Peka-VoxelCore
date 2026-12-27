-- Содержимое переносится вместе с предметом, а диски и снимок остаются в мире.
local chassis = require("peka:chassis")
local terminal = require("peka:terminal")
local monitors = require("peka:monitors")
local mechanics = require("peka:mechanics")
local hinge = require("peka:hinge")
local key = "peka:notebook"
local handheld = require("peka:handheld")
local notebook = {}
local name = "peka:n12.item"

function notebook.packed(box)
    return { [key] = handheld.contents(box) }
end

-- ПКМ по столу. Движок списывает обычный предмет до on_placed, когда его
-- метаданные уже недоступны. Ноутбук списываем после установки, даже в Creative.
function notebook.place(x, y, z, pid, normal)
    if normal[2] ~= 1 or handheld.held() then return end
    y = y + 1
    if block.get(x, y, z) ~= 0 or #entities.get_all_in_box({x+.02, y, z+.02}, {.96, .91, .96}) > 0 then return end
    local itemId, data, bag, slot = handheld.selected(pid, name, key)
    if not itemId then return end
    if data then
        if not handheld.release(data.serial) then return end
        data = inventory.get_data(bag, slot, key)
    end
    local id = block.index("peka:n12")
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
        handheld.restore(box, data)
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

function notebook.held()
    local box = handheld.held()
    if box and not box.device then return box end
end

function notebook.use(pid)
    return handheld.use(pid, name, key, block.index("peka:n12"))
end

return notebook

local chassis = require("peka:chassis")
local terminal = require("peka:terminal")
local handheld = require("peka:handheld")
local mechanics = require("peka:mechanics")
local carry = {}
local key = "peka:case"

function carry.take(box, pid)
    if box.remote or box.hand or box.layout.portable or not chassis.valid(box) then return end
    local current = chassis.get(box.x, box.y, box.z)
    if not current or current.inv ~= box.inv or current.open then return end
    if terminal.powered(current) or terminal.asleep(current) then return end
    local bag, slot = player.get_inventory(pid)
    if inventory.get(bag, slot) ~= 0 then return end
    local data = handheld.contents(current)
    data.serial = current.inv
    local id = block.get_picking_item(current.id)
    inventory.set(bag, slot, id, 1, {[key] = data})
    local saved = inventory.get_data(bag, slot, key)
    if not saved or saved.serial ~= current.inv then
        inventory.set(bag, slot, 0, 0)
        return
    end
    -- Replacement notifies the neighbours and the server without invoking the loot handler.
    block.place(box.x, box.y, box.z, 0, 0, pid)
    if block.get(box.x, box.y, box.z) ~= 0 then
        inventory.set(bag, slot, 0, 0)
        return
    end
    inventory.remove(current.inv)
    mechanics.play(box, "latch", .82)
    return true
end

function carry.place(x, y, z, pid, rotation, expected, empty)
    if block.get(x, y, z) ~= 0 or rotation < 0 or rotation > 3 then return end
    if block.get(x, y-1, z) <= 0 and block.get(x, y+1, z) <= 0 and
        block.get(x-1, y, z) <= 0 and block.get(x+1, y, z) <= 0 and
        block.get(x, y, z-1) <= 0 and block.get(x, y, z+1) <= 0 then return end
    if #entities.get_all_in_box({x+.02, y, z+.02}, {.96, .99, .96}) > 0 then return end
    local bag, slot = player.get_inventory(pid)
    local id = inventory.get(bag, slot)
    if id == 0 or expected and id ~= expected then return end
    local blockId = chassis.caseBlock(id)
    if not blockId or block.get_picking_item(blockId) ~= id then return end
    local valid, data = handheld.selected(pid, item.name(id), key)
    if not valid then return end
    local shell = inventory.get_data(bag, slot, "peka:empty")
    local state = (data or shell or empty) and chassis.emptyState or 0
    block.place(x, y, z, blockId, state + rotation, pid)
    local box = chassis.get(x, y, z)
    if not box or box.id ~= blockId then return end
    if data then
        handheld.restore(box, data)
        block.set_user_bits(x, y, z, 0, 1, 0)
        box.open = false
        chassis.changed(box)
        chassis.present(x, y, z)
    end
    if data or shell or not player.is_infinite_items(pid) then inventory.set(bag, slot, 0, 0) end
    mechanics.play(box, "socket", .85)
    return box
end

function carry.request(pid, x, y, z, normal, empty)
    local bag, slot = player.get_inventory(pid)
    local id = inventory.get(bag, slot)
    local blockId = chassis.caseBlock(id)
    if not blockId then return end
    local front = require("peka:front")
    local multiplayer = require("peka:multiplayer")
    if front.busy() or multiplayer.server then return true end
    x, y, z = x + normal[1], y + normal[2], z + normal[3]
    local rotation = handheld.rotation(pid, blockId)
    front.latch()
    if multiplayer.client then
        return multiplayer.client:interact(x, y, z, (empty and "empty" or "place") .. rotation)
    end
    carry.place(x, y, z, pid, rotation, id, empty)
    return true
end

return carry

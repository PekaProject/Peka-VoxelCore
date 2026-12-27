local chassis = require("peka:chassis")

function on_use_on_block(x, y, z, pid)
    local bag, slot = player.get_inventory(pid)
    if inventory.get_data(bag, slot, "peka:empty") then
        local id = inventory.get(bag, slot)
        chassis.emptyItem(pid, item.placing_block(id))
    end
    return false
end

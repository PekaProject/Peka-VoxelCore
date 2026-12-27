-- В приводе хранится сам предмет носителя. Числовые ID действуют только в текущем мире.
local bay = { slot = require("machine.hardware").bay - 1 }
local key = "peka:inserted"

function bay.read(box)
    if box.remote then return box.medium end
    return inventory.get_data(box.inv, bay.slot, key)
end

function bay.write(box, medium)
    inventory.set_data(box.inv, bay.slot, key, medium)
end

function bay.get(box, field)
    local medium = bay.read(box)
    if medium and medium.data then return medium.data[field] end
end

function bay.set(box, field, value)
    local medium = assert(bay.read(box))
    medium.data = medium.data or {}
    medium.data[field] = value
    bay.write(box, medium)
end

return bay

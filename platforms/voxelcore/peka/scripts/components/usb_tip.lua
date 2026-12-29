-- Only the exposed tip has a hitbox. The item stays in the computer's inventory.
function on_used(pid)
    local front = require("peka:front")
    if front.busy() then return end
    local box = require("peka:chassis").get(ARGS.x, ARGS.y, ARGS.z)
    if not box or box.inv ~= ARGS.inv or box.folded or require("peka:hinge").busy(box.key) then return end
    local bag, slot = player.get_inventory(pid)
    if inventory.get(bag, slot) ~= 0 then return end
    front.latch()
    require("peka:terminal").flash(box, pid, ARGS.port, false)
end

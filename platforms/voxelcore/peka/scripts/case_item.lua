local carry = require("peka:carry")

function on_use_on_block(x, y, z, pid, normal)
    return carry.request(pid, x, y, z, normal, false)
end

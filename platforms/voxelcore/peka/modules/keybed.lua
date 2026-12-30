local monitors = require("peka:monitors")
local multiplayer = require("peka:multiplayer")
local keymap = require("voxelcore.peka.modules.keymap")
local M = {}
local boards, indices = {}, nil
local nextScan = 0

local function layout(rig)
    indices = {}
    for bank, names in ipairs(keymap.banks) do
        local group = {}
        for i, name in ipairs(names) do
            local index = rig:index(name)
            if index then group[2^(i-1)] = index end
        end
        indices[bank-1] = group
    end
end

local function create(p, dark)
    local x,y,z = p.x,p.y,p.z
    local e = entities.spawn("peka:keybed", {x+.5,y+.5,z+.5})
    local rig = e.skeleton
    rig:set_interpolated(false)
    local u,_,v = block.get_X(x,y,z)
    local w,_,t = block.get_Z(x,y,z)
    rig:set_matrix(0,{u,0,v,0, 0,1,0,0, w,0,t,0, 0,0,0,1})
    rig:set_texture("$caps", dark and "blocks:peka_keys_t" or "blocks:peka_keys")
    rig:set_texture("$plastic", dark and "blocks:peka_graphite" or "blocks:peka_stone")
    if not indices then layout(rig) end
    return { entity=e, keys={}, motion={}, p=p, rotation=block.get_rotation(x,y,z), dark=dark }
end

local function update(b, now)
    local rig = b.entity.skeleton
    local pc = b.pc
    local lamps = pc and pc.locks or 0
    if multiplayer.client then
        local state = multiplayer.client.nodes[b.p.key]
        lamps = state and state.locks or 0
    end
    if lamps ~= b.lamps then
        rig:set_visible(rig:index("caps"), lamps%2 == 1)
        rig:set_visible(rig:index("num"), lamps >= 2)
        b.lamps = lamps
    end
    -- Only the operator sees the individual keys. Other clients receive the lock LEDs.
    local state = pc and pc.inputKeyboard == b.p.key and pc.keyboardState
    for bank = 0, 3 do
        local mask = state and state[bank].mask or 0
        local prev = b.keys[bank] or 0
        if prev ~= mask then
            b.keys[bank] = mask
            local changed = bit.bxor(prev, mask)
            for bitmask, index in pairs(indices[bank]) do
                if bit.band(changed, bitmask) ~= 0 then
                    local m = b.motion[index]
                    if bit.band(mask, bitmask) ~= 0 then
                        b.motion[index] = { start=now }
                    elseif m then m.up = math.max(now, m.start+.07) end
                end
            end
        end
    end
    for i, m in pairs(b.motion) do
        local depth = math.min(1, (now-m.start)/.035)
        if m.up then depth = math.max(0, math.min(depth, 1-(now-m.up)/.065)) end
        if m.depth ~= depth then
            local shade = 1 - .2*depth
            rig:set_matrix(i,{1,0,0,0, 0,1,0,0, 0,0,1,0, 0,-.8*depth/64,0,1})
            rig:set_color({shade,shade,shade}, i)
            m.depth = depth
        end
        if m.up and depth == 0 then b.motion[i] = nil end
    end
end

local function remove(key,b)
    if entities.exists(b.entity:get_uid()) then b.entity:despawn() end
    boards[key] = nil
end

-- Far keyboards keep the baked keys from the block model.
local function scan(now)
    local x,y,z = player.get_pos(hud.get_player())
    if not x then return end
    monitors.nearby(x,z,5,function(p,g)
        if p.kind ~= "keyboard" or (x-p.x-.5)^2+(y-p.y-.5)^2+(z-p.z-.5)^2 > 25 then return end
        local id = block.get(p.x,p.y,p.z)
        local dark = id == block.index("peka:keyboard_t")
        if not dark and id ~= block.index("peka:keyboard") then return end
        local b = boards[p.key]
        if b and (b.dark ~= dark or b.rotation ~= block.get_rotation(p.x,p.y,p.z)
                or not entities.exists(b.entity:get_uid())) then
            remove(p.key,b)
            b = nil
        end
        if not b then
            b = create(p, dark)
            boards[p.key] = b
        end
        b.seen = now
        b.pc = monitors.signal(g)
    end)
    for k,b in pairs(boards) do
        if b.seen ~= now then remove(k,b) end
    end
end

function M.tick()
    local now = time.precise_time()
    if now >= nextScan then
        scan(now)
        nextScan = now+.16
    end
    for k,b in pairs(boards) do
        if entities.exists(b.entity:get_uid()) then update(b,now)
        else boards[k] = nil end
    end
end

function M.clear()
    for k,b in pairs(boards) do remove(k,b) end
    nextScan = 0
end

return M

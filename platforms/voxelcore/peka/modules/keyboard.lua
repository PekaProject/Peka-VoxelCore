local keymap=require("voxelcore.peka.modules.keymap")
local banks={}

-- Headless VoxelCore leaves the letter and function key table empty.
local keycode=vc and not vc.is_headless() and input.keycode
for index,names in ipairs(keymap.banks) do
    local keys={}
    banks[index]=keys
    for i,name in ipairs(names) do
        keys[i]=(not keycode or keycode(name)>=0) and "key:"..name or false
    end
end

local function read(pressed,reserved,bank)
    local mask=0
    for i,name in ipairs(banks[bank]) do
        if name and name~=reserved and pressed(name) then mask=mask+2^(i-1) end
    end
    return mask
end

return function(pressed,reserved,pc)
    local first
    for bank=1,#banks do
        local mask=read(pressed,reserved,bank)
        if pc then
            keymap.indicators(pc,bank-1,mask)
            pc:keyboard(mask,bank-1)
        elseif mask~=0 then return mask end
        if bank==1 then first=mask end
    end
    return first
end

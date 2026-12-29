-- Write indices and RGBA colors into host buffers. VoxelCore starts at 1 and LuaJIT FFI starts at
-- 0.
local binary = require("peka:multiplayer/wire")
local M = { span = 16 }

-- Compact dirty strips in place. The one-byte block map compresses well with the pixels.
function M.differences(pixels, old, base, mask, blocks, checkpoint, job)
    local span, n = M.span, 0
    for i = base, base + blocks - 1 do
        if checkpoint and i % 2048 == 0 then checkpoint(job) end
        local first = (i - base) * span + base
        local changed = false
        for j = first, first + span - 1 do
            if pixels[j] ~= old[j] then changed = true break end
        end
        mask[i] = changed and 1 or 0
        if changed then
            if n + base ~= first then
                for j = 0, span - 1 do pixels[n + base + j] = pixels[first + j] end
            end
            n = n + span
        end
    end
    return n
end

function M.encode(pixels, first, n, colors, indices, checkpoint, job)
    local ids, count = {}, 0
    for i = first, first + n - 1 do
        if checkpoint and i % 32768 == 0 then checkpoint(job) end
        local c = pixels[i]
        local index = ids[c]
        if not index then
            if count == 256 then return end
            index = count
            ids[c], colors[first + index] = index, c
            count = count + 1
        end
        indices[i] = index
    end
    return count
end

function M.expand(data, count, n, memory)
    if count < 1 or count > 256 or #data ~= n + 4 * count then return end
    local owner = memory and memory.allocate(n * 4)
    local words, base
    if owner and memory.words then words, base = memory.words(owner) end
    local colors, out = {}, words or {}
    for i = 0, count - 1 do
        local offset = 4 * i + 1
        colors[i] = words and bit.tobit(binary.long(data, offset)) or data:sub(offset, offset + 3)
    end
    local first = base or 1
    for i = 0, n - 1 do
        local c = colors[data:byte(4 * count + i + 1)]
        if not c then return end
        out[first + i] = c
    end
    if words then return memory.read(owner, 0, n * 4) end
    return table.concat(out)
end

return M

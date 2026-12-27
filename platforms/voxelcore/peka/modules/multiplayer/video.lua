-- Транспорт видит только опубликованный RGBA. Буфер и палитра гостя
-- могут измениться сразу после вывода, пока предыдущий кадр ещё в пути.
local wire = require("peka:multiplayer/wire")
local modes = require("machine.video")
local colors8 = require("peka:multiplayer/palette")
local memory = require("peka:memory")
local M = { limit = 2700000 }
local span = colors8.span
local blockSize = 32768

local function checkpoint(job)
    if job and time.precise_time() >= job.deadline then coroutine.yield() end
end

local function bytes(t, n)
    if n == #t then return Bytearray_as_string(t) end
    return Bytearray_as_string(t:slice(1, n))
end

-- Пропускаем одинаковые полосы по 16 пикселей. В карте один байт на
-- полосу, серии нулей и единиц хорошо сжимаются вместе с пикселями.
local function differences(frame, previous, job)
    if not previous then return "", I32view(Bytearray(frame)), #frame / 4 end
    local pixels, old = I32view(Bytearray(frame)), I32view(Bytearray(previous))
    local mask = Bytearray(#frame / (4 * span))
    local n = colors8.differences(pixels, old, 1, mask, #mask, checkpoint, job)
    return Bytearray_as_string(mask), pixels, n
end

-- Палитра локальна для посылки. При 257-м цвете сохраняем исходные
-- пиксели без округления. Это работает и для 3D, и для рабочего стола.
local function palette(pixels, n, job)
    if n < 8 then return end
    local colors = I32view(Bytearray(1024))
    local indices = Bytearray(n)
    local count = colors8.encode(pixels, 1, n, colors, indices, checkpoint, job)
    if not count then return end
    return count, bytes(colors.bytes, count * 4) .. Bytearray_as_string(indices)
end

-- Один вызов gzip нельзя прервать. Делим большие кадры до сжатия,
-- чтобы отдать управление серверу между блоками.
local function compress(raw, job)
    if #raw < 128 then return raw, 0 end
    local parts = {}
    for pos = 1, #raw, blockSize do
        checkpoint(job)
        local part = raw:sub(pos, pos + blockSize - 1)
        local packed = compression.encode(Bytearray(part))
        local smaller = #packed < #part
        if #raw <= blockSize then
            if smaller then return Bytearray_as_string(packed), 1 end
            return raw, 0
        end
        parts[#parts + 1] = wire.half(smaller and #packed or 0)
        parts[#parts + 1] = smaller and Bytearray_as_string(packed) or part
    end
    return wire.word(#raw) .. table.concat(parts), 2
end

function M.encode(frame, w, h, previous, job)
    assert(modes.valid(w, h) and #frame == w * h * 4)
    if previous == frame then return end
    local mask, pixels, n = differences(frame, previous, job)
    local count, data = palette(pixels, n, job)
    local raw = mask .. (data or bytes(pixels.bytes, n * 4))
    local packed, kind = compress(raw, job)
    return wire.half(w) .. wire.half(h) .. wire.half(count or 0) .. string.char(kind) .. packed
end

local function inflate(s, limit)
    -- VoxelCore выделяет память сразу по последним четырём байтам gzip.
    if #s < 18 or s:sub(1, 3) ~= "\31\139\8" then return end
    local size = wire.long(s, #s - 3)
    if size == 0 or size > limit then return end
    local ok, data = pcall(compression.decode, Bytearray(s))
    if ok and data and #data == size then return Bytearray_as_string(data) end
end

local function blocks(s, limit)
    if #s < 6 then return end
    local length = wire.long(s, 1)
    if length <= blockSize or length > limit then return end
    local parts, pos = {}, 5
    for i = 1, length, blockSize do
        if pos + 1 > #s then return end
        local size = wire.short(s, pos)
        local want = math.min(length - i + 1, blockSize)
        if size >= want then return end
        local n = size > 0 and size or want
        local part = s:sub(pos + 2, pos + n + 1)
        if size > 0 then part = inflate(part, want) end
        if not part or #part ~= want then return end
        parts[#parts + 1] = part
        pos = pos + n + 2
    end
    if pos == #s + 1 then return table.concat(parts) end
end

function M.decode(data, base)
    if #data <= 7 or #data > M.limit then return end
    local w, h, count, kind = wire.short(data, 1), wire.short(data, 3), wire.short(data, 5), data:byte(7)
    if count > 256 or kind > 2 or not modes.valid(w, h) then return end
    if base and (base.w ~= w or base.h ~= h or #base.frame ~= w * h * 4) then return end
    local strips = base and w * h / span or 0
    local stride = count > 0 and 1 or 4
    local start = strips + count * 4
    local limit = start + w * h * stride
    local raw = data:sub(8)
    if kind == 1 then raw = inflate(raw, math.min(limit, blockSize)) end
    if kind == 2 then raw = blocks(raw, limit) end
    if not raw or #raw > limit or #raw <= start then return end
    local n = w * h
    if base then
        n = 0
        for i = 1, strips do
            local flag = raw:byte(i)
            if flag > 1 then return end
            n = n + flag * span
        end
    end
    if #raw ~= start + n * stride then return end
    local body = raw:sub(strips + 1)
    if count > 0 then
        body = colors8.expand(body, count, n, memory)
        if not body then return end
    end
    if not base then return body, w, h end
    local out, patch = I32view(Bytearray(base.frame)), I32view(Bytearray(body))
    local offset = 0
    for i = 1, strips do
        if raw:byte(i) == 1 then
            local dest = (i - 1) * span
            for j = 1, span do out[dest + j] = patch[offset + j] end
            offset = offset + span
        end
    end
    return Bytearray_as_string(out.bytes), w, h
end

return M

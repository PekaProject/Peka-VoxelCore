-- Each packet starts with a version and opcode. b/h/u are unsigned 8/16/32-bit fields, i is a
-- signed coordinate and s consumes the remaining bytes.
local M = { version = 3, chunk = 24576, up = 2048, down = 24640 }

local requests = {
    H = "u",                -- Connection ID, zero after state loss
    O = "iiibu",            -- Block, action, held item
    D = "iiibb",            -- Physical display, control and value
    W = "biiihh",           -- Wall release, left, right or drag, tile and point on its face
    T = "iiiiiib",          -- Peripheral, D-Link source, output (2 restores automatic selection)
    X = "u",                -- Close session
    C = "uubbhu",           -- Session, revision, command, port, player slot, item
    L = "uubbs",            -- LAN settings, name length, keep password
    I = "ubuuuubs",         -- Session, buttons, four key banks, pointer, text
    A = "uuu",              -- Stream, frame, bytes received (zero requests a full frame)
    J = "u"                 -- Audio block received
}

local replies = {
    h = "u",
    x = "us",               -- Session ended or denied
    c = "uuiiibbs",         -- Session, revision, case, state, background mode, parts, medium, message
    l = "uuiiibs",          -- Router without password or external addresses
    d = "uiiibiiib",        -- Session, case, output, interaction point, mode
    m = "ubbb",             -- Session, permissions, keyboard mode, mouse, speed
    r = "ubbbbus",          -- Session, width, height, cursor hotspot, offset, RGBA
    v = "uiiib",            -- Start video stream for output
    f = "uuuuus",           -- Stream, frame, base, offset, length, fragment
    e = "u",                -- End stream
    j = "uuhbs",            -- Session (zero for world), block, rate, volume, stereo PCM
    p = "iiibs",            -- Case appearance and installed parts
    g = "iiibbiiibbb"       -- Output, mute, source (Y+1), off/LED flags, brightness and volume
}

M.dials = { "power", "brightness", "volume", "output" }

M.open = {
    use = 0, case = 1, monitor = 2, switch = 3, cover = 4, drive = 5,
    power = 6, force = 7, reset = 8, usb1 = 9, usb2 = 10, router = 11
}
for i = 1, 8 do M.open["slot" .. i] = 11 + i end
M.open.pickup = M.open.slot8 + 1
for i = 0, 3 do M.open["place" .. i] = M.open.pickup + 1 + i end
for i = 0, 3 do M.open["empty" .. i] = M.open.place3 + 1 + i end
for i = 0, 5 do M.open["lay" .. i] = M.open.empty3 + 1 + i end
M.open.cut1, M.open.cut2 = M.open.lay5 + 1, M.open.lay5 + 2
M.open.resetUp = M.open.cut2 + 1
M.command = { start = 1, stop = 2, cover = 3, background = 4, exchange = 5, display = 6 }

local char, floor = string.char, math.floor
local function half(n)
    return char(n % 256, floor(n / 256) % 256)
end
local function word(n)
    return half(n) .. half(floor(n / 65536))
end
M.half, M.word = half, word

function M.short(s, i)
    local a, b = s:byte(i, i + 1)
    return a + b * 256
end

function M.long(s, i)
    return M.short(s, i) + 65536 * M.short(s, i + 2)
end

-- Client strings reach world JSON and other players' screens. Reject truncated or overlong UTF-8,
-- surrogates and values above U+10FFFF.
function M.label(value)
    local left, lo, hi = 0, 128, 191
    for i = 1, #value do
        local b = value:byte(i)
        if left > 0 then
            if b < lo or b > hi then return false end
            left, lo, hi = left - 1, 128, 191
        elseif b < 32 or b == 127 then return false
        elseif b >= 128 then
            if b < 194 or b > 244 then return false end
            left = b < 224 and 1 or b < 240 and 2 or 3
            if b == 224 then lo = 160 elseif b == 240 then lo = 144 end
            if b == 237 then hi = 159 elseif b == 244 then hi = 143 end
        end
    end
    return left == 0
end

local lengths = { b = 1, h = 2, i = 4, u = 4 }
local function schema(fields)
    local size, rest = 2, false
    for i = 1, #fields do
        local f = fields:sub(i, i)
        if f == "s" then rest = true else size = size + lengths[f] end
    end
    return { fields = fields, size = size, rest = rest }
end
for _, group in ipairs({ requests, replies }) do
    for k, fields in pairs(group) do group[k] = schema(fields) end
end

function M.pack(code, ...)
    local spec = requests[code] or replies[code]
    local fields = spec.fields
    assert(#fields == select("#", ...))
    local parts = { char(M.version) .. code }
    for i = 1, #fields do
        local f, value = fields:sub(i, i), select(i, ...)
        parts[i + 1] = f == "s" and value or f == "b" and char(value) or f == "h" and half(value) or word(value)
    end
    local bytes = table.concat(parts)
    assert(#bytes <= (requests[code] and M.up or M.down))
    return bytes
end

-- Never load code or arbitrary tables from a packet.
function M.unpack(bytes, server)
    if type(bytes) ~= "string" or #bytes > (server and M.up or M.down) or bytes:byte(1) ~= M.version then return end
    local code = bytes:sub(2, 2)
    local spec = (server and requests or replies)[code]
    if not spec or #bytes < spec.size or (not spec.rest and #bytes ~= spec.size) then return end
    local values, pos = {}, 3
    for i = 1, #spec.fields do
        local f = spec.fields:sub(i, i)
        if f == "s" then
            values[i] = bytes:sub(pos)
        else
            local n = f == "b" and bytes:byte(pos) or f == "h" and M.short(bytes, pos) or M.long(bytes, pos)
            if f == "i" and n >= 2147483648 then n = n - 4294967296 end
            values[i], pos = n, pos + lengths[f]
        end
    end
    return code, unpack(values)
end

return M

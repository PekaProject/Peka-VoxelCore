-- Надёжный транспорт сохраняет порядок. До трёх коротких кадров могут
-- идти подряд, но суммарно не больше двух фрагментов без подтверждения.
local wire = require("peka:multiplayer/wire")
local video = require("peka:multiplayer/video")
local Tx, Rx = {}, {}
Tx.__index, Rx.__index = Tx, Rx
local M = {}

function M.sender(id, pc, head)
    return setmetatable({ id = id, pc = pc, head = head, seq = 0, next = 0, flight = 0, window = {} }, Tx)
end

function Tx:reset()
    self.pending, self.encoding, self.frame, self.base = nil, nil, nil, nil
    self.flight, self.next, self.window = 0, 0, {}
end

function Tx:ack(seq, offset)
    local f = self.window[1]
    if not f or seq ~= f.seq or offset > f.sent then return end
    if offset == 0 then
        self:reset()
    elseif offset > f.acked and (offset == f.size or offset % wire.chunk == 0) then
        self.flight = self.flight - (offset - f.acked)
        f.acked = offset
        if offset == f.size then table.remove(self.window, 1) end
    end
end

-- Зрители с одной базой делят кодирование кадра. Кэш живёт один проход
-- планировщика и не удерживает ни экраны, ни выключенные ПК.
function Tx:prepare(cache)
    local view = self.encoding
    if not view then
        local frame, _, w, h = self.pc:output(self.head)
        if not frame or (frame == self.frame and w == self.w and h == self.h) then return end
        local prev = self.w == w and self.h == h and self.frame or nil
        local output = self.head == 0 and self.pc or self.pc.card and self.pc.card[self.head]
        local views = cache[self.pc] or {}
        cache[self.pc] = views
        view = views[self.head]
        if output and output.delta and prev and prev == output.previous then
            view = { data = output.delta, frame = frame, w = w, h = h, prev = prev }
        elseif output and output.encoded then
            view = { data = output.encoded, frame = frame, w = w, h = h }
        elseif not view or view.prev ~= prev then
            view = { prev = prev, frame = frame, w = w, h = h }
            view.encode = coroutine.wrap(function() return video.encode(frame, w, h, prev, view) end)
            views[self.head] = view
        end
        self.encoding = view
    end
    if not view.data then
        view.deadline = cache.deadline or math.huge
        if time.precise_time() >= view.deadline then return end
        view.data = view.encode()
        if not view.data then return end
        view.encode = nil
    end
    self.encoding = nil
    self.seq = self.seq % 4294967295 + 1
    self.pending = {
        data = view.data, base = view.prev and self.base or 0, sent = 0, acked = 0,
        seq = self.seq, size = #view.data,
        frame = view.frame, w = view.w, h = view.h
    }
    self.window[#self.window + 1] = self.pending
end

function Tx:step(now, fps, budget, cache, send)
    if budget < 64 then return 0 end
    if not self.pending and #self.window < 3 and (self.encoding or now >= self.next) then
        if not self.encoding then self.next = now + 1 / fps end
        self:prepare(cache)
    end
    local f = self.pending
    if not f then return 0 end
    local used = 0
    while f.sent < #f.data and self.flight < 2 * wire.chunk and used + 22 < budget do
        local n = math.min(#f.data - f.sent, wire.chunk)
        if used + 22 + n > budget or self.flight + n > 2 * wire.chunk then break end
        local packet = wire.pack("f", self.id, self.seq, f.base, f.sent, #f.data, f.data:sub(f.sent + 1, f.sent + n))
        used, f.sent, self.flight = used + #packet, f.sent + n, self.flight + n
        send(packet)
        if self.pending ~= f then return used end
    end
    if f.sent == f.size then
        -- У клиента уже в очереди вся база для следующей дельты. Ждём
        -- только счётчики ACK, без копий промежуточных RGBA в окне.
        self.frame, self.w, self.h, self.base = f.frame, f.w, f.h, f.seq
        self.pending, f.data, f.frame = nil, nil, nil
    end
    return used
end

function M.receiver()
    return setmetatable({ seq = 0 }, Rx)
end

local function reject(self)
    self.pending = nil
    return 0
end

-- Сборка атомарна. Ошибка оставляет на стекле последний целый кадр.
function Rx:read(seq, base, offset, total, chunk)
    if seq == 0 or total > video.limit or #chunk == 0 or #chunk > wire.chunk
        or offset + #chunk > total or (base ~= 0 and base ~= self.seq) then return reject(self) end
    if offset == 0 then
        self.pending = { seq = seq, base = base, total = total, pos = 0, parts = {} }
    end
    local f = self.pending
    if not f or f.seq ~= seq or f.base ~= base or f.pos ~= offset or f.total ~= total
        or (#chunk < wire.chunk and offset + #chunk < total) then return reject(self) end
    f.parts[#f.parts + 1] = chunk
    f.pos = f.pos + #chunk
    if f.pos < total then return f.pos end
    self.pending = nil
    local frame, w, h = video.decode(table.concat(f.parts), base ~= 0 and self or nil)
    if not frame then return 0 end
    self.frame, self.w, self.h, self.seq = frame, w, h, seq
    return total, true
end

return M

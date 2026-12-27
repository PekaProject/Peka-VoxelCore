-- На выделенном сервере нет звукового устройства. Время платы задаёт
-- число воспроизведённых пар. Один микс получают все слушатели ПК.
local Sound = require("machine.sound")
local half = require("peka:multiplayer/wire").half
local M = { rate = 22050 }

local function mix(v, out, count, rate)
    local step = v.rate * v.pitch / rate
    local left, right = v.gain * math.min(1, 2 - v.pan), v.gain * math.min(1, v.pan)
    local pos, data = v.pos, v.data
    for i = 1, count * 2, 2 do
        local index = math.floor(pos)
        local a, b
        if data then
            if index >= #data then break end
            a = (data:byte(index + 1) - 128) * 256
            b = a
        else
            local block = v.queue[1]
            while block and index >= block.finish do
                table.remove(v.queue, 1)
                block = v.queue[1]
            end
            if not block then break end
            local j = (index - block.start) * 4
            local x, y, z, w = block.pcm:byte(j + 1, j + 4)
            a, b = x + 256 * (y < 128 and y or y - 256), z + 256 * (w < 128 and w or w - 256)
        end
        out[i], out[i + 1] = out[i] + a * left, out[i + 1] + b * right
        pos = pos + step
    end
    v.pos = math.min(pos, v.length)
end

function M.device(fm, clock)
    local output = { remote = true }
    local voices, serial, last = {}, 0, clock()
    local function add(rate, gain, pitch)
        serial = serial + 1
        local v = { rate = rate, gain = gain, pitch = pitch, pos = 0, length = 0, pan = 1 }
        voices[serial] = v
        return serial, v
    end
    function output.load(slot, rate, data) return { slot = slot, rate = rate, data = data } end
    function output.play(sample, gain, pitch)
        local id, v = add(sample.rate, gain, pitch)
        v.data, v.length, v.slot = sample.data, #sample.data, sample.slot
        return id
    end
    local function feeder(v)
        return function(data)
            local length = v.length + #data / 4
            v.queue[#v.queue + 1] = { start = v.length, finish = length, pcm = data }
            v.length = length
        end
    end
    function output.pcm(rate, initial, gain, raw)
        local id, v = add(rate, gain, 1)
        v.queue, v.raw = {}, raw
        local feed = feeder(v)
        feed(initial)
        return id, feed
    end
    if fm then output.stream = output.pcm end
    function output.stop(id) voices[id] = nil end
    function output.active(id) return voices[id] ~= nil end
    function output.time(id)
        local v = voices[id]
        return v and v.pos / v.rate or 0
    end
    function output.volume(id, gain) if voices[id] then voices[id].gain = gain end end
    function output.pan(id, pan) if voices[id] then voices[id].pan = pan / 127.5 end end
    function output.update(id, gain, pitch)
        if voices[id] then voices[id].gain, voices[id].pitch = gain, pitch end
    end
    function output.pause(id) if voices[id] then voices[id].paused = true end end
    function output.resume(id) if voices[id] then voices[id].paused = nil end end

    -- Обычная гибернация выключает источники хоста. Для точного повтора
    -- нужны также позиции ещё звучащих эффектов и остаток очереди PCM.
    function output.save(w, board)
        w:d(last)
        w:u(serial)
        local handles = {}
        for handle, slot in pairs(board.voices) do
            if voices[slot.id] then handles[#handles + 1] = handle end
        end
        table.sort(handles)
        w:u(#handles)
        for _, handle in ipairs(handles) do
            local slot = board.voices[handle]
            local v = voices[slot.id]
            w:u(handle)
            w:u(slot.id)
            w:u(slot.pan)
            w:d(slot.params)
            w:u(v.slot)
            w:d(v.pos)
            w:d(v.pan)
            w:d(v.gain)
            w:d(v.pitch)
        end
        local p = board.pcm
        w:bool(p)
        if not p then return end
        local v, queue = voices[p.id], {}
        for _, block in ipairs(v.queue) do
            local skip = math.max(0, math.floor(v.pos) - block.start)
            queue[#queue + 1] = block.pcm:sub(skip * 4 + 1)
        end
        w:u(p.id)
        w:u(v.rate)
        w:d(v.pos)
        w:d(v.gain)
        w:d(p.sent)
        w:str(table.concat(queue))
    end

    function output.restore(r, board)
        last, serial = r:number(), r:u()
        for _ = 1, r:u(32) do
            local handle, id = r:u(65535), r:u(serial)
            assert(handle > 0 and not board.voices[handle] and not voices[id])
            board.voices[handle] = { id = id, pan = r:u(255), params = r:number(-32768, 65535) }
            local slot = r:u(255)
            local sample = assert(board.bank[slot])
            voices[id] = {
                slot = slot, data = sample.data, length = #sample.data, rate = sample.rate,
                pos = r:number(0, #sample.data), pan = r:number(0, 2), gain = r:number(0, 1), pitch = r:number(0, 4)
            }
        end
        if not r:bool() then return end
        local id, rate, pos, gain, sent = r:u(serial), r:u(48000), r:number(), r:number(0, 1), r:number()
        local bytes = r:str(rate + 4)
        assert(not voices[id] and rate >= 4000 and #bytes == 4 * (sent - math.floor(pos)))
        local v = { rate = rate, pos = pos, gain = gain, length = math.floor(pos), pitch = 1, pan = 1, raw = true, queue = {} }
        voices[id] = v
        local feed = feeder(v)
        feed(bytes)
        board.pcm = { id = id, rate = rate, sent = sent, feed = feed }
    end

    function output.pull(now)
        local elapsed = now - last
        if elapsed < .02 then return end
        local id, first = next(voices)
        if not id then last = now return end
        -- Если гость уже смешал каналы, не удваиваем трафик повышением частоты.
        local rate = first.raw and not next(voices, id) and math.min(M.rate, first.rate) or M.rate
        local count = math.floor(math.min(.1, elapsed) * rate)
        last = elapsed > .1 and now or last + count / rate
        local out
        -- Порядок сложения не зависит от хеш-таблицы Lua.
        local ids = {}
        for key in pairs(voices) do ids[#ids + 1] = key end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local v = voices[id]
            if not v.paused and v.pos < v.length then
                if not out then
                    out = {}
                    for i = 1, count * 2 do out[i] = 0 end
                end
                mix(v, out, count, rate)
                if v.data and v.pos >= v.length then voices[id] = nil end
            end
        end
        if not out then return end
        for i = 1, count * 2 do
            local v = math.max(-32768, math.min(32767, out[i]))
            out[i] = half(v >= 0 and math.floor(v) or math.ceil(v))
        end
        return table.concat(out), rate
    end
    return Sound.new(output)
end

return M

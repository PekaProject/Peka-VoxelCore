-- Run without a transport pack or a second profile.
return function(lab)
    local wire = require("peka:multiplayer/wire")
    local video = require("peka:multiplayer/video")
    local stream = require("peka:multiplayer/stream")
    local input = require("peka:multiplayer/input")
    local audio = require("peka:multiplayer/audio")
    assert(not require("peka:multiplayer").transport)

    local open = wire.pack("O", -1, 25, -2147483648, wire.open.use, 7)
    local op, x, y, z, action, held = wire.unpack(open, true)
    assert(op == "O" and x == -1 and y == 25 and z == -2147483648 and action == 0 and held == 7)
    local _, finger, tx, ty, tz, u, v = wire.unpack(wire.pack("W", 2, -11, 12, 9, 65535, 0), true)
    assert(finger == 2 and tx == -11 and ty == 12 and tz == 9 and u == 65535 and v == 0)
    local _, _, _, _, _, _, _, _, _, lamps, light, volume =
        wire.unpack(wire.pack("g", 2, 1, 0, 0, 0, 0, 0, 0, 6, 20, 85))
    assert(lamps == 6 and light == 20 and volume == 85)
    local actions = {}
    for _, code in pairs(wire.open) do
        assert(not actions[code])
        actions[code] = true
        local _, _, _, _, received = wire.unpack(wire.pack("O", 0, 0, 0, code, 0), true)
        assert(received == code)
    end
    for i = 0, #open - 1 do assert(not wire.unpack(open:sub(1, i), true)) end
    assert(not wire.unpack(open) and not wire.unpack(open .. "x", true))
    assert(not wire.unpack(string.char(255) .. open:sub(2), true))
    assert(not wire.unpack(wire.pack("H", 0) .. string.rep("x", wire.up), true))
    assert(wire.label("D2 Сеть ☀ 𐀀") and wire.label(""))
    for _, s in ipairs({ "\0", "\192\175", "\237\160\128", "\244\144\128\128", "\226\130" }) do
        assert(not wire.label(s))
    end

    -- After a unilateral reset, a new handshake refreshes subscriptions on the same connection. A
    -- probe must preserve them.
    local link = { player = function() return 1 end }
    local host = require("peka:multiplayer/server").new(link)
    local client = require("peka:multiplayer/client").new(link)
    function link.send(peer, data) client:receive(data) end
    host:receive("peer", open)
    assert(not host.users.peer)
    host:receive("peer", wire.pack("H", 0))
    local u, connection = host.users.peer, client.connection
    assert(connection ~= 0 and connection == u.connection)
    u.known.test, u.reply = true, 0
    host:receive("peer", wire.pack("H", connection))
    assert(u.known.test and client.connection == connection)
    client:reset()
    u.reply = 0
    host:receive("peer", wire.pack("H", client.connection))
    assert(not u.known.test and client.connection ~= connection)
    -- The last reply arrived after the window closed.
    local function settings(id, revision)
        client:receive(wire.pack("l", id, revision, 0, 0, 0, 0, "LAN\0"))
    end
    settings(17, 1)
    assert(client.session.id == 17)
    client:close(true)
    settings(17, 2)
    assert(not client.session)
    settings(19, 1)
    assert(client.session.id == 19)
    client:close(true)

    -- An input burst must leave audio and video flowing.
    local acked
    u.streams[7] = { ack = function(_, seq, n) acked = seq == 4 and n == 16 end }
    u.audioSeq, u.tokens, u.received = 5, 0, lab.time()
    host:receive("peer", wire.pack("A", 7, 4, 16))
    host:receive("peer", wire.pack("J", 5))
    assert(acked and u.audioAck == 5 and u.tokens == 0)
    host:reset()
    assert(not next(host.users))

    -- Check every resolution and both encoders down to the last pixel.
    for _, size in ipairs(require("peka:machine/video").modes) do
        local w, h = unpack(size)
        local frame = string.rep("\0\128\255\14", w * h)
        local key = video.encode(frame, w, h)
        local image, a, b = video.decode(key)
        assert(image == frame and a == w and b == h)
        assert(not video.encode(frame, w, h, frame))
        local changed = frame:sub(1, -2) .. "\1"
        local delta = video.encode(changed, w, h, frame)
        assert(#delta < 256 and video.decode(delta, { w = w, h = h, frame = frame }) == changed)
        assert(not video.decode(delta, { w = 0, h = h, frame = frame }))
    end
    local bad = wire.half(320) .. wire.half(200) .. wire.half(0) .. "\1"
    assert(not video.decode(bad .. "\31\139\8" .. string.rep("\0", 11) .. wire.word(4294967295)))

    local pixels = I32view(Bytearray(256000))
    for i = 1, 64000 do pixels[i] = bit.tobit(i * 123457) end
    local frame = Bytearray_as_string(pixels.bytes)
    local pc = { output = function() return frame, 1, 320, 200 end }
    local tx, rx = stream.sender(1, pc, 0), stream.receiver()
    local queue = {}
    local function step(now, deadline)
        return tx:step(now, 25, 100000, { deadline = deadline }, function(b) queue[#queue + 1] = b end)
    end
    local function receive()
        while #queue > 0 do
            local code, id, seq, base, offset, total, part = wire.unpack(table.remove(queue, 1))
            assert(code == "f" and id == 1)
            local pos = rx:read(seq, base, offset, total, part)
            tx:ack(seq, pos)
        end
    end
    local function finish()
        for i = 1, 16 do
            receive()
            if not tx.pending then return end
            step(i + 10)
        end
        error("Нет подтверждения кадра")
    end
    assert(step(1, 0) == 0 and tx.encoding)
    assert(step(2) > 0 and #queue == 2 and tx.flight == wire.chunk * 2)
    tx:ack(100, 1)
    tx:ack(tx.seq, tx.flight + 1)
    assert(step(3) == 0)
    local first = frame
    pixels[7] = -1
    frame = Bytearray_as_string(pixels.bytes)
    finish()
    assert(rx.frame == first and tx.frame == first)
    assert(rx:read(4, 0, 7, 9, "xx") == 0 and rx.frame == first)
    assert(step(30) > 0)
    rx.seq = 0
    receive()
    assert(not tx.base and rx.frame == first)
    step(31)
    finish()
    assert(rx.frame == frame and step(40) == 0)

    -- Short frames should advance without a full round trip.
    for i = 1, 4 do
        pixels[i] = -100 - i
        frame = Bytearray_as_string(pixels.bytes)
        assert((step(40 + i) > 0) == (i <= 3))
    end
    assert(#tx.window == 3 and tx.flight < 1024)
    receive()
    assert(#tx.window == 0 and tx.flight == 0 and rx.frame ~= frame)
    step(45)
    finish()
    assert(rx.frame == frame)
    -- Losing the base invalidates the entire pending ACK chain.
    for i = 1, 3 do
        pixels[i] = -200 - i
        frame = Bytearray_as_string(pixels.bytes)
        step(45 + i)
    end
    rx.seq = 0
    receive()
    assert(not tx.base and #tx.window == 0)
    step(49)
    finish()
    assert(rx.frame == frame)

    -- One viewer never replies. Encode the first frame once but track each viewer's outstanding
    -- bytes separately.
    local slow, fast = stream.sender(2, pc, 0), stream.sender(3, pc, 0)
    local decoded, cache, queued = stream.receiver(), {}, 0
    local function blocked() queued = queued + 1 end
    local function direct(bytes)
        local _, id, seq, base, offset, total, part = wire.unpack(bytes)
        assert(id == fast.id)
        fast:ack(seq, decoded:read(seq, base, offset, total, part))
    end
    assert(slow:step(1, 25, 1000000, cache, blocked) > 0)
    local shared = cache[pc][0]
    fast:step(1, 25, 1000000, cache, direct)
    assert(shared == cache[pc][0] and decoded.frame == frame and fast.flight == 0)
    for i = 2, 10 do
        pixels[i] = -300 - i
        frame = Bytearray_as_string(pixels.bytes)
        assert(slow:step(i, 25, 1000000, {}, blocked) == 0)
        assert(fast:step(i, 25, 1000, {}, direct) > 0)
        assert(decoded.frame == frame and fast.flight == 0)
    end
    assert(queued == 2 and slow.flight == 2 * wire.chunk and #slow.window == 1)

    local view = input.display({})
    view.textMode, view.inputMode = true, 4
    view:input("Я")
    view:keyboard(4, 2)
    lab.pointer.push(view, -21, 12, 1, -3)
    local pkt = view:packet(19, 4, 1)
    local kind, id, flags, a, b, c, d, points, data = wire.unpack(pkt, true)
    assert(kind == "I" and id == 19 and c == 4 and points == 1)
    local guest = input.display({})
    guest.textMode, guest.inputMode = true, 4
    function guest:buttons(mask) self.keys = mask end
    assert(not input.apply(guest, flags, a, b, c, d, points, data:sub(2)))
    assert(not input.apply(guest, flags, a, b, c, 0x80000000, points, data))
    assert(not guest.keys and not guest.mouseQueue)
    assert(input.apply(guest, flags, a, b, c, d, points, data))
    assert(guest.keys == 4 and guest.keyboardState[2].mask == 4 and guest.textQueue[1] == 1071)
    assert(guest.mouseQueue[1].x == -21 and guest.mouseQueue[1].wheel == -3)
    for _ = 1, 2 do
        assert(input.apply(guest, 0, 0, 0, 8192, 4, 0, ""))
        assert(guest.locks == 3)
    end
    assert(input.apply(guest, 0, 0, 0, 0, 0, 0, ""))
    assert(input.apply(guest, 0, 0, 0, 8192, 0, 0, ""))
    assert(guest.locks == 2)
    local board = audio.device(false)
    local out = board.output
    local now = lab.time()
    local voice = out.play(out.load(0, 11025, "\255\0"), 1, 1)
    out.pan(voice, 0)
    local sound = I16view(Bytearray(out.pull(now + .03)))
    assert(sound[1] > 0 and sound[2] == 0 and sound[5] < 0 and not out.active(voice))
    local pcm = out.pcm(22050, "\1\0\2\0", 1)
    local pair = I16view(Bytearray(out.pull(now + .06)))
    assert(pair[1] == 1 and pair[2] == 2 and out.time(pcm) > 0)
    out.stop(pcm)
    out.pcm(11025, "\1\0\2\0", 1, true)
    local raw, rate = out.pull(now + .09)
    assert(rate == 11025 and raw:sub(1, 4) == "\1\0\2\0")
    board:close()
    lab.record("multiplayer", "protocol", wire.version, "flight", 2 * wire.chunk)
end

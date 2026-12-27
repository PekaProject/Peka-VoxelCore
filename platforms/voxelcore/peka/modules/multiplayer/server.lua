local terminal = require("peka:terminal")
local monitors = require("peka:monitors")
local chassis = require("peka:chassis")
local ethernet = require("peka:ethernet")
local wire = require("peka:multiplayer/wire")
local world = require("peka:multiplayer/world")
local input = require("peka:multiplayer/input")
local sound = require("peka:multiplayer/audio")
local stream = require("peka:multiplayer/stream")
local replication = require("peka:multiplayer/replication")
local Server = {}
Server.__index = Server

local config = require("peka:config")
local rate = math.max(32, config.playerKiB) * 1024
local share = math.max(5, math.min(75, config.serverCpuPercent)) / 100
local burst = 3 * wire.chunk + 1024
local function clock() return time.precise_time() end

function Server.new(link, executors)
    return setmetatable({ link = link, executors = executors, users = {}, rooms = {}, serial = 0, update = 0 }, Server)
end

function Server:id()
    self.serial = self.serial % 4294967295 + 1
    return self.serial
end

local function release(box)
    local pc = terminal.machine(box)
    if pc then pc:releaseKeys() end
end

local function owner(s)
    return s.room and s.room[1] == s
end

local function leave(u, reason)
    local s = u.session
    if not s then return end
    u.session, u.scan = nil, 0
    replication.release(s)
    if s.room then
        local room = s.room
        if owner(s) then release(s.box) end
        for i, member in ipairs(room) do
            if member == s then table.remove(room, i) break end
        end
        if #room == 0 then
            u.server.rooms[s.box.key] = nil
            terminal.view(s.box, false)
        end
    end
    if reason then u.send(wire.pack("x", s.id, reason)) end
end

function Server:disconnect(peer)
    local u = self.users[peer]
    if u then
        leave(u)
        sound.listen(u, nil)
    end
    self.users[peer] = nil
end

function Server:reset()
    for peer in pairs(self.users) do self:disconnect(peer) end
end

local function snapshot(u, message, force)
    local s = u.session
    if s.router then
        local p = s.box
        local v = ethernet.view(p.key)
        if not v then return leave(u, "Роутер недоступен") end
        local fields = { v.name, v.error or message or "" }
        for _, peer in ipairs(v.peers) do
            fields[#fields + 1] = peer.name
            fields[#fields + 1] = peer.ip
            fields[#fields + 1] = peer.wifi and "1" or "0"
        end
        local data = table.concat(fields, "\0")
        local flags = (v.multiple and 1 or 0) + (v.password ~= "" and 2 or 0)
        if not force and data == s.data and v.password == s.password and flags == s.flags then return end
        s.data, s.name, s.password, s.flags = data, v.name, v.password, flags
        s.revision = (s.revision or 0) % 4294967295 + 1
        return u.send(wire.pack("l", s.id, s.revision, p.x, p.y, p.z, flags, data))
    end
    local box = chassis.get(s.box.x, s.box.y, s.box.z)
    if not box or box.inv ~= s.box.inv then return leave(u, "Корпус недоступен") end
    local data = world.snapshot(box, u.pid)
    local err = message or terminal.fault(box) or ""
    if not force and data == s.data and err == s.error then return end
    s.box, s.data, s.error = box, data, err
    s.revision = (s.revision or 0) % 4294967295 + 1
    u.send(wire.pack("c", s.id, s.revision, box.x, box.y, box.z, data:byte(1), data:byte(2), data:sub(3) .. err))
end

local function configure(u, s, revision, size, keep, data)
    if size > 31 or #data < size or #data > size + 32 or keep > 1 then return end
    local v = ethernet.view(s.box.key)
    if not v or s.revision ~= revision or v.name ~= s.name or v.password ~= s.password then
        return snapshot(u, "Состояние изменилось", true)
    end
    local name, password = data:sub(1, size), keep == 1 and v.password or data:sub(size + 1)
    if not wire.label(name) or not wire.label(password) then return snapshot(u, "Некорректный текст", true) end
    local _, err = ethernet.configure(s.box.key, name, password, false)
    snapshot(u, err or "Настройки сохранены", true)
end

local function enter(u, s, message)
    if not s then
        if message then u.send(wire.pack("x", 0, message)) end
        return
    end
    leave(u)
    local server, box = u.server, s.box
    s.id, u.session, u.scan = server:id(), s, 0
    if not s.mode then return snapshot(u, message) end
    local room = server.rooms[box.key]
    if not room then
        local ok, err = terminal.view(box, true)
        if not ok then
            if world.reachable(server.link, u.pid, box) then
                u.session = { id = s.id, box = box, anchor = box }
                return snapshot(u, err or "ПК недоступен")
            end
            return leave(u, err or "ПК недоступен")
        end
        room = {}
        server.rooms[box.key] = room
    end
    s.room = room
    room[#room + 1] = s
    local c = s.cell
    u.send(wire.pack("d", s.id, box.x, box.y, box.z, s.head, c.x, c.y, c.z, s.mode))
end

local function check(u)
    local s = u.session
    if s and not world.valid(u.server.link, u, s) then
        leave(u, terminal.fault(s.box) or "Сеанс завершён")
        return
    end
    return s
end

local function command(u, s, revision, op, index, slot, expected)
    local box = s.box
    if s.mode then
        if owner(s) and op == wire.command.stop then terminal.shutdown(box) end
        return
    end
    -- Крышка и состав снимка могли измениться у другого игрока
    -- до очередного опроса. Одного номера ревизии для проверки мало.
    box = chassis.get(box.x, box.y, box.z)
    if not box or box.inv ~= s.box.inv then return leave(u, "Корпус недоступен") end
    if s.revision ~= revision or world.snapshot(box, u.pid) ~= s.data then
        return snapshot(u, "Состояние изменилось", true)
    end
    if op == wire.command.display then return enter(u, world.screen(box, u.pid)) end
    if u.server.rooms[box.key] then return snapshot(u, "ПК занят", true) end
    local _, err = world.command(u.pid, box, op, index, slot, expected)
    snapshot(u, err, true)
    u.scan = 0
end

local actions = { O = true, C = true, L = true, I = true }
local function dispatch(u, now, code, id, ...)
    -- У подтверждений нет повторной отправки. Лимит частоты ввода
    -- не должен терять ACK, закрытие экрана или отметку о присутствии.
    if actions[code] then
        u.tokens = math.min(180, u.tokens + (now - u.received) * 180)
        u.received = now
        if u.tokens < 1 then return end
        u.tokens = u.tokens - 1
    end
    if code == "H" then
        u.seen = now
        if now >= u.reply then
            -- После паузы клиент мог сбросить декодер раньше, чем сервер
            -- заметил пропажу. Устроим новое подключение в том же канале.
            if u.connection ~= id then
                leave(u)
                sound.listen(u, nil)
                u.streams, u.list, u.known, u.scan = {}, nil, {}, 0
                u.audioAck = u.audioSeq
                u.connection = u.server:id()
            end
            u.reply = now + .5
            u.send(wire.pack("h", u.connection))
        end
    elseif code == "A" then
        local tx = u.streams[id]
        if tx then tx:ack(...) end
    elseif code == "J" then
        if id > u.audioAck and id <= u.audioSeq then u.audioAck = id end
    elseif code == "O" then
        if now < u.action then return end
        u.action = now + .1
        local y, z, action, held = ...
        local p = { x = id, y = y, z = z }
        if action > wire.open.router or not world.reachable(u.server.link, u.pid, p) then return end
        local function busy(key)
            local room = u.server.rooms[key]
            return room and room[1] ~= u.session
        end
        enter(u, world.interact(u.pid, p, action, held, busy))
    else
        local s = u.session
        if not s or id ~= s.id then return end
        if code == "X" then return leave(u) end
        if not check(u) then return end
        if code == "L" and s.router then
            if now < (s.action or 0) then return end
            s.action = now + .5
            configure(u, s, ...)
        elseif code == "C" and not s.router then
            if now < (s.action or 0) then return end
            s.action = now + .06
            command(u, s, ...)
        elseif (code == "Y" or code == "K") and owner(s) then
            replication.reply(u, s, now, code, ...)
        elseif code == "I" and owner(s) then
            local pc = terminal.machine(s.box)
            if pc and pc.executor and not pc.executor.owner then pc.executor.owner = s.id end
            if pc and not pc.stalled and input.apply(pc, ...) then s.inputAt = now end
        end
    end
end

function Server:receive(peer, data)
    local pid = self.link.player(peer)
    if not pid then return self:disconnect(peer) end
    local now = clock()
    local u = self.users[peer]
    if u and pid ~= u.pid then self:disconnect(peer) u = nil end
    if not u then
        if wire.unpack(data, true) ~= "H" then return end
        u = {
            server = self, pid = pid, streams = {}, known = {}, scan = 0, action = 0, reply = 0,
            send = function(packet) self.link.send(peer, packet) end,
            refill = now, budget = burst, seen = now, received = now, tokens = 180, audioAck = 0, audioSeq = 0
        }
        self.users[peer] = u
    end
    dispatch(u, now, wire.unpack(data, true))
end

local function model(p)
    if p.kind == "computer" then
        local box = chassis.get(p.x, p.y, p.z)
        if box then return wire.pack("p", p.x, p.y, p.z, world.flags(box), world.items(box)) end
    else
        return wire.pack("g", p.x, p.y, p.z, p.output or 0, p.muted and 1 or 0)
    end
end

-- Neutron синхронизирует блоки, но не поля Peka и не содержимое
-- закрытых инвентарей. Отправляем модели, без данных носителей.
local function appearances(u, x, y, z, cache)
    local known, left = {}, 64
    monitors.nearby(x, z, 18, function(p)
        if world.distance(p, x, y, z) > 18 * 18 then return end
        local key = p.key
        if left == 0 then known[key] = u.known[key] return end
        local packet = cache[p] or model(p)
        if not packet then return end
        cache[p], known[key] = packet, packet
        if u.known[key] ~= packet then
            u.send(packet)
            left = left - 1
        end
    end)
    u.known = known
end

local function interest(u, now, cache)
    u.scan = now + .25
    local x, y, z = player.get_pos(u.pid)
    if not x then return end
    local s, choices = check(u), {}
    if s and not s.mode then snapshot(u) end
    if s and s.mode then sound.listen(u, nil)
    else sound.near(u, terminal.machines(), x, y, z) end
    appearances(u, x, y, z, cache)
    for _, pc in pairs(terminal.machines() or {}) do
        if pc.monitors and not pc.waking then
            for head = 0, pc.hardware.outputs - 1 do
                local active = s and s.mode and s.box.inv == pc.box.inv and s.head == head
                local dist = active and -1 or math.huge
                for _, g in ipairs(pc.monitors[head]) do
                    local c = g.center
                    local d = (c[1] - x)^2 + (c[2] - y)^2 + (c[3] - z)^2
                    if d < (16 + math.max(g.w, g.h) / 2)^2 then dist = math.min(dist, d) end
                end
                if dist < math.huge and (active or pc:output(head)) then
                    choices[#choices + 1] = { pc = pc, head = head, distance = dist }
                end
            end
        end
    end
    table.sort(choices, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        if a.pc == b.pc then return a.head < b.head end
        return a.pc.box.key < b.pc.box.key
    end)
    local list, keep = {}, {}
    for i = 1, math.min(4, #choices) do
        local item, tx = choices[i]
        for _, old in pairs(u.streams) do
            if old.pc == item.pc and old.head == item.head then tx = old break end
        end
        if not tx then
            tx = stream.sender(u.server:id(), item.pc, item.head)
        end
        tx.active = item.distance == -1
        keep[tx.id], list[i] = tx, tx
    end
    for id in pairs(u.streams) do
        if not keep[id] then u.send(wire.pack("e", id)) end
    end
    for _, tx in ipairs(list) do
        if not u.streams[tx.id] then
            local box = tx.pc.box
            u.send(wire.pack("v", tx.id, box.x, box.y, box.z, tx.head))
        end
    end
    u.streams, u.list = keep, list
end

local function state(u, now, s)
    local pc = terminal.machine(s.box)
    -- Первые пакеты не должны потеряться при создании или пробуждении платы.
    local control = pc ~= nil and owner(s)
    if s.inputAt and now - s.inputAt > 1 then
        if control then release(s.box) end
        s.inputAt = nil
    end
    local flags = (control and 1 or 0) + (pc and pc.textMode and 2 or 0)
        + (pc and pc.guestPaste and 4 or 0) + (pc and pc.bios and 8 or 0)
        + (pc and s.head >= pc.hardware.outputs and 16 or 0)
    local mode = wire.pack("m", s.id, flags, pc and pc.inputMode or 0, pc and pc.pointerSpeed or 0)
    if mode ~= s.modePacket then u.send(mode) s.modePacket = mode end
    if not pc or not control then return end
    local p = pc.card and pc.card.pointer
    local sprite = p and pc.card.sprites[p.id]
    if sprite == s.sprite and s.pointer == p then return end
    if not sprite then
        u.send(wire.pack("r", s.id, 0, 0, 0, 0, 0, ""))
    else
        local data = type(sprite.ram) == "string" and sprite.ram or Bytearray_as_string(sprite.ram)
        if u.budget < #data + 64 then return end
        for offset = 0, #data - 1, wire.chunk do
            u.send(wire.pack("r", s.id, sprite.w, sprite.h, p.x, p.y, offset, data:sub(offset + 1, offset + wire.chunk)))
        end
        u.budget = u.budget - #data
    end
    s.sprite, s.pointer = sprite, p
end

local function update(u, now, cache)
    local added = (now - u.refill) * rate
    u.budget = math.min(burst, u.budget + added)
    -- При малой полосе не даём PCM занять весь канал. При обычной
    -- скорости звук не обязан каждый тик оставлять целый фрагмент видео.
    u.audioBudget = math.min(10000, (u.audioBudget or 10000) + added / 2)
    u.refill = now
    if now >= u.scan then interest(u, now, cache) end
    local s = u.session
    local pc, id, gain = u.speaker, 0, u.gain
    if s and s.mode then
        state(u, now, s)
        pc, id, gain = terminal.machine(s.box), s.id, 255
        if owner(s) and replication.server(u, s, pc, now) then return end
    end
    local data, sampleRate = sound.block(pc, now, cache)
    if data and u.audioSeq - u.audioAck < 5 and math.min(u.budget, u.audioBudget) >= #data + 13 then
        u.audioSeq = u.audioSeq + 1
        u.send(wire.pack("j", id, u.audioSeq, sampleRate, gain, data))
        u.budget = u.budget - #data - 13
        u.audioBudget = u.audioBudget - #data - 13
    end
end

function Server:step()
    local now = clock()
    if now < self.update then return end
    self.update = now + 1 / 120
    -- Частота выделенного сервера задаётся при запуске. Выбросы времени
    -- (например, автосохранение) не должны порождать длинные кванты.
    local period = math.min(.05, now - (self.last or now - 1 / 60))
    self.period = self.period and self.period * .9 + period * .1 or period
    self.last = now
    terminal.serverFrame(now, self.period * share)
    local cache, users = {}, {}
    for peer, u in pairs(self.users) do
        if self.link.player(peer) ~= u.pid or now - u.seen > 6 then
            self:disconnect(peer)
        else
            update(u, now, cache)
            users[#users + 1] = u
        end
    end
    -- Сначала открытые экраны, затем фон. Начало обхода циклически
    -- смещается, чтобы дорогой кадр не вытеснял остальных игроков.
    if #users == 0 then return end
    self.turn = (self.turn or 0) % #users + 1
    cache.deadline = clock() + .003
    for pass = 1, 2 do
        for i = 1, #users do
            local u = users[(self.turn + i - 2) % #users + 1]
            local list = u.list or {}
            local offset = pass == 2 and (u.preview or 0) or 0
            for j = 1, #list do
                local index = (j + offset - 1) % #list + 1
                local tx = list[index]
                if tx.pc.monitors and not tx.localOutput and tx.active == (pass == 1) then
                    local used = tx:step(now, tx.active and 25 or 5, u.budget, cache, u.send)
                    local ex = tx.pc.executor
                    -- Резервируем два тика на запрос и получение кадра.
                    -- Когда рядом только зрители, не сжимаем все 20 кадров.
                    if ex and (tx.active or tx.next <= now + .125) then
                        ex.prepare = bit.bor(ex.prepare or 0, bit.lshift(tx.active and 5 or 1, tx.head))
                    end
                    if pass == 2 and used > 0 then u.preview = index end
                    u.budget = u.budget - used
                end
            end
        end
    end
end

return Server

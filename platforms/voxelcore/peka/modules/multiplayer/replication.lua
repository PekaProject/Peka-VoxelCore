-- Владелец получает только свой ввод. Остальные экраны и любые
-- неподходящие профили остаются на обычной передаче видео и звука.
local replica = require("machine.replica")
local workers = require("peka:executors")
local audio = require("peka:multiplayer/audio")
local monitors = require("peka:monitors")
local wire = require("peka:multiplayer/wire")
local M = {}

function M.release(s)
    local tx = s.mirror
    if not tx then return end
    if tx.localOutput then tx:reset() end
    tx.localOutput, s.mirror, s.publisher = nil, nil, nil
end

local function fallback(u, s)
    local id = s.mirror.id
    M.release(s)
    u.send(wire.pack("t", s.id, id, 0))
end

function M.reply(u, s, now, code, id, seq)
    local tx = s.mirror
    if not tx or tx.id ~= id or tx ~= u.streams[id] then return end
    if code == "Y" then
        if s.publisher then return end
        s.publisher = replica.publisher(tx.pc.executor, now)
        if not s.publisher then fallback(u, s) end
    elseif seq == 0 then
        fallback(u, s)
    elseif s.publisher then
        s.publisher:ack(seq, now)
    end
end

function M.server(u, s, pc, now)
    if not pc or not pc.executor then return end
    local source = pc.executor
    if source.owner and source.owner ~= s.id then return end
    source.owner = s.id
    if not s.offered then
        for _, tx in ipairs(u.list or {}) do
            if tx.active and tx.pc == pc and tx.head == s.head then
                s.offered = true
                if source.seq > 0 and not source:record(1) then return end
                s.mirror, s.offerUntil = tx, now + 5
                u.send(wire.pack("q", s.id, tx.id, source.identity .. source.spec))
                break
            end
        end
    end
    local tx, publisher = s.mirror, s.publisher
    if not tx then return end
    if u.streams[tx.id] ~= tx or tx.pc ~= pc then return fallback(u, s) end
    if not publisher then
        if now >= s.offerUntil then M.release(s) end
        return
    end
    local function send(data)
        if #data > u.budget then return false end
        u.send(data)
        u.budget = u.budget - #data
        return true
    end
    local function input(n, data) return send(wire.pack("n", s.id, tx.id, n, data)) end
    local function check(n, signature)
        return send(wire.pack("k", s.id, tx.id, n, signature, audio.audible(pc) and 255 or 0))
    end
    if not publisher:step(now, input, check) then return fallback(u, s) end
    if publisher.live and not tx.localOutput then
        tx:reset()
        tx.localOutput = true
        u.send(wire.pack("t", s.id, tx.id, source.done))
    end
    return tx.localOutput
end

function M.close(s)
    if not s or not s.copy then return end
    s.copy.vm:close()
    s.copy = nil
end

local function reject(client, reason)
    local s = client.session
    local id = s.copy.id
    s.fallback = reason
    M.close(s)
    client.link.send(wire.pack("K", s.id, id, 0))
end

local function start(client, s, id, description)
    local profile, rx = client.executors, client.streams[id]
    if not profile or #description ~= 69 or description:sub(1, 64) ~= profile.identity then return end
    if not rx or rx.view ~= s.view or rx.head ~= s.head or s.attempted then return end
    s.attempted = true
    local ok, link = pcall(workers.connect, profile, description:sub(65))
    if not ok then return end
    s.copy = { id = id, rx = rx, vm = replica.follower(link, time.precise_time()), gains = {} }
    client.link.send(wire.pack("Y", s.id, id))
end

-- За один тик могут прийти сразу две сверки. Отдаём кадры разным
-- отрисовкам, без начальной задержки. Храним не больше двух последних.
function M.present(s)
    local copy = s.copy
    if not copy or not copy.first or copy.vm.confirmed < copy.first or not copy.frame then return end
    local rx, out = copy.rx, copy.frame
    copy.frame, copy.next = copy.next, nil
    rx.frame, rx.w, rx.h, rx.seq = out.frame, out.w, out.h, -out.seq
    monitors.render(rx.view)
end

function M.receive(client, code, sid, id, n, value, gain)
    local s = client.session
    if not s or s.id ~= sid or not s.control then return end
    if code == "q" then return start(client, s, id, n) end
    local copy = s.copy
    if not copy or id ~= copy.id then return end
    if code == "t" then
        copy.rx.pending = nil
        if n == 0 then return M.close(s) end
        copy.first = n
    elseif code == "n" then
        local ok, accepted = pcall(copy.vm.input, copy.vm, n, value)
        if not ok or not accepted then return reject(client, "input") end
    elseif code == "k" then
        if not copy.vm:check(n, value) then return reject(client, "sequence") end
        copy.gains[n] = gain
    end
end

function M.step(client, now)
    local s = client.session
    local copy = s and s.copy
    if not copy then return end
    if not s.control or client.streams[copy.id] ~= copy.rx then return reject(client, "session") end
    local function publish(result)
        local gain = copy.gains[result.seq]
        copy.gains[result.seq] = nil
        client.link.send(wire.pack("K", s.id, copy.id, result.seq))
        local out = result[s.head]
        if out then
            if not copy.first or result.seq <= copy.first or not copy.frame then
                copy.frame = out
            else
                copy.frame, copy.next = copy.next or copy.frame, out
            end
        end
        if not copy.first or result.seq < copy.first then return end
        if #result.pcm > 0 and gain > 0 then
            if not s.audio then s.audio = audio.playback() end
            s.audio.push(result.rate, gain, result.pcm)
        end
    end
    local ok, valid, reason = pcall(copy.vm.step, copy.vm, now, publish)
    if not ok or not valid then reject(client, reason or "executor") end
end

return M

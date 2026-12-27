local mixer = require("peka:multiplayer/mixer")
local mechanics = require("peka:mechanics")
local M = { rate = mixer.rate }
-- Два кванта по 50 мс могут содержать лишнюю пару при округлении часов.
local maxBytes = math.ceil(M.rate / 20) * 2 * 4

function M.device(fm)
    return mixer.device(fm, time.precise_time)
end

-- Буфер на клиенте не накапливает устаревшие блоки после паузы.
function M.playback()
    local board = require("peka:speaker")(nil, false)
    local out = board and board.output
    local settings = require("peka:preferences")
    local id, feed, sent, playing
    local sink = {}
    function sink.push(rate, volume, data)
        if not out or not out.pcm or rate < 4000 or rate > M.rate or #data > maxBytes or #data % 4 ~= 0 or #data == 0 then return end
        local gain = settings.volume / 100 * volume / 255
        if id and playing ~= rate then out.stop(id) id = nil end
        if not id or not out.active(id) then
            local initial = string.rep("\0", math.floor(rate * .04) * 4) .. data
            id, feed = out.pcm(rate, initial, gain, true)
            playing = rate
            sent = #initial / 4
        elseif sent / rate - out.time(id) < .20 then
            out.volume(id, gain)
            feed(data)
            sent = sent + #data / 4
        end
    end
    function sink.close()
        if id then out.stop(id) end
        if board then board:close() end
    end
    return sink
end

-- Вне окна слушаем ближайшую пару включённых колонок. Дистанция
-- индивидуальна, состояние звуковой платы остаётся общим.
function M.listen(user, pc, volume)
    local old = user.speaker
    user.speaker, user.gain = pc, volume
    if pc == old then return end
    if old then
        old.listeners = old.listeners > 1 and old.listeners - 1 or nil
        if not old.listeners then mechanics.route(old) end
    end
    if pc then
        pc.listeners = (pc.listeners or 0) + 1
        if pc.listeners == 1 then mechanics.route(pc) end
    end
end

function M.near(user, machines, x, y, z)
    local best, distance = nil, 12 * 12
    for _, pc in pairs(machines or {}) do
        if pc.queued and pc.sound and pc.speakers then
            for _, p in ipairs(pc.speakers) do
                local d = (p.x + .5 - x)^2 + (p.y + .5 - y)^2 + (p.z + .5 - z)^2
                if not p.muted and d < distance then best, distance = pc, d end
            end
        end
    end
    M.listen(user, best, math.floor(255 * math.min(1, (12 - math.sqrt(distance)) / 10)))
end

function M.audible(pc)
    if pc.speakers then
        for _, p in ipairs(pc.speakers) do
            if not p.muted then return true end
        end
        return false
    end
    return true
end

function M.block(pc, now, cache)
    local out = pc and pc.sound and pc.sound.output
    if not out or not out.remote or pc.sound.suspended then return end
    if not cache[out] then cache[out] = { out.pull(now) } end
    if M.audible(pc) then return unpack(cache[out]) end
end

return M

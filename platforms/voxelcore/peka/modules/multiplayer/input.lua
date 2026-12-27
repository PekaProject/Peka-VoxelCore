local wire = require("peka:multiplayer/wire")
local keyboard = require("machine.keyboard")
local text = require("machine.text")
local M = {}
local half, word = wire.half, wire.word

-- Объект для штатного HUD. Никакого процессора, дисков или сетевых карт.
local Display = { input = text.input }
Display.__index = Display

function M.display(box)
    return setmetatable({
        box = box, hardware = { outputs = 2 }, outputs = {},
        inputMode = 0, keyboardState = keyboard.new()
    }, Display)
end

function Display:output(head)
    local view = self.outputs[head]
    if view and view.frame then return view.frame, view.seq, view.w, view.h end
end

function Display:keyboard(mask, bank)
    -- Событие Escape из GUI может целиком уместиться между опросами.
    if not bank then self.escape = true end
    local k = self.keyboardState[bank or 0]
    if k.mask ~= mask then self.changed = true end
    k.mask = mask
end

function Display:releaseKeys()
    keyboard.clear(self.keyboardState)
    text.release(self)
    self.mouseQueue, self.escape, self.release = nil, nil, true
end

function Display:packet(id, buttons, now)
    local keys = self.keyboardState
    local points, q = self.mouseQueue or {}, self.textQueue
    local data = {}
    for _, e in ipairs(points) do
        data[#data + 1] = half(e.x) .. half(e.y) .. word(e.buttons) .. half(e.wheel)
    end
    if q then
        local last = math.min(q.first + 400, q.last)
        for i = q.first + 1, last do data[#data + 1] = word(q[i]) end
        q.first = last
        if last == q.last then text.release(self) end
    end
    local flags = buttons + 8 * (self.focusOutput or 0) + (self.release and 16 or 0)
    local first = self.escape and bit.bor(keys[0].mask, 1024) or keys[0].mask
    local packet = wire.pack("I", id, flags, first, keys[1].mask, keys[2].mask, keys[3].mask, #points, table.concat(data))
    self.release, self.escape, self.mouseQueue = nil, nil, nil
    if #data == 0 then
        if packet == self.last and now < self.resend then return end
        self.last = packet
    else
        self.last = nil
    end
    self.resend = now + .25
    return packet
end

M.apply = require("machine.events").apply

-- Курсор передаётся при смене формы. Движение остаётся локальным
-- даже при большом времени ответа сервера.
function M.cursor(view, w, h, x, y, offset, part)
    if w == 0 and h == 0 then view.card, view.shape = nil, nil return end
    if w > 128 or h > 128 or x >= w or y >= h or #part == 0 or offset + #part > w * h * 4 then return end
    if offset == 0 then view.shape = "" end
    if not view.shape or #view.shape ~= offset then return end
    view.shape = view.shape .. part
    if #view.shape == w * h * 4 then
        view.card = {
            pointer = { id = 1, x = x, y = y },
            sprites = { { w = w, h = h, ram = Bytearray(view.shape) } }
        }
        view.shape = nil
    end
end

return M

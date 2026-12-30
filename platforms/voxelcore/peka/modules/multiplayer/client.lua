local wire = require("peka:multiplayer/wire")
local remote = require("peka:multiplayer/input")
local stream = require("peka:multiplayer/stream")
local chassis = require("peka:chassis")
local monitors = require("peka:monitors")
local controls = require("peka:controls")
local mechanics = require("peka:mechanics")
local readKeys = require("peka:keyboard")
local slots = #chassis.hardware.slots + require("peka:usb").count
local size = (slots + 1) * 4
local Client = {}
Client.__index = Client
local function clock() return time.precise_time() end

function Client.new(link)
    return setmetatable({
        link = link, boxes = {}, nodes = {}, displays = {}, streams = {}, count = 0,
        connection = 0, heartbeat = 0, last = clock(), click = 0
    }, Client)
end

function Client:box(x, y, z)
    local box = self.boxes[chassis.key(x, y, z)]
    if not box then return end
    local id = block.get(x, y, z)
    local style = chassis.style(id)
    if not style then return end
    box.id, box.layout, box.folded = id, style.layout, style.folded
    return box
end

function Client:fields(p)
    local state = self.nodes[p.key]
    if not state then return end
    if p.kind == "computer" or p.kind == "cable" then return end
    p.pin = state.pin
    if p.kind ~= "speakers" then p.output = state.output end
    if p.kind == "speakers" then p.muted = state.muted end
    if p.kind == "desktop" then
        p.off, p.brightness, p.volume = state.off, state.brightness, state.volume
    end
end

function Client:removed(x, y, z)
    local key = chassis.key(x, y, z)
    local box = self.boxes[key]
    if box and box.motor then mechanics.stop(box.motor, true) end
    self.boxes[key] = nil
    chassis.remove(x, y, z)
end

local function appearance(self, x, y, z, flags, data)
    if #data < size then return end
    local key, items, parts = chassis.key(x, y, z), {}, {}
    local count = item.defs_count()
    for i = 1, slots do
        items[i] = wire.long(data, (i - 1) * 4 + 1)
        if items[i] >= count then return end
        if i <= #chassis.hardware.slots then parts[i] = chassis.model(items[i], i) end
    end
    local box = self.boxes[key] or { remote = true, x = x, y = y, z = z, key = key }
    local previous, opened = box.parts, box.open
    local medium = wire.long(data, slots * 4 + 1)
    if medium >= count then return end
    parts.medium = chassis.model(medium)
    box.medium = medium ~= 0 and { name = item.name(medium) } or nil
    box.items, box.parts = items, parts
    box.open, box.powered = flags % 2 == 1, bit.band(flags, 2) ~= 0
    self.boxes[key] = box
    if not self:box(x, y, z) then return end
    local interior = require("peka:interior")
    if previous and opened ~= box.open then interior.cover(box) end
    local exchange
    if previous and previous.medium ~= parts.medium then
        exchange = { before = previous.medium, play = mechanics.play }
    end
    interior.update(box, box.powered, exchange)
    if box.powered and not box.motor then
        -- A newly visible machine may already be running. Do not replay its boot sequence.
        box.motor = { box = box, waking = true }
        mechanics.start(box.motor)
    elseif box.motor and not box.powered then
        mechanics.stop(box.motor)
        box.motor = nil
    end
    if previous and opened and box.open then
        for i = 1, #chassis.hardware.slots do
            if parts[i] ~= previous[i] then interior.transfer(box, i, previous[i]) end
        end
    end
    return box
end

local function display(self, x, y, z)
    local key = chassis.key(x, y, z)
    local view = self.displays[key]
    if not view then
        view = remote.display({ x = x, y = y, z = z, key = key })
        self.displays[key] = view
        monitors.attach(view)
    end
    return view
end

local function detach(self, view)
    if next(view.outputs) or self.session and self.session.view == view then return end
    monitors.detach(view)
    self.displays[view.box.key] = nil
end

function Client:interact(x, y, z, action)
    local now = clock()
    if now < self.click and action ~= "resetUp" then return true end
    self.click = now + .15
    local inv, slot = player.get_inventory(hud.get_player())
    local held = inventory.get(inv, slot)
    self.link.send(wire.pack("O", x, y, z, assert(wire.open[action]), held))
    if action ~= "reset" and action ~= "resetUp" then require("peka:front").latch() end
    return true
end

function Client:adjust(p, control, value, inWorld)
    for id, name in ipairs(wire.dials) do
        if name == control then
            if inWorld then self.adjustment = { key=p.key, name=name, value=value, untilTime=clock()+1 } end
            self.link.send(wire.pack("D", p.x, p.y, p.z, id, value))
            return
        end
    end
end

function Client:touch(action, x, y, z, u, v)
    self.link.send(wire.pack("W", action, x or 0, y or 0, z or 0, u or 0, v or 0))
end

function Client:assign(x, y, z, p, output)
    self.link.send(wire.pack("T", x, y, z, p and p.x or 0, p and p.y or 0, p and p.z or 0, p and output or 2))
end

function Client:command(action, index, choice)
    local s = self.session
    if not s or s.closing then return end
    self.link.send(wire.pack("C", s.id, s.revision or 0, wire.command[action], index or 0,
        choice and choice.slot or 65535, choice and choice.id or 0))
    return true
end

function Client:router(key)
    local s = self.session
    if s and s.router and s.router.key == key then return s.router end
end

function Client:configure(name, password, keep)
    local s = self.session
    if not s or not s.router then return end
    if #name > 31 then return "Имя сети должно занимать до 31 байта" end
    if #password > 32 then return "Пароль должен занимать до 32 байт" end
    self.link.send(wire.pack("L", s.id, s.revision, #name, keep and 1 or 0, name .. password))
end

function Client:open(x, y, z, sink, head)
    local s = self.session
    if not s or not s.view or s.view.box.key ~= chassis.key(x, y, z) then return end
    s.sink, s.head = sink, head or 0
    s.view.focusOutput = s.head
    local p = s.position
    if p[8] == 2 then s.view.inputKeyboard = chassis.key(p[5], p[6], p[7]) end
    if s.control then controls.bind(s.view) end
end

function Client:tip()
    local s = self.session
    if s and s.view then return s.control and "Управление" or "Просмотр" end
end

function Client:close(silent)
    local s = self.session
    if not s then return end
    self.session = nil
    if not silent and not s.closing then self.link.send(wire.pack("X", s.id)) end
    if s.audio then s.audio.close() end
    if s.view then
        controls.bind(nil)
        s.view:releaseKeys()
        s.view.inputKeyboard = nil
        s.view.focusOutput, s.view.focusPanel, s.view.last = nil, nil, nil
        monitors.restore(s.view)
        detach(self, s.view)
    end
end

function Client:reset()
    self:close(true)
    if self.ambient then self.ambient.close() self.ambient = nil end
    for _, v in pairs(self.displays) do monitors.detach(v) end
    for _, box in pairs(self.boxes) do self:removed(box.x, box.y, box.z) end
    self.displays, self.streams, self.boxes, self.nodes = {}, {}, {}, {}
    self.adjustment = nil
    self.count, self.heartbeat, self.last, self.connection = 0, 0, clock(), 0
end

local function expire(self)
    if self.session and self.session.shown then
        self.session.closing = true
        hud.close_inventory()
    end
    self:reset()
end

local packets = {}
function packets.h(self, id)
    if self.connection ~= 0 and self.connection ~= id then expire(self) end
    self.last, self.connection = clock(), id
end

function packets.p(self, ...)
    appearance(self, ...)
end

function packets.g(self, x, y, z, output, muted, sx, sy, sz, flags, brightness, volume)
    if output > 1 or flags > 6 or brightness < 20 or brightness > 100 or volume > 100 then return end
    local key = chassis.key(x, y, z)
    local state = {
        x = x, y = y, z = z, output = output, muted = muted == 1, off = flags % 2 == 1, locks = math.floor(flags / 2),
        pin = sy > 0 and chassis.key(sx, sy - 1, sz) or nil, brightness = brightness, volume = volume
    }
    self.nodes[key] = state
    monitors.mark(x, y, z)
    local a = self.adjustment
    if a and a.key == key and state[a.name] == a.value then
        self.adjustment = nil
        if clock() < a.untilTime then require("peka:readout").show(monitors.at(x,y,z), a.name, a.value) end
    end
end

local function switch(self, s)
    local old = self.session
    if old then
        old.closing = true
        if old.shown then hud.close_inventory() end
        self:close(true)
    end
    self.session = s
end

-- Only the first snapshot opens a window. A later one may already be in flight when the client
-- closes it.
local function current(self, id, revision)
    return revision == 1 or self.session and self.session.id == id
end

function packets.c(self, id, revision, x, y, z, flags, mode, data)
    if not current(self, id, revision) then return end
    local box = appearance(self, x, y, z, flags, data)
    if not box or mode > 2 then return end
    box.asleep, box.running = bit.band(flags, 4) ~= 0, bit.band(flags, 8) ~= 0
    box.stalled, box.screen = bit.band(flags, 16) ~= 0, bit.band(flags, 32) ~= 0
    box.ready, box.mode = bit.band(flags, 64) ~= 0, mode
    local message = data:sub(size + 1)
    if message == "" then message = nil end
    if not self.session or id ~= self.session.id then switch(self, { id = id, box = box }) end
    local s = self.session
    s.message, s.revision = message, revision
    if s.shown then gui.get_env("peka:case").remote_update(message) end
end

function packets.d(self, id, x, y, z, head, mx, my, mz, mode)
    if head > 1 or mode < 1 or mode > 5 then return end
    local s = { id = id, head = head, position = { x, y, z, head, mx, my, mz, mode } }
    switch(self, s)
    if self.ambient then self.ambient.close() self.ambient = nil end
    s.view = display(self, x, y, z)
end

function packets.l(self, id, revision, x, y, z, flags, data)
    if not current(self, id, revision) then return end
    local fields = {}
    for field in (data .. "\0"):gmatch("([^%z]*)%z") do fields[#fields + 1] = field end
    if #fields < 2 or (#fields - 2) % 3 ~= 0 then return end
    local v = {
        key = chassis.key(x, y, z), name = fields[1], password = flags >= 2 and "*" or "",
        multiple = flags % 2 == 1, total = 0, count = 0, internet = false, peers = {},
        error = fields[2] ~= "" and fields[2] or nil
    }
    for i = 3, #fields, 3 do
        v.peers[#v.peers + 1] = { name = fields[i], ip = fields[i + 1], wifi = fields[i + 2] == "1" }
    end
    if not self.session or id ~= self.session.id then switch(self, { id = id, position = { x, y, z } }) end
    local s = self.session
    s.router, s.revision = v, revision
    if s.shown then gui.get_env("peka:router").remote_update(v) end
end

function packets.m(self, id, flags, mode, speed)
    local s = self.session
    if not s or s.id ~= id or not s.view then return end
    local view = s.view
    local control = bit.band(flags, 1) ~= 0
    view.textMode, view.guestPaste = bit.band(flags, 2) ~= 0, bit.band(flags, 4) ~= 0
    view.bios = bit.band(flags, 8) ~= 0
    view.inputMode, view.pointerSpeed = mode, speed > 0 and speed or nil
    if s.control ~= control then
        s.control, view.last = control, nil
        if s.sink then
            controls.bind(control and view or nil)
            gui.get_env("peka:display").remote_update()
        end
    end
    s.noSignal = bit.band(flags, 16) ~= 0
end

function packets.r(self, id, ...)
    local s = self.session
    if s and s.id == id and s.view then remote.cursor(s.view, ...) end
end

function packets.j(self, id, seq, rate, gain, data)
    self.link.send(wire.pack("J", seq))
    local s = self.session
    if id == 0 and not (s and s.view) then
        if not self.ambient then self.ambient = require("peka:multiplayer/audio").playback() end
        self.quiet = clock() + .5
        return self.ambient.push(rate, gain, data)
    end
    if not s or id ~= s.id or not s.view then return end
    if not s.audio then s.audio = require("peka:multiplayer/audio").playback() end
    s.audio.push(rate, gain, data)
end

function packets.x(self, id, reason)
    local s = self.session
    if s and s.id == id then
        s.closing = true
        if s.shown then hud.close_inventory() end
        self:close(true)
    end
    if reason ~= "" and reason ~= "Сеанс завершён" then print("Peka", reason) end
end

function packets.v(self, id, x, y, z, head)
    if self.count >= 4 or head > 1 or self.streams[id] then return end
    local view, rx = display(self, x, y, z), stream.receiver()
    rx.view, rx.head = view, head
    self.streams[id], view.outputs[head] = rx, rx
    self.count = self.count + 1
end

function packets.f(self, id, seq, ...)
    local rx = self.streams[id]
    if not rx then return end
    local pos, ready = rx:read(seq, ...)
    self.link.send(wire.pack("A", id, seq, pos))
    if ready then monitors.render(rx.view) end
end

function packets.e(self, id)
    local rx = self.streams[id]
    if not rx then return end
    self.streams[id], rx.view.outputs[rx.head] = nil, nil
    self.count = self.count - 1
    monitors.connect(rx.view)
    detach(self, rx.view)
end

function Client:receive(bytes)
    local function process(code, ...)
        if self.connection == 0 and code ~= "h" then return end
        local fn = packets[code]
        if fn then fn(self, ...) end
    end
    process(wire.unpack(bytes))
end

function Client:tick()
    mechanics.tick()
    local now = clock()
    if self.ambient and now >= self.quiet then self.ambient.close() self.ambient = nil end
    if now >= self.heartbeat then
        if now - self.last > 6 then expire(self) end
        self.link.send(wire.pack("H", self.connection))
        self.heartbeat = now + 1
        if hud then
            local x, y, z = player.get_pos(hud.get_player())
            if x then
                for key, p in pairs(self.nodes) do
                    if (p.x - x)^2 + (p.y - y)^2 + (p.z - z)^2 > 24^2 then self.nodes[key] = nil end
                end
                for key, p in pairs(self.boxes) do
                    if (p.x - x)^2 + (p.y - y)^2 + (p.z - z)^2 > 24^2 then self:removed(p.x, p.y, p.z) end
                end
            end
        end
    end
    monitors.sync()
    for _, view in pairs(self.displays) do monitors.restore(view) end
end

function Client:draw()
    local s = self.session
    if not s then return end
    if not s.shown then
        s.shown = true
        if s.router then hud.show_overlay("peka:router", false, s.position)
        elseif s.box then gui.get_env("peka:case").show(s.box, s.message)
        else hud.show_overlay("peka:display", false, s.position) end
    end
    if not s.sink then return end
    local view = s.view
    controls.poll()
    if s.control then
        local buttons = 0
        if controls.adjusting() then
            view:releaseKeys()
        else
            readKeys(input.is_pressed, controls.key, view)
            buttons = (input.is_pressed("key:left") and 1 or 0) + (input.is_pressed("key:right") and 2 or 0)
                + (input.is_pressed("key:space") and 4 or 0)
        end
        local now = clock()
        if not s.poll or now >= s.poll or buttons ~= s.buttons or view.changed then
            local data = view:packet(s.id, buttons, now)
            s.poll, s.buttons, view.changed = now + 1 / 60, buttons, nil
            if data then self.link.send(data) end
        end
    end
    local frame, seq, w, h = view:output(s.head)
    local texture = view.displays[s.head]
    if s.noSignal then
        if s.last ~= false then s.sink(nil, "signal", s.head + 1) end
        s.last = false
    elseif frame and (s.last ~= frame or s.texture ~= texture) then
        s.last, s.texture = frame, texture
        s.sink(frame, seq, w, nil, h, texture and texture.name)
    end
end

return Client

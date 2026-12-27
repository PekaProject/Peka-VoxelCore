-- Параметры даёт только локальный запуск хоста. Ни адрес, ни ключ
-- исполнителя, ни путь к образу в игровом протоколе не передаются.
local binary = require("machine.binary")
local worker = require("machine.worker")
local timeline = require("machine.timeline")
local executor = require("machine.executor")
local M, Link = {}, {}
Link.__index = Link
Link.memory = require("peka:memory")

function M.profile()
    if not os.getenv then return end
    local config = os.getenv("PEKA_EXECUTOR") or ""
    local port, key, identity, ram = config:match("^(%d+):(%x+):(%x+):(%d+)$")
    port, ram = tonumber(port), tonumber(ram)
    if not port or port < 1 or port > 65535 or #key ~= 64 or #identity ~= 64
        or ram < 1 or ram > 67108864 then return end
    local hosts = {}
    for key in (os.getenv("PEKA_HOSTS") or ""):gmatch("[^,]+") do hosts[key] = true end
    return { port = port, key = key, identity = identity, ram = ram, hosts = hosts }
end

function M.connect(profile, spec)
    assert(timeline.hardware(spec, profile.ram), "Несовместимая плата")
    local link = setmetatable({ parts = {}, size = 0 }, Link)
    local function connected(socket)
        if link.closed then return end
        pcall(socket.set_nodelay, socket, true)
        socket:send(profile.key .. spec)
        link.ready = true
    end
    local function failed() link.failed = true end
    link.socket = network.tcp_connect("127.0.0.1", profile.port, connected, failed)
    return link
end

function Link:send(data)
    assert(self.ready and not self.closed)
    self.socket:send(binary.word(#data) .. data)
end

function Link:read()
    assert(not self.failed, "Нет локального исполнителя")
    if not self.ready then return end
    local s = self.socket
    local available = s:available()
    if available == 0 then
        assert(s:is_connected(), "Соединение с исполнителем закрыто")
        return
    end
    if not self.length then
        if available < 4 then return end
        self.length = binary.long(Bytearray_as_string(s:recv(4)), 1)
        assert(self.length >= 1 and self.length <= worker.limit, "Размер ответа исполнителя")
        available = available - 4
    end
    if available == 0 then return end
    local chunk = Bytearray_as_string(s:recv(math.min(available, self.length - self.size)))
    self.size = self.size + #chunk
    self.parts[#self.parts + 1] = chunk
    if self.size < self.length then return end
    local data = table.concat(self.parts)
    self.parts, self.size, self.length = {}, 0, nil
    return data
end

function Link:close()
    if self.closed then return end
    self.closed = true
    -- Сначала завершаем сеанс со стороны службы. Локальный close во время
    -- recv на Windows прерывает системный вызов сетевого потока движка.
    if self.ready and pcall(self.socket.send, self.socket, binary.word(0)) then return end
    pcall(self.socket.close, self.socket)
end

function M.provider(profile, parts)
    local function open()
        local spec = timeline.spec(parts)
        local link = M.connect(profile, spec)
        return executor.new(link, profile, spec, time.precise_time()).pc
    end
    return { ram = profile.ram, open = open }
end

return M

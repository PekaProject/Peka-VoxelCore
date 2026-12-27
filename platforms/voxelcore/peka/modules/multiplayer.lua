-- Роль действует ровно один мир. Остальные модули не знают адаптер
-- и не загружают сервер или клиент при импорте.
local M = {}

function M.close()
    if M.transport then M.transport.close() end
    if M.client then M.client:reset() end
    if M.server then M.server:reset() end
    M.transport, M.client, M.server = nil, nil, nil
end

function M.open(transport, endpoint)
    assert(not M.transport and (transport.side == "client" or transport.side == "server"))
    M.transport = transport
    M[transport.side] = endpoint
    transport.listen(endpoint)
end

return M

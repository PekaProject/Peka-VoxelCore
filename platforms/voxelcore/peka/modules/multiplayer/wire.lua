-- Пакет состоит из версии, кода и полей фиксированной схемы.
-- b/h/u - беззнаковые 8/16/32, i - знаковая координата, s - остаток пакета.
local M = { version = 1, chunk = 24576, up = 2048, down = 24640 }

local requests = {
    H = "u",                -- номер подключения, 0 при потере состояния
    O = "iiibu",            -- блок, действие, предмет в руке
    X = "u",                -- закрыть сеанс
    C = "uubbhu",           -- сеанс, ревизия, команда, разъём, слот игрока, предмет
    L = "uubbs",            -- параметры LAN, длина имени, сохранить старый пароль
    I = "ubuuuubs",         -- сеанс, кнопки, четыре банка, указатель и текст
    A = "uuu",              -- поток, кадр, принято байт (0 - нужен полный кадр)
    J = "u",                -- принят блок звука
    Y = "uu",               -- сеанс, поток с совместимой локальной программой
    K = "uuu"               -- сеанс, поток, сверенный шаг (0 - вернуться на видео)
}

local replies = {
    h = "u",
    x = "us",               -- конец сеанса или отказ
    c = "uuiiibbs",         -- сеанс, ревизия, корпус, состояние, фон, состав и сообщение
    l = "uuiiibs",          -- роутер без пароля и адресов внешней сети
    d = "uiiibiiib",        -- сеанс, корпус, выход, точка взаимодействия, режим
    m = "ubbb",             -- сеанс, права и режим клавиатуры, мышь, скорость
    r = "ubbbbus",          -- сеанс, ширина, высота, точка курсора, смещение и RGBA
    v = "uiiib",            -- новый видеопоток для выхода
    f = "uuuuus",           -- поток, кадр, база, смещение, длина, фрагмент
    e = "u",                -- конец потока
    j = "uuhbs",            -- сеанс (0 - мир), блок, частота, громкость и стерео PCM
    q = "uus",              -- сеанс, поток, отпечаток профиля и состав платы
    n = "uuus",             -- сеанс, поток, шаг, журнал ввода
    k = "uuuub",            -- сеанс, поток, шаг, контрольная сумма, громкость
    t = "uuu",              -- первый локальный шаг (0 - видеопоток)
    p = "iiibs",            -- внешний вид корпуса и установленные детали
    g = "iiibb"             -- выход монитора или состояние колонок
}

M.open = {
    use = 0, case = 1, monitor = 2, switch = 3, cover = 4, drive = 5,
    power = 6, force = 7, reset = 8, usb1 = 9, usb2 = 10, router = 11
}
M.command = { start = 1, stop = 2, cover = 3, background = 4, exchange = 5, display = 6 }

local binary = require("machine.binary")
local char, half, word = string.char, binary.half, binary.word
M.half, M.word, M.short, M.long = half, word, binary.short, binary.long

-- Строки клиента попадают и в JSON мира, и в интерфейс других игроков.
-- Исключаем обрывы UTF-8, суррогаты, избыточные кодировки и коды за U+10FFFF.
function M.label(value)
    local left, lo, hi = 0, 128, 191
    for i = 1, #value do
        local b = value:byte(i)
        if left > 0 then
            if b < lo or b > hi then return false end
            left, lo, hi = left - 1, 128, 191
        elseif b < 32 or b == 127 then return false
        elseif b >= 128 then
            if b < 194 or b > 244 then return false end
            left = b < 224 and 1 or b < 240 and 2 or 3
            if b == 224 then lo = 160 elseif b == 240 then lo = 144 end
            if b == 237 then hi = 159 elseif b == 244 then hi = 143 end
        end
    end
    return left == 0
end

local lengths = { b = 1, h = 2, i = 4, u = 4 }
local function schema(fields)
    local size, rest = 2, false
    for i = 1, #fields do
        local f = fields:sub(i, i)
        if f == "s" then rest = true else size = size + lengths[f] end
    end
    return { fields = fields, size = size, rest = rest }
end
for _, group in ipairs({ requests, replies }) do
    for k, fields in pairs(group) do group[k] = schema(fields) end
end

function M.pack(code, ...)
    local spec = requests[code] or replies[code]
    local fields = spec.fields
    assert(#fields == select("#", ...))
    local parts = { char(M.version) .. code }
    for i = 1, #fields do
        local f, value = fields:sub(i, i), select(i, ...)
        parts[i + 1] = f == "s" and value or f == "b" and char(value) or f == "h" and half(value) or word(value)
    end
    local bytes = table.concat(parts)
    assert(#bytes <= (requests[code] and M.up or M.down))
    return bytes
end

-- Никогда не загружаем код или произвольную таблицу из сети.
function M.unpack(bytes, server)
    if type(bytes) ~= "string" or #bytes > (server and M.up or M.down) or bytes:byte(1) ~= M.version then return end
    local code = bytes:sub(2, 2)
    local spec = (server and requests or replies)[code]
    if not spec or #bytes < spec.size or (not spec.rest and #bytes ~= spec.size) then return end
    local values, pos = {}, 3
    for i = 1, #spec.fields do
        local f = spec.fields:sub(i, i)
        if f == "s" then
            values[i] = bytes:sub(pos)
        else
            local n = f == "b" and bytes:byte(pos) or f == "h" and M.short(bytes, pos) or M.long(bytes, pos)
            if f == "i" and n >= 2147483648 then n = n - 4294967296 end
            values[i], pos = n, pos + lengths[f]
        end
    end
    return code, unpack(values)
end

return M

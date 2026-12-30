-- An item's marker refers to the current world's media directory only.
local sectors = require("machine.sectors")
local disks = require("peka:disk_api")
local bay = require("peka:bay")
local storage = {}
local field = "peka:medium"
local root, files, nextId
local locks = {}
local maxFiles = require("peka:config").volumeFiles

function storage.reset()
    root, files, nextId = nil, nil, nil
    locks = {}
end

-- The pack owns large images. Each drive keeps its own file position.
local function openImage(path, capacity)
    if not file.isfile(path) then return nil, "Нет образа   " .. path end
    local size = file.length(path)
    if size < 512 or size % 512 ~= 0 or size > capacity * 512 then return nil, "Неверный размер   " .. path end
    local stream = file.open(path, "rb")
    local pos, digest = 0, nil
    local function read(offset, n)
        if offset >= size then return "" end
        n = math.min(n, size - offset)
        if pos ~= offset then stream:seek("begin", offset) end
        local data = Bytearray_as_string(stream:read(n))
        pos = offset + #data
        if #data == n then return data end
    end
    -- Keep both snapshot fields and compute the content checksum only once per insertion.
    local function fingerprint(yield)
        if not digest then
            local sum = 1
            for offset = 0, size - 1, 65536 do
                sum = sectors.adler(assert(read(offset, 65536), "Обрыв образа"), sum)
                if yield then yield() end
            end
            digest = sum
        end
        return size, digest
    end
    return sectors.open({
        fresh = true,
        readonly = true,
        readPage = read,
        fingerprint = fingerprint,
        close = function() stream:close() end
    }, capacity)
end

local function readonly(path, capacity)
    local ok, disk, reason = pcall(openImage, path, capacity)
    if not ok then return nil, "Не удалось открыть   " .. path end
    return disk, reason
end

local function directory()
    if root then return end
    local path = pack.data_file("peka", "volumes")
    file.mkdirs(path)
    local list = file.list(path)
    local id = 0
    for _, name in ipairs(list) do
        local n = tonumber(file.name(name):match("^v(%d+)_"))
        if n and n > id then id = n end
    end
    root, files, nextId = path .. "/", #list, id + 1
end

-- Keep one base image per version in the world and a dirty page index per item. A pack update
-- must leave old disks on their original base.
local baseKey = "peka:base"
local function imageKey(data)
    return #data .. "_" .. crc32(data)
end

local function imagePath(key)
    local dir = pack.data_file("peka", "images")
    file.mkdirs(dir)
    return dir .. "/" .. key .. ".img"
end

function storage.install(box, path)
    if inventory.get_data(box.inv, 6, field) or inventory.get_data(box.inv, 6, baseKey) then
        return nil, "Диск уже используется"
    end
    local profile = require("machine.hardware").configure(box.parts)
    local capacity = profile and profile.hdd
    local size = file.isfile(path) and file.length(path)
    if not capacity or not size or size < 512 or size % 512 ~= 0 or size > capacity * 512 then
        return nil, "Проверьте образ диска   " .. path
    end
    local data = Bytearray_as_string(file.read_bytes(path))
    if #data ~= size then return nil, "Ошибка чтения образа" end
    local key = imageKey(data)
    local target = imagePath(key)
    if file.isfile(target) then
        if file.length(target) ~= size or Bytearray_as_string(file.read_bytes(target)) ~= data then
            return nil, "Ошибка проверки образа"
        end
    else
        local function copy()
            return file.write_bytes(target, Bytearray(data)) and file.length(target) == size
                and Bytearray_as_string(file.read_bytes(target)) == data
        end
        local ok, saved = pcall(copy)
        if not ok or not saved then
            if file.isfile(target) then file.remove(target) end
            return nil, "Не удалось записать заводской образ"
        end
    end
    inventory.set_data(box.inv, 6, baseKey, key)
    return true
end

-- VoxelCore streams are one-way. Open both before writing so verification can reuse the reader.
local function closePair(pair)
    if pair.reader then pcall(pair.reader.close, pair.reader) end
    if pair.writer then pcall(pair.writer.close, pair.writer) end
end

local function savePage(pair, filename, data)
    if pair.writer then
        pair.writer:seek("begin", 0)
    else
        pair.writer = file.open(filename, "wb")
        pair.reader = file.open(filename, "rb")
    end
    pair.writer:write(Bytearray(data))
    pair.writer:flush()
    pair.reader:seek("begin", 0)
    return Bytearray_as_string(pair.reader:read(#data))
end

function storage.mount(box, index, capacity)
    if not capacity then return end
    local slot = index - 1
    local id
    local inDrive = slot == bay.slot and inventory.get(box.inv, slot) == item.index("peka:d2_fdd")
    if inDrive then
        local medium = bay.read(box)
        if not medium then return nil, "В приводе нет носителя" end
        local path = disks.image(medium.name)
        if path then return readonly(path, capacity) end
        id = bay.get(box, field)
        if medium.name == "peka:d2_data" or medium.name == "peka:d2_data32" then
            local default = capacity == 65536 and "data32" or "data"
            local source = bay.get(box, "peka:source")
            if source then
                if type(source) ~= "number" or source % 1 ~= 0 or source < 1 or source > 8 then
                    return nil, "Неверный номер образа"
                end
                return readonly("peka:programs/data" .. source .. ".img", capacity)
            elseif not id and file.isfile("peka:programs/" .. default .. ".img") then
                return readonly("peka:programs/" .. default .. ".img", capacity)
            end
        end
    else
        id = inventory.get_data(box.inv, slot, field)
    end
    if id ~= nil then
        if type(id) ~= "number" or id < 1 or id > 2147483647 or id % 1 ~= 0 then return nil, "Ошибка номера носителя" end
        if locks[id] then return nil, "Носитель занят другим ПК" end
    end
    local function path(name)
        directory()
        return root .. "v" .. id .. "_" .. name
    end
    local headers = {}
    local function read(name, size)
        local filename = path(name)
        local length = file.length(filename)
        if length == -1 then return end
        if length ~= size then return "" end
        local reader = file.open(filename, "rb")
        local ok, bytes = pcall(reader.read, reader, size)
        reader:close()
        if not ok or #bytes ~= size then return nil, -6 end
        return Bytearray_as_string(bytes)
    end
    local function write(name, data)
        directory()
        if not id then
            if nextId > 2147483647 then return -7 end
            id, nextId = nextId, nextId + 1
        end
        local filename = path(name)
        local header = name == "h0" or name == "h1"
        local new = not headers[name] and not file.isfile(filename)
        if new and files >= maxFiles then return -15 end
        local pair = headers[name] or {}
        local ok, check = pcall(savePage, pair, filename, data)
        if header and ok and check == data then
            headers[name] = pair
        else
            closePair(pair)
            headers[name] = nil
        end
        if new and (ok or file.isfile(filename)) then files = files + 1 end
        if not ok then return -6 end
        if not locks[id] then
            if check ~= data and read(name, #data) ~= data then return -6 end
            if inDrive then bay.set(box, field, id)
            else inventory.set_data(box.inv, slot, field, id) end
            require("peka:chassis").changed(box)
            locks[id] = true
        end
        return 0, check
    end
    local function remove(name)
        local filename = path(name)
        if file.isfile(filename) and file.remove(filename) then files = files - 1 end
    end
    local base
    local key = not inDrive and inventory.get_data(box.inv, slot, baseKey)
    if key then
        if type(key) ~= "string" or not key:match("^%d+_%-?%d+$") then return nil, "Неверная метка образа" end
        local filename = imagePath(key)
        local size = file.isfile(filename) and file.length(filename)
        if not size or size < 512 or size % 512 ~= 0 or size > capacity * 512 then
            return nil, "Исходный образ диска недоступен"
        end
        local ok, bytes = pcall(file.read_bytes, filename)
        if not ok or not bytes then return nil, "Ошибка чтения исходного образа диска" end
        base = Bytearray_as_string(bytes)
        if imageKey(base) ~= key then return nil, "Повреждён исходный образ диска" end
    end
    local store = {
        fresh = not id,
        base = base,
        read = read,
        write = write,
        remove = remove,
        identity = function() return id end,
        close = function()
            for _, pair in pairs(headers) do closePair(pair) end
            if id then locks[id] = nil end
        end
    }
    local ok, disk = pcall(sectors.open, store, capacity)
    if not ok or not disk then return nil, "Не удалось открыть носитель" end
    if id then locks[id] = true end
    return disk
end

return storage

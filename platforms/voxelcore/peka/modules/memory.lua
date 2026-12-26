-- Методы Bytearray в движке нумеруют позиции с единицы
local function allocate(size)
    local owner=Bytearray(size)
    owner:fill(1,size,0)
    return owner
end

local function read(owner,address,count)
    if address==0 and count==#owner then return Bytearray_as_string(owner) end
    return Bytearray_as_string(owner:slice(address+1,count))
end

local function write(owner,address,data)
    Bytearray(data):copy(1,owner,address+1,#data)
end

-- I32view работает с тем же Bytearray, начиная с индекса 1.
local little=I32view and I32view(Bytearray("\1\2\3\4"))[1]==0x04030201
local function words(owner)
    if little and #owner%4==0 then return I32view(owner),1 end
end

return {allocate=allocate,read=read,write=write,words=words}

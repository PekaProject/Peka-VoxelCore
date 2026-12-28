return require("machine.platform").new({
    memory=require("peka:memory"),
    version=file.read("peka:modules/machine/VERSION"),
    crypto=crypto,
    manual=file.isfile("peka:manual.txt") and file.read("peka:manual.txt"),
    font=function() return file.read("peka:fonts/unifont.bitmap") end,
    firmware=function(bios)
        local path="peka:programs/boot.d2"
        if bios or not file.isfile(path) then path="peka:programs/bios.d2" end
        return Bytearray_as_string(file.read_bytes(path))
    end
})

if not app then package.path="platforms/?.lua;"..package.path end

local function main()
    local game=app~=nil
    local lab
    local suites=os.getenv("D2_SUITES") or "test,limits,fuzz"
    local setting=os.getenv("D2_LARGE_JIT")
    local profile="stock"
    if setting=="yes" then
        if game then assert(loadstring(file.read("script:jit_profile.lua"),"@tests/jit_profile.lua"))()
        else require("computer.tests.jit_profile") end
        profile="large"
    elseif not game and suites=="bench" and setting~="no" then
        profile=require("computer.host.host").configureD2()
    end
    if game then
        app.config_packs({"base","peka"})
        app.load_content()
        assert(pack.is_installed("peka"),"Мод не загрузился")
        print("D2_ENV","VoxelCore",table.concat({app.get_version()},"."),jit.version,jit.arch)
        lab=require("peka:platform")
        function lab.machine(name) return require("peka:machine/"..name) end
        lab.screen=require("peka:machine/console")
        lab.hardware=require("peka:machine/hardware")
        lab.bus=require("peka:machine/bus")
        lab.hibernate=require("peka:machine/hibernate")
        lab.pointer=require("peka:machine/pointer")
        lab.sectors=require("peka:machine/sectors")
        lab.sound=require("peka:machine/sound")
        lab.memory=require("peka:memory")
        lab.readKeys=require("peka:keyboard")
        lab.reference=require("peka:vm/reference")
        lab.time=time.precise_time
        function lab.load(name)
            return assert(loadstring(file.read("script:"..name..".lua"),"@tests/"..name..".lua"))()
        end
        function lab.read(name)
            if name=="kernel.img" and os.getenv("D2_OS")=="yes" then
                local disks=require("peka:disk_api")
                local path=assert(disks.image("peka:"..disks.boot))
                return Bytearray_as_string(file.read_bytes(path))
            end
            return Bytearray_as_string(file.read_bytes("user:"..name))
        end
        function lab.program(name)
            local dir=name:match("%.img$") and "disks" or "programs"
            return Bytearray_as_string(file.read_bytes("peka:"..dir.."/"..name))
        end
        function lab.write(name,data)
            file.write_bytes("export:"..name,Bytearray(data))
        end
    else
        print("D2_ENV","Standalone",jit.version,jit.arch,profile)
        lab=require("computer.host.peka")
        function lab.machine(name) return require("machine."..name) end
        lab.screen=require("machine.console")
        lab.hardware=require("machine.hardware")
        lab.bus=require("machine.bus")
        lab.hibernate=require("machine.hibernate")
        lab.pointer=require("machine.pointer")
        lab.sectors=require("machine.sectors")
        lab.sound=require("machine.sound")
        lab.memory=require("d2.memory")
        lab.readKeys=require("voxelcore.peka.modules.keyboard")
        lab.reference=require("vm.reference")
        lab.time=os.clock
        function lab.load(name)
            for _,prefix in ipairs({"tests.","computer.tests.","core.tests.","system.tests."}) do
                if package.searchpath(prefix..name,package.path) then return require(prefix..name) end
            end
            error("Не найден сценарий "..name)
        end
        function lab.program(name)
            local path="build/programs/"..name
            local f=assert(io.open(path,"rb"))
            local data=f:read("*a")
            f:close()
            return data
        end
        function lab.read(name)
            local path=name=="boot.d2" and os.getenv("D2_FIRMWARE") or "build/"..name
            if name=="resource0.bin" then path=os.getenv("D2_RESOURCE_FILE") end
            if name=="compare.d2" then path=os.getenv("D2_COMPARE_FILE") end
            if name=="previous.img" then path=os.getenv("D2_UPGRADE_HDD") end
            local f=assert(io.open(path,"rb"))
            local data=f:read("*a")
            f:close()
            return data
        end
        function lab.write(name,data)
            local f=assert(io.open("build/"..name,"wb"))
            f:write(data)
            f:close()
        end
    end
    function lab.httpBridge(clock,send)
        local Internet=require(game and "peka:internet" or "voxelcore.peka.modules.internet")
        return Internet.new({
            is_available=function() return true end,
            request=function(url,options)
                assert(options.verify_ssl and not options.follow_location and options.method=="GET")
                send(url,options.on_response)
            end
        },clock,true)
    end
    lab.game=game
    lab.round=tonumber(os.getenv("D2_ROUND")) or 1
    function lab.record(...) print("D2_OK",...) end
    for suite in suites:gmatch("[%w_/]+") do lab.load(suite)(lab) end
end

local ok,failure=xpcall(main,debug.traceback)
if ok then print("D2_DONE") else print("D2_FAIL",failure) end

-- Графическая проверка открывает отдельный одноразовый мир
local function main()
    if os.getenv("D2_LARGE_JIT")=="yes" then
        assert(loadstring(file.read("script:jit_profile.lua"),"@tests/jit_profile.lua"))()
    end
    app.config_packs({"base","peka"})
    app.set_setting("chunks.load-distance",3)
    if os.getenv("D2_NO_VSYNC")=="yes" then
        app.set_setting("display.framerate",0)
        assert(app.get_setting("display.framerate")==0,"Не удалось снять лимит частоты окна")
    end
    app.new_world("D2Demo","217","base:flat_grass")
    assert(world.is_open())
    local pc=block.index("peka:computer")
    assert(pc>0)
    local pid=hud.get_player()
    local x,y,z=player.get_pos(pid)
    x,y,z=math.floor(x),math.floor(y),math.floor(z)+2
    app.sleep_until(function() return block.get(x,y,z)~=-1 end)
    block.set(x,y,z,pc,0)
    assert(block.get(x,y,z)==pc)
    app.tick()
    local terminal=require("peka:terminal")
    local profile,finished,verify
    if file.isfile("script:direct.lua") then
        local configure=assert(loadstring(file.read("script:direct.lua"),"@direct.lua"))()
        profile,finished,verify=configure(terminal,app,x,y,z,pid)
    else
        terminal.configure({direct=os.getenv("D2_PLAY")~="yes" or os.getenv("D2_DIRECT")=="yes"})
    end
    inventory.set(player.get_inventory(pid),6,item.index("peka:d2_pt80"),1)
    player.set_selected_slot(pid,6)
    local function interact(dx)
        assert(events.emit("peka:computer.interact",x+(dx or 0),y,z,pid),"Обработчик блока не ответил")
    end
    interact()
    if os.getenv("D2_PLAY")=="yes" then
        app.tick()
        app.sleep_until(function() return (finished and finished()) or not hud.is_inventory_open() or terminal.exit or terminal.failure end)
        assert(not terminal.failure,terminal.failure)
        if verify then verify() end
        if hud.is_inventory_open() then hud.close_inventory() end
        app.close_world(false)
        return
    end
    if profile then
        profile(function()
            hud.close_inventory()
            app.tick()
            assert(not hud.is_inventory_open(),"Предыдущий экран не закрылся")
            terminal.remove(x,y,z)
            assert(terminal.state()==0)
            app.tick()
            interact()
        end)
        hud.close_inventory()
        app.tick()
        app.close_world(false)
        return
    end
    for i=1,240 do
        app.tick()
        if terminal.state()>=3 then break end
    end
    local frames=terminal.state()
    print("D2_OK","Блок",pc,"кадров",frames)
    assert(frames>=3,"Экран не получил кадры")
    assert(hud.is_inventory_open(),"Оверлей должен принимать ввод")
    app.tick()
    local screen=gui.screenshot()
    file.write_bytes("export:display.png",screen:encode("png"))
    hud.close("peka:display")
    app.tick()
    assert(terminal.state()==0)
    block.set(x+1,y,z,pc,0)
    assert(block.get(x+1,y,z)==pc)
    interact(1)
    assert(terminal.state()==0,"У другого блока остался чужой экран")

    for i=1,240 do
        app.tick()
        if terminal.state()>=1 then break end
    end
    assert(terminal.state()>0,"Второй компьютер не включился")
    hud.close("peka:display")
    app.tick()
    interact()
    assert(terminal.state()>=frames,"Первый ПК потерял состояние при закрытии")
    print("D2_OK","Два блока в мире","сохранено кадров первого ПК",terminal.state())
    hud.close("peka:display")
    app.tick()
    events.emit("peka:computer.broken",x,y,z,pid)
    block.set(x,y,z,0,0)
    block.set(x,y,z,pc,0)
    interact()
    assert(terminal.state()==0,"Установка нового блока унаследовала прежнее состояние")
    hud.close_inventory()
    app.tick()
    assert(not hud.is_inventory_open())
    app.close_world(false)
end
local ok, failure=xpcall(main,debug.traceback)
if ok then print("D2_DONE") else print("D2_FAIL",failure) end

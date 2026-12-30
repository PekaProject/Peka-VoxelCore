-- Use the normal menus, drive, text field and world save.
return function(box,pid,shoot,app,test,frames)
    local screen=require("peka:machine/console")
    local installer=assert(loadstring(file.read("script:installer.lua"),"@tests/installer.lua"))()
    local game=file.isfile("script:install_check.lua")
    local monitors=os.getenv("D2_MONITORS")=="yes"
    local pc,terminal,case,panel
    local profile={presented=function(machine) pc=machine end}
    local x,y,z=box.x,box.y,box.z
    local function env(name) return gui.get_env("peka:"..name) end
    local function wait(name,fn,seconds)
        local endAt=time.precise_time()+(seconds or 4)
        app.sleep_until(function()
            assert(not terminal.failure,terminal.failure)
            if time.precise_time()>=endAt then
                local frame,state=terminal.state()
                local view=env("display").document
                error(name.."   "..frame.." "..tostring(state).." "..tostring(view.output.text)
                    .."   окно "..tostring(hud.is_inventory_open())..", питание "..tostring(terminal.powered(box))
                    ..", экран "..tostring(view.lamp.visible).."\n"..screen(pc).."\n"..(pc and pc.serial or ""))
            end
            return pc and fn(pc)
        end)
    end
    local function text(s)
        wait(s,function(machine) return screen(machine):find(s,1,true)~=nil end,game and 12 or nil)
    end
    local function start()
        pc=nil
        if hud.is_paused() then hud.resume() end
        player.set_selected_slot(pid,7)
        terminal=require("peka:terminal")
        case=require("peka:chassis")
        terminal.configure(profile)
        assert(case.valid(box) and terminal.plan(box),"Нет готового ПК")
        if monitors then
            player.set_selected_slot(pid,6)
            assert(events.emit(block.name(box.id)..".interact",x,y,z,pid))
        else
            assert(events.emit("peka:desktop.interact",x+1,y,z,pid),"DM 140 не открылся")
        end
        assert(hud.is_inventory_open() and env("display").document.lamp.visible,"Не открылся монитор")
        wait("Загрузка",function(machine) return machine.bios or machine.frame end)
        panel=env("display").document
    end
    local function click(x,y,n)
        local pos,size=panel.glass.wpos,panel.glass.size
        local point={exists=true,wpos={pos[1]+(x+.5)*size[1]/pc.width-1,pos[2]+(y+.5)*size[2]/pc.height-1},size={2,2}}
        for _=1,n or 1 do test.click(point) end
    end
    local function input(s)
        frames(2)
        assert(panel.typing.focused,"Нет фокуса клавиатуры")
        test.fill(panel.typing,s)
    end
    local function command(s,want,seconds)
        local before=pc.frames
        input(s)
        wait(s,function(machine)
            return machine.frames>before and screen(machine):find(want,1,true)~=nil
        end,seconds)
    end
    local function floppy()
        test.press("enter")
        wait("Установка PekOS",function(m) return installer(m)=="choose" end)
        if monitors then
            test.press("escape")
            text("A:/>")
            assert(not inventory.get_data(box.inv,6,"peka:medium"),"Изменён заводской диск")
        end
    end
    local function reopen()
        hud.close_inventory()
        frames(2)
        app.close_world(true)
        app.open_world("PekaTest")
        app.sleep_until(function() return block.get(x,y,z)~=-1 end)
        frames(8)
        pid=hud.get_player()
        case=require("peka:chassis")
        box=assert(case.get(x,y,z))
        -- A first click must work even without on_block_present.
        if not monitors and not game and os.getenv("D2_DESK")~="yes" then
            require("peka:monitors").reset()
        end
        start()
        if monitors then floppy()
        else
            assert(pc.restored,pc.wakeError or "Не восстановилось состояние ПК")
            if os.getenv("D2_DESK")=="yes" then
                wait("Возврат к окнам",function(p) return p.inputMode==11 and p.width==640 end)
            elseif game then text("C:/>")
            else text("Черновик только в памяти") end
        end
        return pc,panel,box
    end
    local function swap(name,shot)
        test.click(panel.cabinet)
        frames(2)
        local form=env("case")
        if name then
            for _,choice in ipairs(case.available(pid,8)) do
                if choice.part==name then
                    form.quick_install(player.get_inventory(pid),choice.slot)
                    break
                end
            end
            assert(case.get(x,y,z).parts.medium==name,"Не вставлен диск "..name.."   "..form.document.state.text)
            assert(form.document.medium.visible and form.document.medium.src==item.icon(item.index("peka:"..name)),"Неверная иконка диска")
        else form.take_out(8) end
        if shot then shoot(shot) end
        form.power_on()
        frames(2)
    end
    local function desk()
        -- Installation starts a fresh boot with a new display window.
        wait("Загрузка с HDD",function(machine) return machine.bios or machine.frame end)
        panel=env("display").document
        assert(loadstring(file.read("script:desk_display.lua"),"@tests/desk_display.lua"))()(
            pc,panel,input,wait,shoot,frames,test,screen,click,reopen,box,swap)
        hud.close_inventory()
    end
    start()
    if os.getenv("D2_DESK")=="yes" and os.getenv("D2_BOOT_HDD")=="yes" then
        test.press("enter")
        return desk()
    end
    floppy()
    if monitors then
        command("time","UTC")
        return assert(loadstring(file.read("script:monitors.lua"),"@tests/monitors.lua"))()
            .check(box,pid,pc,input,wait,shoot,frames,test,reopen,floppy)
    end
    if not game then shoot("os-setup") end
    test.press("enter")
    wait("Подтверждение",function(m) return installer(m)=="format" end)
    -- test.fill also sends Enter, which can accept the restart dialog.
    click(180,319)
    wait("Окончание установки",function(machine) return installer(machine)=="done" end,12)
    assert(inventory.get_data(box.inv,6,"peka:medium"))
    local previous=pc
    test.click(panel.cabinet)
    frames(2)
    local ui=env("case")
    test.click(ui.document.part8,{button="right"})
    assert(not case.get(x,y,z).parts.medium and not ui.document.medium.visible,"Установочная дискета осталась в приводе")
    test.click(ui.document.start)
    frames(3)
    panel=env("display").document
    assert(pc==previous and installer(pc)=="done")
    click(438,319)
    wait("Перезагрузка установщика",function(machine) return machine~=previous and machine.bios and machine.bus end,12)
    test.click(env("display").document.cabinet)
    frames(2)
    ui=env("case")
    ui.power_off()
    wait("Штатное выключение после установки",function() return not terminal.powered(box) end)
    pc=nil
    if os.getenv("D2_DESK")~="yes" then
        profile.pressed=function(name) return name=="key:left-shift" end
    end
    ui.power_on()
    assert(not pc and ui.document.start.text==gui.str("case.screen","peka"))
    ui.power_on()
    if os.getenv("D2_DESK")=="yes" then return desk() end
    text("C:/>")
    profile.pressed=nil
    assert(pc.bus.source.kind==5)
    print("D2_OK","Установка PekOS на заводской HDD и запуск без дискеты")
    command("dev",os.getenv("D2_RASTER")=="no" and "M1" or "D2 Graphics")
    if game then
        local check=assert(loadstring(file.read("script:install_check.lua"),"@install_check.lua"))()
        return check{box=box,pid=pid,pc=pc,panel=panel,case=case,swap=swap,frames=frames,
            command=command,text=text,reopen=reopen,input=input,wait=wait,shoot=shoot,
            test=test,click=click,profile=profile}
    else
        swap("d2_data")
        command("install A:","Установка завершена")
        swap(false)
        command("hello мир","Привет, мир!")
        command("edit note.txt","Pek Edit")
        input("Проверка записи на HDD")
        text("Проверка записи на HDD")
        test.press("f2")
        text("Записано")
        shoot("os-editor")
        -- Save with the window open. On the next line, rely on world exit to save the edit.
        local now=time.precise_time()
        app.save_world()
        local snapshot=pack.data_file("peka","hibernate/pc_"..x.."_"..y.."_"..z..".d2h")
        local size=file.length(require("peka:publication").active(snapshot))
        assert(size>0 and size<pc.system.bytes,"Нет разреженного снимка ПК")
        print("D2_OK","Снимок памяти и устройств",size,"байт, сохранение мира",
            math.floor(1000*(time.precise_time()-now)+0.5),"мс")
        input("Черновик только в памяти")
        text("Черновик только в памяти")
    end
    reopen()
    assert(pc.textMode and pc.bus.source.kind==5)
    shoot("os-resume")
    test.press("escape")
    text("Закрыть без сохранения")
    input("y")
    text("C:/>")
    assert(hud.is_inventory_open(),"Esc закрыл окно компьютера")
    command("dir","games")
    command("type note.txt","Проверка записи на HDD")
    assert(not screen(pc):find("Черновик только в памяти",1,true),"Черновик сам записался на HDD")
    print("D2_OK","После гибернации остался несохранённый черновик, на HDD осталась исходная версия")
    command("hello мир","Привет, мир!")
    shoot("os-shell")
    hud.close_inventory()
    world.set_day_time(.52)
    player.set_flight(pid,true)
    player.set_selected_slot(pid,8)
    player.set_pos(pid,x+2.13,y+.48,z+2.61)
    player.set_rot(pid,31,-25)
    frames(8)
    local group=require("peka:monitors").at(x+1,y,z)
    assert(group.desktop and group.source.key==box.key and group.texture==pc.displays[0].name)
    local previousCamera=player.get_camera(pid)
    assert(events.emit("peka:keyboard.interact",x+1,y,z+1,pid))
    frames(3)
    assert(panel.world.visible and not panel.bezel.visible and pc.focusOutput==0)
    assert(panel.bar.visible and panel.leave.visible)
    local view=require("peka:view")
    local camera=cameras.get(player.get_camera(pid))
    assert(camera:get_name()=="peka:keyboard" and view.zoom()>1)
    assert(pc.speakers and #pc.speakers==1 and pc.speakers[1].x==x+1)
    shoot("dm140-aim")
    assert(view.zoom(),"Во время настройки камера закрылась")
    local front=camera:get_front()
    view.adjust(64,-24,1)
    local moved=camera:get_front()
    assert(moved[1]>front[1] and moved[2]>front[2] and camera:get_zoom()<.6)
    view.adjust(-64,24,0)
    test.press("enter")
    local controls=require("peka:controls")
    assert(not controls.adjusting())
    test.press(controls.key:sub(5))
    assert(controls.adjusting() and view.zoom()>2)
    test.click(panel.world)
    assert(not controls.adjusting())
    command("time","UTC")
    shoot("dm140")
    print("D2_OK","Клавиатура работает через настольный DM 140 в угловой расстановке")
    input("video")
    wait("Изображение на DM 140",function() return pc.width==640 and pc.height==480 and pc.inputMode==3 end)
    frames(3)
    shoot("dm140-video")
    -- Both automatic aim and the zoomed ray should hit the center of the glass.
    local updates=pc.displays[0].updates
    test.click(panel.world)
    wait("Клик по стеклу DM 140",function() return pc.displays[0].updates>updates end)
    local cursor=pc.card[0].cursor
    -- video.c sets the crosshair hotspot to (8, 8).
    local cx,cy=cursor.x+8,cursor.y+8
    assert(math.abs(cx-320)<=2 and math.abs(cy-240)<=2,"Координаты мыши на DM 140   "..cx.." / "..cy)
    print("D2_OK","Центр стекла DM 140 при взгляде сбоку",cx,cy)
    test.press("escape")
    wait("Возврат с DM 140",function() return pc.textMode end)
    test.click(panel.leave)
    frames(2)
    assert(not hud.is_inventory_open() and pc.queued and case.valid(box))
    assert(player.get_camera(pid)==previousCamera and not view.zoom())
    assert(pc.sound.gain>0 and not pc.sound.suspended,"Встроенные динамики DM 140 замолчали в фоне")
    block.destruct(x+1,y,z,pid)
    wait("Отключение динамиков DM 140",function() return not pc.speakers and pc.sound.suspended end)
    print("D2_OK","Динамики DM 140 работают в фоне до отключения монитора")
    assert(block.get(x+1,y,z+1)==block.index("peka:keyboard"))
    print("D2_OK","Работают ввод UTF-8, редактор, F2, Esc и чтение файла после повторного входа в мир")
end

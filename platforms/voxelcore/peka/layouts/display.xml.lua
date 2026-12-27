local terminal=require("peka:terminal")
local controls=require("peka:controls")
local bezel=require("peka:bezel")
local ethernet=require("peka:ethernet")
local multiplayer=require("peka:multiplayer")
local position,powered,meter,keyboard,model,lastClick
local surface,width,height,source,since,first,hint
local handheld,notebook
local portable=require("peka:handheld")
local handView=require("peka:hand_view")

local function indicators()
    local client=multiplayer.client
    local viewing=client and not (client.session and client.session.control)
    document.lamp.visible=powered
    document.power.enabled=not viewing
    document.power.tooltip=viewing and "Только просмотр" or powered and "Выключить компьютер" or "Включить компьютер"
    document.meter.visible=powered and meter
end

function remote_update()
    indicators()
    hint=terminal.tip()
    document.info.tooltip=hint or model
end

function toggle_fps()
    meter=not meter
    since=nil
    document.rate.text="--- FPS"
    indicators()
end

function open_case()
    if handheld then return hud.close_inventory() end
    hud.close_inventory()
    if notebook then
        local box=require("peka:chassis").get(position[1],position[2],position[3])
        if box and not box.folded then
            local _,reason=require("peka:notebook").toggle(box)
            if reason then gui.alert(reason) end
        end
        return
    end
    terminal.openCase(position[1],position[2],position[3])
end

function input_changed(text)
    if text and text~="" then
        controls.text(text)
        document.typing.text=""
    end
end

function control_key(code)
    return controls.control(code)
end

function screen_click(button)
    if handheld and handheld.device then return handView.click(button) end
    -- Клики мыши, запрошенные программой, всегда принадлежат ей
    if button==1 and not keyboard and controls.freePointer() then
        local now=time.precise_time()
        if lastClick and now-lastClick<.32 then
            lastClick=nil
            bezel.fullscreen()
        else lastClick=now end
        return
    end
    lastClick=nil
    controls.click(not keyboard and document.glass,button)
end

function turn(i,delta)
    bezel.turn(i,delta)
end

function fullscreen()
    bezel.fullscreen()
end

function change_fit()
    bezel.fit()
end

function leave()
    controls.leave()
end

local function consent(q,ready)
    if q and not ready then ethernet.describe(document,q) end
    document.allow.enabled=ready==true
    document.consent.visible=q~=nil
end

function decide(allow)
    controls.decide(allow)
end

local function clear()
    if surface then surface:unbind_texture() end
    surface,width,height,source,since,hint=nil,nil,nil,nil,nil,nil
    document.screen.visible=false
    document.output.visible=false
    document.rate.text="--- FPS"
    document.info.tooltip=model
end

local function display(pixels,index,info,message,h,shared)
    if keyboard and pixels then return end
    if not pixels then
        if index=="restart" then return clear() end
        if keyboard and index=="signal" then return end
        if keyboard then return hud.close_inventory() end
        if index=="signal" then
            clear()
            document.output.text="Нет сигнала    Выход "..info
            document.output.visible=true
            return
        end
        powered=false
        indicators()
        if index=="off" then return clear() end
        if index=="halt" and not message and surface then
            document.info.tooltip="Код завершения   "..tostring(info)
            return
        end
        clear()
        if index=="halt" then
            local result=(message or ""):gsub("[^ -~]"," "):match("^%s*(.-)%s*$")
            document.output.text=(result=="" and "Программа завершена" or result:sub(1,46))
                .."    Код выхода   "..tostring(info)
        else
            document.output.text=tostring(index).." "..tostring(info)
        end
        document.output.visible=true
        return
    end
    if not width then indicators() end
    if width~=info or height~=h or source~=shared then
        if surface then surface:unbind_texture() end
        width,height,source,surface=info,h,shared,nil
        local texture=shared
        if not texture then
            texture="peka_display_"..width
            if width==640 and h==400 then surface=document.large.data
            elseif width==320 and h==200 then surface=document.surface.data
            else surface=Canvas({width,h}) end
            surface:create_texture(texture)
        end
        bezel.dimensions(width,h)
        document.screen.src=texture
        document.screen.visible=true
        document.output.visible=false
        since=nil
        indicators()
    end
    if surface then
        surface:set_data(Bytearray(pixels))
        surface:update()
    end
    local tip=terminal.tip()
    if hint~=tip then
        hint=tip
        document.info.tooltip=tip or model
    end
    if meter then
        local now=time.precise_time()
        if not since then
            since,first=now,index
        elseif now-since>=1 then
            document.rate.text=string.format("%.1f FPS",(index-first)/(now-since))
            since,first=now,index
        end
    end
end

local function power_on()
    powered=true
    clear()
    terminal.open(position[1],position[2],position[3],display,
                  position[4],position[5],position[6],position[7],keyboard,handheld)
    indicators()
end

function toggle_power()
    if not powered then return power_on() end
    local client=multiplayer.client
    if client then return client:command("stop") end
    local box=handheld or require("peka:chassis").get(position[1],position[2],position[3])
    if not box then return hud.close_inventory() end
    local _,reason=terminal.shutdown(box)
    if reason then document.power.tooltip=reason end
end

function on_open(x,y,z,head,mx,my,mz,external)
    -- Движок дополняет пропущенные аргументы нулями
    lastClick=nil
    handheld=external==7 and portable.held() or nil
    if handheld and handheld.device then return handView.open(document,handheld,consent) end
    local style=require("peka:chassis").style(block.get(x,y,z))
    notebook=handheld~=nil or style and style.layout.portable
    keyboard=external==2
    local target,selected
    if keyboard then
        selected,target=require("peka:monitors").target(mx,my,mz)
        if selected then head=selected.output end
    end
    -- Переносной PT 80 и прямой запуск не привязаны к блоку экрана.
    position=(not handheld and external and external~=0 and external~=3) and {x,y,z,head,mx,my,mz} or {x,y,z}
    model=bezel.open(document,handheld and 6 or external)
    document.cabinet.tooltip=notebook and "Закрыть крышку" or "Открыть корпус"
    controls.open(document.root,bezel.capture,document.typing,not keyboard and document.glass,document.pointer,consent)
    meter=terminal.showFps()
    power_on()
    if keyboard then controls.position(target,selected,mx.."/"..my.."/"..mz) end
end

function on_close()
    controls.close()
    local device=handheld and handheld.device
    if device then handView.close() else bezel.close() end
    terminal.close(true)
    if handheld then
        portable.close()
        handheld=nil
    end
    if not device then clear() end
end

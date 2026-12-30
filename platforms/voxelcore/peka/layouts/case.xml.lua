local text=require("peka:text")
local chassis=require("peka:chassis")
local terminal=require("peka:terminal")
local multiplayer=require("peka:multiplayer")
local hardware=chassis.hardware
local bay=require("peka:bay")
local labels={"case.board","case.cpu","case.ramA","case.ramB","case.video","case.audio","case.hdd","case.bay"}
local box,pid,bag,built,notice
local checked,held,wasPowered,wasRunning,untilTime
local selected,grid
local modes={[0]="case.normal","case.fast","case.paused"}
local hints={[0]="case.shared","case.priority","case.sleep"}

local function highlight()
    local choice=selected
    if not box.remote then
        local hand=hud.get_exchange_inventory()
        held=inventory.get(hand,0)
        choice=chassis.choice(hand,0)
    end
    for i=1,#labels do
        local fits=choice and chassis.action(box,i,choice.part)
        document["part"..i].color=fits and {83,143,118,152} or {0,0,0,97}
    end
end

-- In multiplayer, items stay in the backpack until the server confirms the move. Draw the same
-- rows without a local transfer inventory.
local function backpack()
    if not grid then
        grid={}
        for i=0,39 do
            local x,y=i%10*52,i<10 and 164 or (math.floor(i/10)-1)*52
            document.remoteBag:add(string.format([[
                <container id="bag%d" pos="%d,%d" size="48,48" color="#00000061" hover-color="#ffffff30"
                    onclick="select_slot(%d)" onrightclick="select_slot(%d)">
                    <image id="bagIcon%d" size="48,48" interactive="false" src=""/>
                    <label id="count%d" pos="0,25" size="46,22" align="right" interactive="false"/>
                </container>]],i,x,y,i,i,i,i))
        end
    end
    for i=0,39 do
        local id,n=inventory.get(bag,i)
        if selected and selected.slot==i and selected.id~=id then selected=nil highlight() end
        local mark=selected and selected.slot==i
        local state=id.."/"..n.."/"..tostring(mark)
        if grid[i]~=state then
            grid[i]=state
            local cell,icon=document["bag"..i],document["bagIcon"..i]
            cell.color=mark and {83,143,118,152} or {0,0,0,97}
            cell.tooltip=id~=0 and gui.str(item.caption(id)) or ""
            icon.visible=id~=0
            if id~=0 then icon.src=item.icon(id) end
            document["count"..i].text=n>1 and tostring(n) or ""
        end
    end
end

-- VoxelCore owns the bottom grid and the held item. Validate every move into the upper slots,
-- including Shift-clicks and drive swaps.
local function build()
    if built then return end
    for i=1,#labels do
        local x=math.floor((i-1)*(522-58)/(#labels-1)+.5)
        local badge=i==hardware.bay and [[<image id="medium" pos="24,24" size="24,24" src="" interactive="false"/>]] or ""
        document.slots:add(string.format([[
            <container id="part%d" pos="%d,0" size="48,48" color="#00000061" hover-color="#ffffff30"
                pressed-color="#ffffff45" onclick="click_slot(%d)" onrightclick="take_out(%d)">
                <image id="icon%d" size="48,48" src="" interactive="false"/>%s
            </container>]],i,x+5,i,i,i,badge))
        document.slots:add(string.format([[
            <label id="slotName%d" pos="%d,50" size="58,22" align="center" color="#cbcbbfff" interactive="false"/>]],i,x))
    end
    built=true
end

local function valid()
    if box and chassis.valid(box) and hud.get_player()==pid and player.get_inventory(pid)==bag then return true end
    hud.close_inventory()
    return false
end

local function refresh(message)
    if not valid() then return end
    local asleep=terminal.asleep(box)
    local powered=asleep or terminal.powered(box)
    local ready
    if box.remote then ready=box.ready or nil else ready=terminal.plan(box) end
    local parts=box.parts
    local installed=hardware.parts[parts[2]]
    local cpu=installed and installed[2].."   " or ""
    local ram=hardware.memory(parts)/1048576
    local running=terminal.inBackground(box)
    wasPowered,wasRunning=terminal.powered(box),running
    untilTime=message and time.precise_time()+3 or nil
    local screen=wasPowered and terminal.screen(box)
    local stalled=terminal.stalled(box)
    local state=stalled and "case.stalled" or asleep and "case.asleep" or running and "case.running"
        or powered and "case.paused" or "case.inactive"
    local status=cpu..(ram>0 and ram.." "..text("case.mib").."   " or "")..text(state)
    document.state.text=text(message or terminal.fault(box)) or status
    document.state.color=message and {255,211,149,255} or {192,193,182,255}
    document.cover.text=box.open and text("case.close") or text("case.open")
    document.start.text=asleep and text("case.resume") or not powered and text("case.start")
        or screen and text("case.screen") or running and text("case.paused") or text("case.resume")
    document.start.visible=not stalled or not not screen
    document.start.enabled=powered or ready~=nil
    document.off.visible=powered and not asleep
    local mode=chassis.background(box)
    document.background.enabled=not not parts[1]
    document.background.text=text("case.bg").."   "..(parts[1] and text(modes[mode]) or "-")
    document.background.tooltip=parts[1] and text(hints[mode]) or text("case.missing")
    highlight()
    for i,label in ipairs(labels) do
        local cell,icon=document["part"..i],document["icon"..i]
        local part=parts[i]
        local id=part and (box.remote and box.items[i] or inventory.get(box.inv,i-1))
        local empty=i==5 and parts[1] and "case.integrated" or "case.free"
        cell.tooltip=id and gui.str(item.caption(id)) or text(label).."   "..text(empty)
        local spec=part=="d2_video" and text("case.graphics") or part=="d2_fdd" and text("case.floppy")
        if i==hardware.bay then
            if not part then spec="FDD+, HD32, HD128" end
            local medium=bay.read(box)
            document.medium.visible=medium~=nil
            if medium then
                document.medium.src=item.icon(item.index(medium.name))
                spec=gui.str(item.caption(item.index(medium.name))).."   "..text("case.eject")
            end
        end
        if spec then cell.tooltip=cell.tooltip.."   "..spec end
        if asleep then cell.tooltip=cell.tooltip.."   "..text("case.wake") end
        icon.visible=not not id
        if id then icon.src=item.icon(id) end
    end
end

function remote_update(message)
    if box and box.remote then refresh(message) end
end

function show(target,message)
    notice=message
    box,pid=target,hud.get_player()
    bag=player.get_inventory(pid)
    if box.remote then hud.show_overlay("peka:case",false,{box.x,box.y,box.z})
    else hud.open("peka:case",true,bag) end
end

local function update()
    local now=time.precise_time()
    if now<checked then return end
    checked=now+.08
    if not valid() then return end
    if box.remote then backpack() end
    if terminal.powered(box)~=wasPowered or terminal.inBackground(box)~=wasRunning
        or (untilTime and now>=untilTime) then refresh()
    elseif not box.remote and inventory.get(hud.get_exchange_inventory(),0)~=held then highlight() end
end

function on_open()
    build()
    document.off.text=text("case.off")
    document.cover.tooltip=text("case.cover")
    document.off.tooltip=text("case.power")
    for i,label in ipairs(labels) do document["slotName"..i].text=text(label) end
    document.title.text=box.layout.rear and text("a14") or text("case.title")
    document.remoteBag.visible=not not box.remote
    if box.remote then backpack() end
    checked=0
    terminal.watchCase(update)
    refresh(notice)
    notice=nil
end

function on_close()
    if box and box.remote and multiplayer.client then multiplayer.client:close() end
    selected=nil
    terminal.watchCase(nil)
    box,pid,bag=nil,nil,nil
end

local function exchange(index,choice,hand)
    if not valid() then return end
    if box.remote then
        selected=nil
        highlight()
        return multiplayer.client:command("exchange",index,choice)
    end
    local _,reason=terminal.exchange(box,pid,index,choice,hand)
    refresh(reason)
end

function take_out(index)
    if not valid() or not box.parts[index] then return end
    if not box.remote and inventory.get(hud.get_exchange_inventory(),0)~=0 then return refresh("case.hand") end
    exchange(index)
end

function click_slot(index)
    if input.is_pressed("key:left-shift") or input.is_pressed("key:right-shift") then return take_out(index) end
    if box.remote then return exchange(index,selected) end
    local hand=hud.get_exchange_inventory()
    exchange(index,chassis.choice(hand,0),hand)
end

function select_slot(i)
    if not valid() or not box.remote then return end
    if input.is_pressed("key:left-shift") or input.is_pressed("key:right-shift") then return quick_install(bag,i) end
    if selected and selected.slot==i then selected=nil else selected=chassis.choice(bag,i) end
    backpack()
    highlight()
end

function quick_install(inv,slot)
    if inv~=bag or not valid() then return end
    if not box.remote and inventory.get(hud.get_exchange_inventory(),0)~=0 then return refresh("case.hand") end
    local choice=chassis.choice(inv,slot)
    if not choice then return end
    local target=chassis.target(box.parts,choice.part)
    if target then return exchange(target,choice) end
    refresh("case.wrong")
end

function toggle_cover()
    if not valid() then return end
    if box.remote then return multiplayer.client:command("cover") end
    local _,message=chassis.cover(box,not box.open)
    refresh(message)
end

function power_off()
    if not valid() then return end
    if box.remote then return multiplayer.client:command("stop") end
    local _,reason=terminal.shutdown(box)
    refresh(reason)
end

function change_background()
    if not valid() or not box.parts[1] then return end
    if box.remote then return multiplayer.client:command("background") end
    local _,reason=terminal.setBackground(box,(chassis.background(box)+1)%3)
    refresh(reason)
end

function power_on()
    if not valid() then return end
    local pos=terminal.powered(box) and terminal.screen(box)
    if box.remote then return multiplayer.client:command(pos and "display" or "start") end
    if pos then
        hud.close_inventory()
        hud.show_overlay("peka:display",false,pos)
        return
    end
    -- Keep button clicks from reaching the targeted block.
    local _,message=terminal.start(box)
    refresh(message)
end

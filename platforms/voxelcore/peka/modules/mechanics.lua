-- The world owns the case sounds independently of the guest sound card.
local M={}
local interior=require("peka:interior")
local settings=require("peka:preferences")
local panels=require("voxelcore.peka.modules.panels")
local running={}
local rotors={}
local coast=.72
local nearest={}
local nextTick=0
local volume=math.min(100,math.max(0,require("peka:config").mechanicsVolume))/100
local level=.46*volume
local function play(p,name,pitch,gain)
    if not audio or not vc.is_client() or volume==0 then return end
    return audio.play_sound("peka/"..name,p.x+.5,p.y+.5,p.z+.5,
        level*(gain or 1),pitch or 1,"regular",name=="fan")
end
M.play=play

local function rotation(seconds)
    return seconds-.33*(1-math.exp(-seconds/.33))
end

local function silence(pc)
    if pc.fan then
        audio.stop(pc.fan)
        pc.fan,pc.fanLevel,pc.pitch=nil,nil,nil
    end
    if pc.lamps then interior.dark(pc) end
end

function M.start(pc)
    if not hud or not vc.is_client() then return end
    running[pc]=true
    local now=time.precise_time()
    pc.mechanicalStart=now
    local prior=rotors[pc.box.key]
    if prior then
        rotors[pc.box.key]=nil
        if prior.box.inv==pc.box.inv and pc.box.warm then
            pc.mechanicalStart=prior.mechanicalStart
            pc.fan,pc.fanLevel,pc.pitch=prior.fan,prior.fanLevel,prior.pitch
            pc.fanPitch=prior.fanPitch
        else
            silence(prior)
        end
    end
    pc.noise=(pc.box.inv or 0)%65536
    pc.traffic=0
    if not pc.waking then
        if not pc.box.warm then pc.startSound=play(pc.box,pc.box.layout.quiet and "switch" or "power_on") end
        pc.post=pc.bios and pc.frames
    end
    pc.box.warm=nil
    nextTick=0
end

function M.stop(pc,quiet)
    if not running[pc] then return end
    if pc.audible and (not quiet or quiet=="reset") and not pc.box.hand then
        -- Retain the spinning parts only. A released machine can free its memory immediately.
        rotors[pc.box.key]={box=pc.box,mechanicalStart=pc.mechanicalStart,
            released=quiet~="reset" and time.precise_time() or nil,
            fan=pc.fan,fanLevel=pc.fanLevel,pitch=pc.pitch,fanPitch=pc.fanPitch}
        pc.fan=nil
    end
    silence(pc)
    if pc.startSound and audio.is_playing(pc.startSound) then audio.stop(pc.startSound) end
    if not quiet and pc.audible then play(pc.box,pc.box.layout.quiet and "shutdown" or "power_off") end
    running[pc]=nil
    for i,other in ipairs(nearest) do
        if pc==other then table.remove(nearest,i) break end
    end
end

function M.release(box)
    local rotor=rotors[box.key]
    if rotor then rotor.released=time.precise_time() end
end

local function windDown(now)
    for k,m in pairs(rotors) do
        local t=math.min(1,math.max(0,now-(m.released or now))/coast)
        local age=now-m.mechanicalStart
        local speed=1-math.exp(-(age-t*coast)/.33)
        local spin=rotation(age-t*coast)+speed*coast*t*(1-t/2)
        interior.spin(m.box,spin)
        if t==1 then
            silence(m)
            rotors[k]=nil
        elseif m.fan and t>0 then
            audio.set_volume(m.fan,level*m.fanLevel*(1-t)^2)
            audio.set_pitch(m.fan,m.pitch*(1-.54*t))
        end
    end
end

function M.remove(key)
    local rotor=rotors[key]
    if rotor then
        silence(rotor)
        rotors[key]=nil
    end
end

function M.reset()
    for _,m in pairs(rotors) do silence(m) end
    rotors={}
    for pc in pairs(running) do M.stop(pc,true) end
    running,nearest={},{}
    nextTick=0
end

-- An open monitor preserves stereo. In the background play only the nearest enabled speaker pair
-- per computer.
function M.route(pc,x,y,z)
    if not pc.sound then return end
    if pc.sound.output and pc.sound.output.remote then
        if (pc.viewed or pc.listeners) and pc.clock then pc.sound:resume() else pc.sound:suspend() end
        return
    end
    local speakers=pc.speakers
    if pc.queued and speakers and not x and hud then x,y,z=player.get_pos(hud.get_player()) end
    local gain
    if pc.queued then gain=x and panels.gain(speakers,nil,x,y,z) or 0
    else gain=panels.gain(speakers,pc.audioDisplay) end
    gain=gain*settings.volume/100
    pc.sound:setGain(gain)
    if pc.queued then
        if gain>0 then pc.sound:resume() else pc.sound:suspend() end
    end
end

function M.volume()
    for pc in pairs(running) do M.route(pc) end
end

-- Short sector bursts sound like one seek. Keep a per-machine sequence independent of the game's
-- RNG.
local function variation(pc)
    pc.noise=(pc.noise*25173+13849)%65536
    return pc.noise/65536
end

local function motor(pc,d,now,gain)
    if not d or not d.travel then return end
    local travel=d.travel
    d.travel=nil
    if not pc.audible or now<(d.quietUntil or 0) then return end
    if d.kind==6 then
        local full=not d.quietUntil or now>d.quietUntil+1 or travel>=36
        play(pc.box,full and "floppy" or "step",.96+variation(pc)*.075,gain)
        d.quietUntil=now+.65+variation(pc)*.13
    elseif travel>0 or not d.quietUntil or now>d.quietUntil+.75 then
        local sound
        if travel>=128 then
            pc.returning=not pc.returning
            sound=pc.returning and "seek_long" or "seek_back"
        else
            pc.shortSeek=not pc.shortSeek
            sound=pc.shortSeek and "seek_short" or "seek"
        end
        play(pc.box,sound,.93+variation(pc)*.13,gain)
        d.quietUntil=now+.115+variation(pc)*.13
    end
end

local function update(pc,now,gain)
    local fdd,hdd,second
    if pc.bus then fdd,hdd,second=pc.bus.drive,pc.bus.hdd,pc.bus.secondary end
    local bytes=pc.nic and pc.nic.tx+pc.nic.rx or 0
    if pc.audible then
        local mask=((hdd and hdd.travel or second and second.travel) and 1 or 0)+(fdd and fdd.travel and 2 or 0)
                   +(bytes~=pc.traffic and 4 or 0)
        if not pc.box.hand and (mask~=0 or pc.lamps) then interior.activity(pc,mask,now) end
        if volume>0 and audio then
            local t=math.max(0,now-pc.mechanicalStart)
            local speed=1-math.exp(-t/.33)
            local target=gain*(pc.box.layout.quiet and .107 or .154)*(.08+.92*speed)
            if not pc.fan or not audio.is_playing(pc.fan) then
                pc.fanPitch=(pc.box.layout.quiet and .86 or .95)+variation(pc)*.055
                pc.pitch=pc.fanPitch*(.63+.37*speed)
                pc.fan=play(pc.box,"fan",pc.pitch,target)
                pc.fanLevel=target
            else
                if math.abs(pc.fanLevel-target)>.0005 then
                    audio.set_volume(pc.fan,level*target)
                    pc.fanLevel=target
                end
                local pitch=pc.fanPitch*(.63+.37*speed)
                if math.abs(pc.pitch-pitch)>.001 then
                    audio.set_pitch(pc.fan,pitch)
                    pc.pitch=pitch
                end
            end
        end
    else silence(pc) end
    pc.traffic=bytes
    -- Beep after the first firmware frame. Resuming from sleep skips POST.
    if pc.post and pc.frames>pc.post then
        if pc.audible then play(pc.box,"post",1,gain) end
        pc.post=nil
    end
    motor(pc,fdd,now,gain)
    motor(pc,hdd,now,gain)
    motor(pc,second,now,gain)
end

-- Play at most four nearby cases. Only installed parts spin under the cover.
function M.tick()
    if not hud or not (next(running) or next(rotors)) then return end
    local now=time.precise_time()
    if next(rotors) then windDown(now) end
    if not next(running) then return end
    for pc in pairs(running) do
        if interior.visible(pc.box) then interior.spin(pc.box,rotation(now-pc.mechanicalStart)) end
    end
    if now<nextTick then return end
    nextTick=now+.15
    local x,y,z=player.get_pos(hud.get_player())
    if not x then return end
    for i=#nearest,1,-1 do nearest[i]=nil end
    for pc in pairs(running) do
        local p=pc.box
        if pc.queued and pc.speakers then M.route(pc,x,y,z) end
        pc.audible=false
        local d=(p.x+.5-x)^2+(p.y+.5-y)^2+(p.z+.5-z)^2
        if d<12^2 then
            pc.distance=d
            local i=1
            while nearest[i] and nearest[i].distance<=d do i=i+1 end
            if i<=4 then
                table.insert(nearest,i,pc)
                nearest[5]=nil
            end
        end
    end
    for _,pc in ipairs(nearest) do pc.audible=true end
    local gain=1/math.sqrt(math.max(1,#nearest))
    for pc in pairs(running) do update(pc,now,gain) end
end

return M

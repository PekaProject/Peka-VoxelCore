local platform = require("peka:platform")
local readKeys = require("peka:keyboard")
local controls = require("peka:controls")
local monitors = require("peka:monitors")
local ethernet = require("peka:ethernet")
local mechanics = require("peka:mechanics")
local chassis = require("peka:chassis")
local storage = require("peka:storage")
local usb = require("peka:usb_api")
local sleep = require("peka:sleep")
local config = require("peka:config")
local multiplayer = require("peka:multiplayer")
local hardware = chassis.hardware
local session = {}
local profile = {}
local faults = {}
local starting, returning, lastStart = {}, {}, nil
local resetting = {}
local watching, touched = {}, {}
local pool, load_part, firmware, current, computer, upload, grant, used
local output, focus, shown, texture, caseUpdate, lastDraw

-- The host selects a profile before opening the first computer in the world.
function session.configure(options)
    assert(not pool and not load_part and not current, "ПК уже загружен")
    profile = options
end

function session.tip()
    if multiplayer.client then return multiplayer.client:tip() end
    if computer and computer.saveError then return "ПК не сохранён   " .. computer.saveError, true end
    if computer and computer.wakeError and computer.bios then return "Загрузка с нуля   " .. computer.wakeError, true end
    if profile.direct then return profile.tip or "display.controls" end
    if computer and computer.bios then
        if current and current.device and current.device.firmware then return current.layout.title end
        return "Peka M1"
    end
    local device = computer and computer.bus and computer.bus.source
    if device then return device.kind == 5 and "HDD" or "FDD" end
end

function session.plan(box)
    local bytes
    if box.device and box.device.firmware then
        bytes = box.device.firmware.ram
    elseif pool then
        bytes = pool.image.ram
    else
        firmware = firmware or platform.firmware(not profile.direct)
        -- This is a preview for the panel. The loader verifies the entire image again.
        if #firmware < 17 then return nil, "Ошибка образа D2IR" end
        local a, b, c, d = firmware:byte(10, 13)
        bytes = a + 256 * b + 65536 * c + 16777216 * d
    end
    return hardware.configure(box.parts, bytes)
end

function session.powered(box)
    if box.remote then return box.powered end
    local id = tostring(box.inv)
    return resetting[id] ~= nil or starting[id] ~= nil or (pool and pool.entries[id] ~= nil) or false
end

function session.stalled(box)
    if box.remote then return box.stalled end
    local pc = pool and pool.entries[tostring(box.inv)]
    return pc and pc.stalled
end

function session.asleep(box)
    if box.remote then return box.asleep end
    return not session.powered(box) and sleep.exists(box)
end

function session.inBackground(box)
    if box.remote then return box.running end
    local id = tostring(box.inv)
    if starting[id] then return not starting[id].pauseOnStart end
    local pc = pool and pool.entries[id]
    return pc and pc.queued
end

function session.showFps()
    return profile.showFps == true
end

local function stopped(id, pc, state, reason)
    sleep.discard(pc.box)
    mechanics.stop(pc)
    chassis.power(pc.box, false)
    monitors.detach(pc)
    if pc.powerRequest == "restart" then starting[id] = pc.box end
    if state == "halt" and reason == 0 then return end
    local frame = pc.cpu.stack[pc.cpu.depth]
    faults[id] = string.format("Остановка   %s   %s   %d/%d", state, tostring(reason), frame.fid, frame.pc)
    print("Peka", faults[id])
end

function session.fault(box)
    if box.remote then return box.fault end
    local id = tostring(box.inv)
    local pc = pool and pool.entries[id]
    if pc and pc.saveError then return "ПК не сохранён   " .. pc.saveError end
    return faults[id]
end

-- Standalone peripherals require a video output. A held portable monitor uses the first one.
function session.screen(box)
    if box.remote then return box.screen end
    local bag, slot = player.get_inventory(hud.get_player())
    if inventory.get(bag, slot) == item.index("peka:d2_pt80") then
        return { box.x, box.y, box.z, 0, 0, 0, 0, 3 }
    end
    local g = monitors.primary(box)
    if g then
        local c = g.cells[1]
        return { box.x, box.y, box.z, g.output, c.x, c.y, c.z, g.glass.mode }
    end
end

local function queue(pc)
    if pc.stalled then return end
    pc:releaseKeys()
    pc.saved = nil
    if not pc.clock then pc:startClock(time.precise_time) end
    if pc.priority then
        pc.fastGrant = hardware.budget(pc.hardware.speed, profile.credit or 2000000)
        pc.fastUsed = 0
    end
    pool:setBackground(tostring(pc.box.inv), true)
    mechanics.route(pc)
end

local function policy(pc, mode)
    pc.priority = mode == 1
    pc.background = mode ~= 2
end

-- Share the existing priority budget while a finger is down. Keep it briefly
-- after release so a paused desktop can consume both edges and draw the result.
local function restoreBudget(pc)
    if not touched[pc] then return end
    touched[pc] = nil
    local id = tostring(pc.box.inv)
    if not pool or pool.entries[id] ~= pc then return end
    pool:setBackground(id, false)
    pc.priority = false
    if pc ~= computer and not pc.stalled then
        if pc.viewed or pc.background then
            pool:setBackground(id, true)
        else
            pc:suspend()
        end
    end
end

function session.touch(pc)
    local id = tostring(pc.box.inv)
    if not pool or pool.entries[id] ~= pc or pc == computer or pc.viewed
        or pc.stalled or pc.waking or resetting[id] then return false end
    if not pc.priority then
        pool:setBackground(id, false)
        pc.priority = true
        queue(pc)
        touched[pc] = 0
    end
    if touched[pc] then touched[pc] = time.precise_time() + .55 end
    return true
end

function session.setBackground(box, mode)
    if not box.parts[1] or not chassis.background(box, mode) then return nil, "Ошибка записи на плату" end
    local id = tostring(box.inv)
    local pc = pool and pool.entries[id]
    if pc then
        touched[pc] = nil
        -- Dequeue before switching priority to release the previous quota.
        if pc.queued then pool:setBackground(id, false) end
        policy(pc, mode)
        if pc ~= computer and not pc.waking then
            if pc.viewed or pc.background then queue(pc) else pc:suspend() end
        end
    end
    return true
end

function session.start(box)
    if resetting[tostring(box.inv)] then return nil, "Нажата Reset" end
    if not chassis.valid(box) then return nil, "Корпус недоступен" end
    if box.folded then return nil, "Откройте крышку ноутбука" end
    local id = tostring(box.inv)
    if starting[id] then
        starting[id].pauseOnStart = not starting[id].pauseOnStart
        return true
    end
    local pc = pool and pool.entries[id]
    if pc then
        if pc.stalled then return true end
        if pc.queued then
            pool:setBackground(id, false)
            pc:suspend()
        else
            queue(pc)
        end
        return true
    end
    local config, message = session.plan(box)
    if not config then return nil, message end
    starting[id] = box
    return true
end

-- Restore a returning chunk in the same world. After a world restart, defer snapshots until first
-- use to avoid reading every machine at login.
function session.present(x, y, z)
    local k = chassis.key(x, y, z)
    if not returning[k] then return end
    local box = chassis.get(x, y, z)
    if box and box.inv == returning[k] and sleep.exists(box) then session.start(box) end
    returning[k] = nil
end

function session.flash(box, pid, port, insert)
    local pc = pool and pool.entries[tostring(box.inv)]
    return chassis.flash(box, pid, port, insert, pc)
end

local function speaker(model)
    if model and profile.sound ~= false then
        if multiplayer.server then return require("peka:multiplayer/audio").device(model == "d2_fm") end
        return require("peka:speaker")(profile.tracks, model == "d2_fm" and profile.fm ~= false)
    end
end

function session.exchange(box, pid, index, choice, hand)
    local pc = pool and pool.entries[tostring(box.inv)]
    if resetting[tostring(box.inv)] or starting[tostring(box.inv)] or (pc and pc.waking) then return nil, "Идёт запуск ПК" end
    if not pc and sleep.exists(box) then return nil, "Выключите или разбудите ПК" end
    local ok, reason = chassis.exchange(box, pid, index, choice, pc, hand)
    if not ok or not pc then return ok, reason end
    if index == 1 then
        session.remove(box.x, box.y, box.z)
        return true
    end
    pc.box, pc.saved, pc.saveError = box, nil, nil
    sleep.discard(box)
    -- The case attaches the HDD and bay module during the item transfer.
    if index ~= 7 and index ~= hardware.bay then
        local part = box.parts[index]
        local sound
        if index == 6 and not pc.stalled then sound = speaker(part) end
        hardware.replace(pc, index, part, sound)
        if index <= 6 then monitors.connect(pc) end
        if sound and not pc.clock then sound:suspend() end
    end
    return true
end

function session.watchCase(fn)
    caseUpdate = fn
end

function session.install(box, pid, held)
    if not hardware.media[held.part] then return end
    return session.exchange(box, pid, hardware.bay, held)
end

function session.openCase(x, y, z, message)
    if multiplayer.client then return multiplayer.client:interact(x, y, z, "case") end
    local box = chassis.get(x, y, z)
    if not box then return false end
    if box.layout.portable then
        if message then gui.alert(require("peka:text")(message)) end
        return true
    end
    gui.get_env("peka:case").show(box, message)
    return true
end

function session.close(keepStarting)
    if multiplayer.client then return multiplayer.client:close() end
    controls.bind(nil)
    if computer then
        if computer.sound then computer.sound:inputFrame(false) end
        computer.focusOutput, computer.focusPanel, computer.audioDisplay = nil, nil, nil
        computer.inputKeyboard = nil
        monitors.restore(computer)
    end
    if current and current.hand then
        if computer and not computer.waking then computer:suspend() end
    elseif keepStarting and current and not computer and chassis.valid(current) then
        -- The player may close the display before the BIOS gets its first slice.
        starting[tostring(current.inv)] = current
    elseif computer and computer.waking then
        starting[tostring(current.inv)] = current
    elseif computer and computer.background then
        queue(computer)
    elseif computer then
        computer:suspend()
    end
    current, upload, computer, grant, used = nil, nil, nil, nil, nil
    output, focus, shown, texture = nil, nil, nil, nil
end

function session.save()
    -- A network settings failure must not block machine snapshots.
    local ok, _, err = pcall(ethernet.save)
    if not ok then
        err = "Сбой записи настроек сети"
        print("Peka", err)
    end
    if not pool then return not err, err end
    for _, pc in pairs(pool.entries) do
        if pc.bus and pc.box then
            local _, reason = sleep.save(pc, pool)
            err = err or reason
        end
    end
    return not err, err
end

local function release(id, pc, quiet)
    monitors.detach(pc)
    mechanics.stop(pc, quiet)
    chassis.power(pc.box, false)
    pool:remove(id)
end

-- Release memory and devices only after saving. An interrupted wake leaves the last verified
-- snapshot intact.
function session.fold(box)
    local id = tostring(box.inv)
    local pc = pool and pool.entries[id]
    if pc then
        if not pc.waking and not pc.saved then
            local bytes, reason = sleep.save(pc, pool)
            if not bytes then return nil, reason or "Сон недоступен. Выключите ПК" end
        end
        if not sleep.exists(box) then return nil, "Не удалось сохранить сеанс" end
        release(id, pc, true)
    end
    starting[id], returning[box.key], faults[id] = nil, nil, nil
    return true
end

function session.remove(x, y, z, unloaded, quiet)
    local key = chassis.key(x, y, z)
    if not unloaded then
        local style = chassis.style(block.get(x, y, z))
        local serial = style and style.layout.portable and block.get_field(x, y, z, "serial")
        sleep.discard({ x = x, y = y, z = z, serial = serial })
        returning[key] = nil
    end
    local function leaving(box)
        return box and box.key == key and (not unloaded or not chassis.valid(box))
    end
    if leaving(current) then
        local sink = upload
        session.close()
        if sink then sink(nil, "ПК отключён", "") end
    end
    for id, state in pairs(resetting) do
        if leaving(state.box) then
            resetting[id] = nil
            mechanics.release(state.box)
            chassis.power(state.box, false)
        end
    end
    for id, box in pairs(starting) do
        if leaving(box) then starting[id] = nil end
    end
    if pool then
        for id, pc in pairs(pool.entries) do
            if leaving(pc.box) then
                if unloaded then
                    local _, reason = sleep.save(pc, pool)
                    if reason then faults[id] = "ПК не сохранён   " .. reason end
                    if (pc.queued or (pc.waking and pc.background)) and sleep.exists(pc.box) then
                        returning[key] = pc.box.inv
                    end
                end
                release(id, pc, unloaded or quiet)
            end
        end
    end
end

-- A short press requests shutdown even with the window closed. Cut power directly in firmware, in
-- programs without a handler or on a long press.
function session.shutdown(box, forced)
    if not chassis.valid(box) then return nil, "Корпус недоступен" end
    local id = tostring(box.inv)
    local pc = pool and pool.entries[id]
    if not forced then
        if pc and pc.waking then return nil, "Идёт восстановление" end
        if pc and pc:pressPower() then
            if pc ~= computer and not pc.queued then queue(pc) end
            return true
        end
        if not pc and session.asleep(box) then return nil, "Сначала возобновите работу" end
    end
    if current and current.inv == box.inv then
        local sink = upload
        session.close()
        if sink then sink(nil, "off") end
    end
    if box.hand then
        sleep.discard(box)
        if pc then release(id, pc, false) end
    else
        session.remove(box.x, box.y, box.z)
    end
    return true
end

-- Reset cuts execution on the leading edge. Only the owner can release it.
function session.resetKey(box, pid, down)
    local id = tostring(box.inv)
    local state = resetting[id]
    if state then
        if state.owner ~= pid or state.box.key ~= box.key then return false end
        if down then
            state.seen = time.precise_time()
            return true
        end
        resetting[id] = nil
        mechanics.release(state.box)
        local current = chassis.valid(box) and chassis.get(box.x, box.y, box.z)
        if current then
            current.warm = true
            local ok, err = session.start(current)
            if ok then return true end
            chassis.power(current, false)
            return nil, err
        end
    elseif down and chassis.valid(box) and session.powered(box) then
        session.remove(box.x, box.y, box.z, false, "reset")
        resetting[id] = { box = box, owner = pid, seen = time.precise_time() }
        chassis.power(box, true)
    end
    return true
end

function session.releaseReset(pid)
    for _,state in pairs(resetting) do
        if state.owner == pid or not pid and time.precise_time()-state.seen > 2 then
            session.resetKey(state.box, state.owner, false)
        end
    end
end

function session.button(box, action, long)
    if not chassis.valid(box) then return nil, "Корпус недоступен" end
    if action ~= "power" then return end
    if session.powered(box) then return session.shutdown(box, long) end
    if not long then return session.start(box) end
end

function session.reset()
    caseUpdate, lastDraw = nil, nil
    session.close()
    controls.reset()
    monitors.reset()
    mechanics.reset()
    if pool then pool:clear() end
    ethernet.reset()
    pool, load_part, firmware = nil, nil, nil
    profile = {}
    faults, starting, returning, resetting, lastStart = {}, {}, {}, {}, nil
    watching, touched = {}, {}
    chassis.clear()
    storage.reset()
    sleep.reset()
end

function session.state()
    return computer and computer.frames or 0, computer and (computer.stalled or computer.cpu.status)
end

local function finish(state, reason, keep)
    local serial = computer and computer.serial or ""
    local device = computer and computer.bus and computer.bus.source
    local message
    if state == "halt" and (reason == 0 or device) then
        session.exit, session.code = serial, reason
        if device then
            session.exitDevice = device.kind
            if not computer.frame then message = serial end
        end
    else
        session.failure = tostring(state) .. " " .. tostring(reason) .. " " .. serial
        print("Peka", session.failure)
    end
    local sink, box, started = upload, current, computer ~= nil
    local power = computer and computer.powerRequest
    session.close()
    if pool and box then
        local id = tostring(box.inv)
        starting[id] = nil
        if started and not keep then sleep.discard(box) end
        monitors.detach(pool.entries[id])
        mechanics.stop(pool.entries[id])
        chassis.power(box, false)
        pool:remove(id)
    end
    sink(nil, power or state, reason, message)
end

local function resume()
    if computer.stalled then return end
    computer.saved = nil
    computer.focusOutput = output
    computer.inputKeyboard = focus and focus[4] and chassis.key(focus[1], focus[2], focus[3]) or nil
    computer.audioDisplay = focus and not focus[4] and chassis.key(focus[1], focus[2], focus[3]) or nil
    mechanics.route(computer)
    controls.bind(computer)
    if not computer.clock then
        computer:startClock(time.precise_time)
    elseif computer.sound then
        computer.sound:resume()
    end
    if profile.seconds ~= math.huge then
        grant = hardware.budget(computer.hardware.speed, profile.credit or 2000000)
    end
end

local function show()
    monitors.render(computer)
    local frame, seq, w, h = computer:output(output)
    local shared = computer.displays[output]
    if frame then
        if seq == shown and shared == texture then return end
        shown, texture = seq, shared
        upload(frame, seq, w, nil, h, shared and shared.name)
    elseif (output ~= 0 or computer.hardware.outputs == 0) and shown ~= false then
        shown, texture = false, nil
        upload(nil, "signal", output + 1)
    end
end

function session.open(x, y, z, sink, head, mx, my, mz, keyboard, handheld)
    if multiplayer.client then return multiplayer.client:open(x, y, z, sink, head) end
    session.close()
    output = head or 0
    if mx then focus = { mx, my, mz, keyboard } end
    session.failure, session.exit, session.code, session.exitDevice = nil, nil, nil, nil
    current, upload = handheld or chassis.get(x, y, z), sink
    if not current then return finish("Корпус недоступен", "") end
    if resetting[tostring(current.inv)] then return finish("Нажата Reset", "") end
    if current.folded then return finish("Откройте крышку ноутбука", "") end
    starting[tostring(current.inv)] = nil
    computer = pool and pool.entries[tostring(current.inv)]
    if computer then
        restoreBudget(computer)
        pool:setBackground(tostring(current.inv), false)
        if not computer.waking then
            resume()
            show()
        end
    end
end

local function prepare(deadline)
    if pool then return true end
    if not load_part then
        firmware = firmware or platform.firmware(not profile.direct)
        load_part = platform.vm.loader(firmware)
    end
    while time.precise_time() < deadline do
        local ok, image = pcall(load_part)
        if not ok then
            load_part, firmware = nil, nil
            print("Ошибка загрузки Peka", image)
            return nil, "Ошибка D2IR"
        end
        if image then
            pool, load_part, firmware = platform.pool.new(image, config.worldRamMiB * 1048576), nil, nil
            return true
        end
    end
end

local function powerOn(current, background)
    if not chassis.valid(current) then return nil, "Корпус недоступен" end
    local config, message = session.plan(current)
    if not config then return nil, message end
    local pc, limit = pool:acquire(tostring(current.inv), current.device and current.device.firmware)
    if not pc then return nil, limit end
    faults[tostring(current.inv)] = nil
    pc.box, pc.hardware = current, config
    policy(pc, chassis.background(current))
    pc.sound = speaker(config.audio)
    if profile.resource then pc:attach(0, profile.resource) end
    local hdd, err = storage.mount(current, 7, config.hdd)
    if err then return nil, err end
    local disk, reason = storage.mount(current, hardware.bay, config.secondary or config.disk)
    if reason then
        if hdd then hdd:close() end
        return nil, reason
    end
    platform.connect(pc, pool, config, {
        clock = time.precise_time,
        hdd = hdd,
        floppy = config.fdd and disk or nil,
        secondary = config.secondary and disk or nil,
        direct = profile.direct,
        usb = { usb.device(current, 1), usb.device(current, 2) },
        settings = not profile.direct and chassis.settings(current),
        save = chassis.saveSettings
    })
    if background and pc.sound then pc.sound:suspend() end
    ethernet.attach(pc)
    monitors.attach(pc)
    pc.waking = sleep.wake(pc, pool, platform.vm.loader)
    chassis.power(current, true)
    if profile.sound ~= false and not current.device then mechanics.start(pc) end
    return pc
end

local function startBackground(id, box, deadline)
    local loaded, problem = prepare(deadline)
    if not loaded then return nil, problem end
    local pc = pool.entries[id]
    if not pc then
        if time.precise_time() >= deadline then return end
        local err
        pc, err = powerOn(box, true)
        if not pc then return nil, err end
    end
    if pc.waking then
        local done, reason = sleep.step(pc, deadline)
        if not done then return nil, reason end
        monitors.connect(pc)
        policy(pc, chassis.background(box))
    end
    pc.viewed = watching[id]
    if pc.viewed or (not box.pauseOnStart and pc.background) then queue(pc) else pc:suspend() end
    box.pauseOnStart = nil
    return true
end

local function advanceStart(deadline)
    -- One slow wake must not block other machines.
    local id, box
    if starting[lastStart] then id, box = next(starting, lastStart) end
    if not id then id, box = next(starting) end
    if id and time.precise_time() < deadline then
        lastStart = id
        local ok, done, message = pcall(startBackground, id, box, deadline)
        if not ok or message then
            faults[id] = ok and message or "Ошибка запуска"
            print("Peka", box.key, message or done)
            local pc = pool and pool.entries[id]
            chassis.power(box, false)
            if pc then
                monitors.detach(pc)
                mechanics.stop(pc)
                pool:remove(id)
            end
        end
        if not ok or message or done then starting[id] = nil end
    end
end

function session.tick()
    ethernet.tick()
    monitors.sync()
    mechanics.tick()
    if next(touched) then
        local now = time.precise_time()
        for pc, untilTime in pairs(touched) do
            if now >= untilTime then restoreBudget(pc) end
        end
    end
    if not next(starting) and (not pool or #pool.background == 0) then return end
    local start = time.precise_time()
    advanceStart(start + hardware.backgroundSeconds * .4)
    if not pool or #pool.background == 0 then return end
    monitors.proximity(pool.background, pool.entries, start)
    local left = hardware.backgroundSeconds - (time.precise_time() - start)
    if left > 0 then pool:tick(time.precise_time, left, hardware.backgroundLimit, stopped, monitors.render, true) end
    -- World ticks keep fast machines running when the HUD is hidden.
    if not multiplayer.server and pool.priorityCount > 0 and (not lastDraw or start - lastDraw >= .1) then
        pool:priorityFrame(time.precise_time, start + hardware.activeSeconds, stopped, monitors.render)
    end
    for _, key in ipairs(pool.background) do
        local pc = pool.entries[key]
        if pc.speakers and pc.sound and pc.sound.song and not pc.sound.suspended then pc.sound:update() end
    end
end

-- Servers have no HUD. Open displays share the pool, clock, saves and CPU budget regardless of
-- viewer count.
function session.machine(box)
    local pc = pool and pool.entries[tostring(box.inv)]
    if pc and pc.box and pc.box.key == box.key and not pc.waking then return pc end
end

function session.machines()
    return pool and pool.entries
end

function session.view(box, enabled)
    local id = tostring(box.inv)
    if enabled and resetting[id] then return nil, "Нажата Reset" end
    if enabled and not session.powered(box) then
        local ok, err = session.start(box)
        if not ok then return nil, err end
    end
    watching[id] = enabled or nil
    local pc = session.machine(box)
    if pc then
        pc.viewed = watching[id]
        restoreBudget(pc)
        pc:releaseKeys()
        pc.focusOutput = nil
        if not pc.stalled then
            if enabled and not pc.queued then
                queue(pc)
            elseif not enabled and not pc.background then
                pool:setBackground(id, false)
                pc:suspend()
            else
                mechanics.route(pc)
            end
        end
    end
    return true
end

function session.serverFrame(now, seconds)
    if next(resetting) then session.releaseReset() end
    local deadline = now + seconds
    if next(starting) then advanceStart(now + seconds * .4) end
    if pool then pool:serverFrame(time.precise_time, deadline, stopped) end
end

function session.update(buttons, seconds, frameDeadline)
    if not upload or (computer and computer.stalled) then return end
    local deadline = time.precise_time() + seconds
    if frameDeadline then deadline = math.min(deadline, frameDeadline) end
    if not pool then
        local ok, problem = prepare(deadline)
        if problem then return finish(problem, "") end
        if not ok then return end
    end
    if not computer then
        if time.precise_time() >= deadline then return end
        local ok, result, message = pcall(powerOn, current)
        if not ok then
            finish("Ошибка запуска", "")
            print("Ошибка запуска Peka", result)
            return
        end
        if not result then return finish(message, "") end
        computer = result
        if not computer.waking then resume() end
    end
    if computer.waking then
        local done, reason = sleep.step(computer, deadline)
        if reason then return finish(reason, "", true) end
        if not done then return end
        monitors.connect(computer)
        policy(computer, chassis.background(current))
        resume()
        if computer.restored and computer.frame then
            show()
            if profile.presented then profile.presented(computer) end
            return true
        end
    end
    if computer.sound then
        computer.sound:inputFrame(not input.is_focused or input.is_focused())
        computer.sound:update()
    end
    local adjusting = controls.adjusting()
    computer:buttons(adjusting and 0 or buttons)
    if profile.keyboard ~= false then
        if adjusting then
            computer:releaseKeys()
        else
            readKeys(profile.pressed or (current.hand and current.hand.pressed) or input.is_pressed, controls.key, computer)
        end
    end
    local credit = grant and grant(time.precise_time(), used) or profile.credit or 2000000
    local state, value, first, second
    if computer.nic and deadline < math.huge then
        first, second = pool:networkFrame(computer, time.precise_time, deadline, stopped, monitors.render)
    end
    if frameDeadline then
        used, state, value = pool:activeFrame(computer, credit, time.precise_time,
            deadline, stopped, monitors.render, first, second)
    else
        used, state, value = pool.runFrame(computer, credit, deadline, time.precise_time)
    end
    if state == "frame" then
        show()
        if profile.presented then profile.presented(computer) end
        return true, true
    elseif state == "halt" and computer.powerRequest == "restart" then
        -- Release the machine while keeping the open monitor and keyboard camera.
        controls.bind(nil)
        monitors.detach(computer)
        mechanics.stop(computer)
        sleep.discard(current)
        pool:remove(tostring(current.inv))
        computer, grant, used, shown, texture = nil, nil, nil, nil, nil
        upload(nil, "restart")
    elseif state ~= "sleep" and state ~= "budget" then
        finish(state, value)
    end
    return nil, true
end

function session.draw()
    if caseUpdate then caseUpdate() end
    if controls.exitPending() then return end
    if multiplayer.client then return multiplayer.client:draw() end
    -- Load one machine per slice. World ticks continue with the HUD hidden. Charge restore time
    -- to the active machine's frame budget.
    local start
    if next(starting) then
        start = time.precise_time()
        advanceStart(start + hardware.backgroundSeconds * (upload and .4 or 1))
    end
    local deadline
    if pool and pool.priorityCount > 0 then
        lastDraw = start or time.precise_time()
        deadline = lastDraw + hardware.activeSeconds
    end
    if not upload then
        if deadline then pool:priorityFrame(time.precise_time, deadline, stopped, monitors.render) end
        return
    end
    if focus then
        local g = monitors.at(focus[1], focus[2], focus[3])
        if not g or g.off or not g.source or g.source.key ~= current.key
            or (not focus[4] and (g.kind or g.output ~= output))
            or (focus[4] and ((g.kind ~= "keyboard" and not g.builtin)
                or (g.pin and g.output ~= output) or (computer and #computer.monitors[output] == 0))) then
            controls.leave()
            return
        end
    end
    controls.poll()
    local mask = (input.is_pressed("key:left") and 1 or 0)
        + (input.is_pressed("key:right") and 2 or 0)
        + (input.is_pressed("key:space") and 4 or 0)
    -- runFrame yields on sleep, halt or a complete frame.
    local seconds = profile.seconds or hardware.activeSeconds
    if start then seconds = math.max(0, seconds - (time.precise_time() - start)) end
    local presented, ran
    if seconds > 0 then presented, ran = session.update(mask, seconds, deadline) end
    if not presented and computer and (output == 1 or texture or computer.hasMonitors) then show() end
    if deadline and not ran then pool:priorityFrame(time.precise_time, deadline, stopped, monitors.render) end
end

return session

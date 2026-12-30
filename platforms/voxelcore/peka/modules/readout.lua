-- One local display at a time. Never paint controls into the shared video frame.
local M = {}
local canvas, panel, untilTime, stamp
local width, height = 114, 19
local ink = string.char(16, 29, 33, 255)
local light = string.char(231, 236, 214, 255)
local mint = string.char(118, 212, 178, 255)
local track = string.char(61, 80, 84, 255)
local icons = {
    brightness = {16, 146, 56, 68, 325, 68, 56, 146, 16},
    volume = {0, 18, 49, 245, 245, 245, 49, 18, 0},
    output = {0, 511, 257, 257, 257, 257, 511, 16, 124}
}
local digits = {
    ["0"]={7,5,5,5,7}, ["1"]={2,6,2,2,7}, ["2"]={7,1,7,4,7}, ["3"]={7,1,7,1,7},
    ["4"]={5,5,7,1,1}, ["5"]={7,4,7,1,7}, ["6"]={7,4,7,5,7}, ["7"]={7,1,1,1,1},
    ["8"]={7,5,7,5,7}, ["9"]={7,5,7,1,7}, A={2,5,7,5,5}, B={6,5,6,5,6},
    D={6,5,5,5,6}, L={4,4,4,4,7}, I={7,2,2,2,7}, N={17,25,21,19,17},
    K={5,5,6,5,5}, ["-"]={0,0,7,0,0}
}

local function paint(control, value)
    local pixels = {}
    local function fill(x, y, w, h, color)
        for row = y, y + h - 1 do
            local offset = row * width + x
            for i = 1, w do pixels[offset + i] = color end
        end
    end
    fill(0, 0, width, height, ink)
    for y, row in ipairs(icons[control]) do
        for x = 0, 8 do
            if bit.band(row, 2^(8-x)) ~= 0 then fill(5+x, 4+y, 1, 1, light) end
        end
    end
    local function label(text, start, color)
        for i = 1, #text do
            local letter = text:sub(i,i)
            local columns = letter == "N" and 5 or 3
            for y, row in ipairs(digits[letter]) do
                for x = 0, columns-1 do
                    if bit.band(row, 2^(columns-1-x)) ~= 0 then fill(start+2*x, 2+2*y, 2, 2, color) end
                end
            end
            start = start + 2*(columns+1)
        end
    end
    if control == "output" then
        label("D-LINK", 20, light)
        for i = 0, 1 do
            local left = 74+18*i
            fill(left, 2, 16, 14, value == i and mint or track)
            label(i == 0 and "A" or "B", left+5, value == i and ink or light)
        end
    else
        for i = 1, 20 do fill(16+3*i, 6, 2, 7, i*5 <= value and mint or track) end
        local text = tostring(value)
        label(text, 110-#text*8, light)
    end
    return Bytearray(table.concat(pixels))
end

local function hide()
    if panel and entities.exists(panel:get_uid()) then
        local rig = panel.skeleton
        rig:set_visible(rig:index("readout"), false)
    end
    panel = nil
end

function M.show(g, control, value)
    hide()
    if not g or g.off or not g.panel or not entities.exists(g.panel:get_uid()) then return end
    if not canvas then
        canvas = Canvas({width,height})
        canvas:create_texture("peka_level")
    end
    local key = control .. value
    if stamp ~= key then
        canvas:set_data(paint(control, value))
        canvas:update()
        stamp = key
    end
    panel = g.panel
    untilTime = time.precise_time() + 1.15
    local rig = panel.skeleton
    local bone = rig:index("readout")
    local w = g.glass.w * .58
    local h = w * height / width
    local y = g.glass.y - g.glass.h * .32
    rig:set_model(bone,"peka_readout")
    rig:set_texture("$level","peka_level")
    rig:set_matrix(bone,{w,0,0,0,0,h,0,0,0,0,1,0,0,y,g.glass.z+.002,1})
    rig:set_visible(bone,true)
end

function M.tick()
    if panel and time.precise_time() >= untilTime then hide() end
end

function M.close()
    hide()
    if canvas then canvas:unbind_texture() end
    canvas, stamp = nil, nil
end

return M

-- One bit per key in D2_SCAN order from d2.h
local banks={
    {
        "up","down","left","right","a","d","left-ctrl",
        "space","left-shift","enter","escape","tab","1","2",
        "3","4","5","6","7","y","n",
        "minus","equal","pause","left-alt","backspace","f2","f3",
        "f6","f9","f10",
    },
    {
        "w","s","f","m","z","x","p",
        "right-ctrl","right-shift","right-alt","num-enter","num-subtract","num-add","b",
        "c","e","g","h","i","j","k",
        "l","o","q","r","t","u","v",
        "8","9","0",
    },
    {
        "f1","f4","f5","f7","f8","f11","f12",
        "insert","home","end","delete","page-up","page-down","caps-lock",
        "grave-accent","left-bracket","right-bracket","backslash","semicolon","apostrophe","comma",
        "period","slash","num-0","num-1","num-2","num-3","num-4",
        "num-5","num-6","num-7",
    },
    {
        "num-8","num-9","num-lock","num-multiply","num-divide","num-equal","num-decimal",
        "print-screen","f13","f14","f15","f16","f17","f18",
        "f19","f20","f21","f22","f23","f24","f25",
    },
}

local M = { banks = banks }

-- Locks change on the down edge, regardless of how often the host polls.
function M.indicators(pc, bank, mask)
    if bank ~= 2 and bank ~= 3 then return end
    local flag = bank == 2 and 8192 or 4
    local prev = pc.keyboardState[bank].mask
    if bit.band(prev, flag) == 0 and bit.band(mask, flag) ~= 0 then
        pc.locks = bit.bxor(pc.locks or 0, bank == 2 and 1 or 2)
    end
end

return M

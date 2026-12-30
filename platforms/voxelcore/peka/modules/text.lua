-- Server and hardware messages are translated on the receiving client.
return function(key)
    if not key then return end
    local ram = key:match("^Для запуска нужно (%d+) МиБ ОЗУ$")
    if ram then return string.format(gui.str("case.ramNeeded", "peka"), ram) end
    local label, value = key:match("^(.-)   %s*(.+)$")
    if label then return gui.str(label, "peka") .. "   " .. gui.str(value, "peka") end
    return gui.str(key:gsub("^%s+", ""), "peka")
end

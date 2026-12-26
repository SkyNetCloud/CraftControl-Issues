-- Base Scanner
-- Supports Advanced Peripherals (Player Detector + Inventory Manager)
-- and OpenPeripherals (Sensor).

-- ===== Config =====
local diagnosticHttpError = false
-- BEGIN shared transport
local ccHeaders = {["User-Agent"]="CraftControl/1.0"}
local function ccPost(url, body)
    local mc = (_HOST or ""):match("Minecraft (%d+%.%d+%.%d+)")
    if mc then body = body .. "&minecraft=" .. mc end
    local ok, response, err, failed = pcall(http.post, url, body, ccHeaders)
    if not ok then
        diagnosticHttpError = true
        error(response, 0)
    end
    if not response then diagnosticHttpError = true end
    return response, err, failed
end
-- END shared transport
local diagnosticLast = nil
local function diagnosticReport(token, version, state)
    if type(token) ~= "string" or #token ~= 64 or not token:match("^[a-f0-9]+$") then return end
    local now = os.clock()
    if diagnosticLast and now - diagnosticLast < 60 then return end
    diagnosticLast = now
    local status = diagnosticHttpError and "http_error" or state
    local body = "token=" .. textutils.urlEncode(token) .. "&id=" .. os.getComputerID()
        .. "&version=" .. version .. "&status=" .. status
    local ok, response, _, failed = pcall(http.post, "https://craftcontrol.ca/code/diagnostics.php", body, ccHeaders)
    if failed then failed.close() end
    if ok and response then
        response.close()
        diagnosticHttpError = false
    end
end


-- BEGIN shared update
local function updateModule(url)
    if not http or not http.get then return false end
    local response, _, failed = http.get(url, ccHeaders)
    if not response then
        if failed then failed.close() end
        return false
    end
    local ok, code = pcall(response.readAll)
    response.close()
    if not ok and code == "Terminated" then error(code, 0) end
    if not ok or not code or not code:match("^%-%- CraftControl installer")
        or not (loadstring or load)(code) then return false end
    -- Use a temporary path. A failed transfer never overwrites the current installation.
    local path = ".cc-update"
    local f = fs.open(path, "w")
    if not f then return false end
    f.write(code)
    f.close()
    return shell.run(path)
end
-- END shared update

local installer = "https://craftcontrol.ca/modules/installer.lua"
local RANGE = 32 -- scan radius, centred on the Player Detector block
-- players ignored by the scanner
local allowedPlayerArray = {
    -- ["Topher"]=true, ["nunley21"]=true, ["Demethan"]=true, ["waerloga"]=true,
}

-- ===== State =====
local present = {}   -- [ign] = true while inside range
local lastInv = {}   -- [ign] = { [itemName] = totalCount } (card owner only)
local heart = 0
local time = 0
local token = '0'
local scanner = ''
local username = ''
local version = 7
local detector, manager, sensor

-- ===== Peripheral lookup =====
-- Advanced Peripherals: Player Detector (+ Inventory Manager). OpenPeripherals: Sensor.
local function findPeripherals()
    detector = peripheral.find("player_detector") or peripheral.find("playerDetector")
    manager  = peripheral.find("inventory_manager") or peripheral.find("inventoryManager")
    sensor   = peripheral.find("openperipheral_sensor") or peripheral.find("sensor")
    return detector ~= nil or sensor ~= nil
end

-- ===== Backend abstraction =====
-- Returns a list of player names currently in range, or nil on failure.
local function listPlayers()
    if detector then
        local ok, players = pcall(detector.getPlayersInRange, RANGE)
        if ok and type(players) == "table" then return players end
        return nil
    end
    local ok, players = pcall(sensor.getPlayers)
    if not ok or type(players) ~= "table" then return nil end
    local names = {}
    for _, p in pairs(players) do
        if type(p) == "table" and p.name then
            names[#names + 1] = p.name
        elseif type(p) == "string" then
            names[#names + 1] = p
        end
    end
    return names
end

local function getPos(ign)
    if detector and detector.getPlayerPos then
        local ok, info = pcall(detector.getPlayerPos, ign)
        if ok and type(info) == "table" and info.x then
            return string.format(" at %d,%d,%d", info.x, info.y, info.z)
        end
    end
    return ""
end

-- Returns { [itemName] = totalCount } or nil when this player's inventory can't be read.
-- Inventory Manager: only the Memory Card owner. Sensor: any player in range.
local function getInventory(ign)
    if manager then
        -- Newer Inventory Managers return UUID, username. Older ones return username.
        local okOwner, owner, username = pcall(manager.getOwner)
        if okOwner and (username or owner) == ign then
            local okItems, items = pcall(manager.list or manager.getItems)
            if okItems and type(items) == "table" then
                local totals = {}
                for _, it in pairs(items) do
                    totals[it.name] = (totals[it.name] or 0) + (it.count or 1)
                end
                return totals
            end
        end
    end
    if sensor then
        local okP, pdata = pcall(sensor.getPlayerByName, ign)
        if not okP or not pdata then return nil end
        local okA, data = pcall(pdata.all)
        local inv = okA and type(data) == "table" and data.player and data.player.inventory
        if type(inv) ~= "table" then return nil end
        local totals = {}
        for _, slot in pairs(inv) do
            if type(slot) == "table" then
                if type(slot.all) == "function" then
                    local okS, sd = pcall(slot.all)
                    slot = okS and sd or nil
                end
                if slot and slot.name then
                    totals[slot.name] = (totals[slot.name] or 0) + (slot.qty or slot.count or 1)
                end
            end
        end
        return totals
    end
    return nil
end

-- BEGIN shared terminal (generated by scripts/sync-terminal.lua)
local function draw_text_term(x, y, text, fg, bg)
    local w, h = term.getSize()
    if x < 1 or x > w or y < 1 or y > h then return end
    term.setBackgroundColor(bg or colors.black)
    term.setTextColor(fg or colors.white)
    term.setCursorPos(x, y)
    term.write(tostring(text):sub(1, w - x + 1))
end

local function draw_line_term(x, y, length, color)
    if length > 0 then draw_text_term(x, y, string.rep(" ", length), nil, color) end
end

local function line(y, text, color)
    local w = term.getSize()
    draw_line_term(1, y, w, colors.black)
    if text then draw_text_term(3, y, text, color) end
end

local function frame(title, name, owner)
    local w, h = term.getSize()
    local host = "craftcontrol.ca"
    local label = title .. " v" .. version
    draw_line_term(1, 1, w, colors.gray)
    draw_text_term(3, 1, "Craft", colors.white, colors.gray)
    draw_text_term(8, 1, "Control", colors.cyan, colors.gray)
    draw_text_term(math.max(16, w - #label - 1), 1, label, colors.lightGray, colors.gray)
    draw_line_term(3, 2, w - 4, colors.cyan)
    if name and #name > w - 4 then name = name:sub(1, w - 7) .. "..." end
    line(3, name)
    line(4, owner and ("Owner  " .. owner) or "", colors.lightGray)
    draw_line_term(1, h, w, colors.gray)
    draw_text_term(math.floor((w - #host) / 2) + 1, h, host, colors.lightGray, colors.gray)
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
end
-- END shared terminal

local function scanner_screen(ready)
    frame("Player Tracking", scanner, username)
    local count = 0
    for _ in pairs(present) do count = count + 1 end
    line(6, detector and ("Player detector  /  " .. RANGE .. " blocks") or "OpenPeripherals sensor", colors.cyan)
    line(8, ready and ("Players in range   " .. count) or "Reading unavailable", ready and colors.white or colors.orange)
    local width = term.getSize() - 4
    heart = heart % width + 1
    draw_line_term(3, 10, width, colors.gray)
    draw_line_term(2 + heart, 10, 1, ready and colors.cyan or colors.orange)
    line(12, ready and "Scanning" or "Scan failed. Retrying...", ready and colors.lime or colors.orange)
    line(15, manager and "Inventory manager attached" or "Movement tracking", colors.lightGray)
    term.setBackgroundColor(colors.black)
end

-- ===== Config / install / server =====
local function load_config()
    local sr = fs.open("config.txt", "r")
    token = sr.readLine()
    scanner = sr.readLine()
    username = sr.readLine()
    sr.close()
end

local function run_installer()
    return updateModule(installer)
end

local function phone_home()
    local response = ccPost("https://craftcontrol.ca/code/ping.php",
        "token=" .. textutils.urlEncode(token) .. "&id=" .. os.getComputerID())
    if not response then return end
    local current_version = tonumber(response.readAll())
    response.close()
    if current_version and current_version > version then
        run_installer()
    end
end

-- event: 1 = entered, 2 = left, 3 = inventory change
local function post(ign, event, discription, visit)
    local r, _, failed = ccPost("https://craftcontrol.ca/code/log.php",
        "token=" .. textutils.urlEncode(token) ..
        "&ign=" .. textutils.urlEncode(ign) ..
        "&id=" .. os.getComputerID() ..
        "&event=" .. event ..
        "&discription=" .. textutils.urlEncode(discription) ..
        (visit and "&visit=" .. visit or ""))
    if not r then
        if failed then failed.close() end
        return false
    end
    local ok, body = pcall(r.readAll)
    r.close()
    return ok and body == "success"
end

-- ===== Inventory tracking =====
-- NOTE: with the Inventory Manager only the Memory Card owner's inventory is visible.
-- The OpenPeripherals Sensor can read every player in range.

local function diffInventory(old, new)
    local parts = {}
    for name, count in pairs(new) do
        local d = count - (old[name] or 0)
        if d > 0 then parts[#parts + 1] = "+" .. d .. " " .. name end
    end
    for name, count in pairs(old) do
        local d = (new[name] or 0) - count
        if d < 0 then parts[#parts + 1] = d .. " " .. name end
    end
    return parts
end

local function checkInventory(ign)
    local totals = getInventory(ign)
    if not totals then return end
    local old = lastInv[ign]
    if old then
        local changes = diffInventory(old, totals)
        if #changes > 0 then
            post(ign, 3, " inventory changed: " .. table.concat(changes, ", "))
        end
    end
    lastInv[ign] = totals
end

-- ===== Scan =====
local pending = {}
local function arrive(ign)
    local now = os.clock()
    local item = pending[ign]
    if not item then
        item = {id=string.format("%08x%08x%08x", math.random(0, 0xffffff),
            math.random(0, 0xffffff), math.floor(now*20)), delay=1, retry=now,
            description=" has entered sensor range" .. getPos(ign)}
        pending[ign] = item
    end
    if now < item.retry then return end
    item.retry = now + item.delay
    item.delay = math.min(30, item.delay * 2)
    if post(ign, 1, item.description, item.id) then
        pending[ign] = nil
        present[ign] = true
        lastInv[ign] = getInventory(ign)
    end
end

local function record()
    local players = listPlayers()
    if not players then return false end

    local seen = {}
    for _, ign in ipairs(players) do
        if not allowedPlayerArray[ign] then
            seen[ign] = true
            if not present[ign] then
                arrive(ign)
            else
                checkInventory(ign)
            end
        end
    end

    for ign in pairs(pending) do if not seen[ign] then pending[ign] = nil end end
    -- anyone who was present but isn't now has left
    for ign in pairs(present) do
        if not seen[ign] then
            present[ign] = nil
            lastInv[ign] = nil
            post(ign, 2, " has left sensor range")
        end
    end
    return true
end

-- ===== Main =====
local function start_recording()
    while true do
        local present = findPeripherals()
        diagnosticReport(token, version, not present and "missing_peripheral" or (not manager and detector and "inventory_missing" or "ok"))
        local ok, ready = false, false
        if present then ok, ready = pcall(record) end
        scanner_screen(ok and ready)
        sleep(0.5)
        scanner_screen(ok and ready)
        sleep(0.5)

        time = time + 1
        if time > 30 then
            time = 0
            pcall(phone_home)
        end
    end
end

local function start()
    term.clear()
    term.setCursorPos(1, 1)
    findPeripherals()
    if fs.exists("config.txt") then
        load_config()
        start_recording()
    else
        run_installer()
    end
end

start()
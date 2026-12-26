-- CraftControl installer for advanced computers.
local HOST = "craftcontrol.ca"
local ROOT = "https://" .. HOST
local modules = {
    {name = "Player Tracking",   file = "player.lua",   hint = "Track visitors"},
    {name = "Energy Monitor",    file = "energy.lua",   hint = "Check batteries"},
    {name = "Fluid Monitor",     file = "fluid.lua",    hint = "Read tank levels"},
    {name = "Redstone Controls", file = "redstone.lua", hint = "Switch outputs"},
    {name = "Rednet Gateway",    file = "rednet.lua",   hint = "Relay commands"},
    {name = "Reactor Control",   file = "reactor.lua",  hint = "Manage a reactor"},
}
local token, module_name, username, choice
local updating = false
local width, height = term.getSize()
local accent, muted = colors.cyan, colors.lightGray

local function draw(x, y, text, fg, bg)
    term.setBackgroundColor(bg or colors.black)
    term.setTextColor(fg or colors.white)
    term.setCursorPos(x, y)
    term.write(text:sub(1, width - x + 1))
end

local function center(y, text, fg, bg)
    draw(math.max(1, math.floor((width - #text) / 2) + 1), y, text, fg, bg)
end

local function status(text, color)
    draw(1, 16, string.rep(" ", width))
    center(16, text, color or muted)
end

local function screen(step, title)
    term.setBackgroundColor(colors.black)
    term.clear()
    local stage = updating and "UPDATE" or ("STEP " .. step .. " / 4")
    draw(1, 1, string.rep(" ", width), nil, colors.gray)
    draw(3, 1, "Craft", colors.white, colors.gray)
    draw(8, 1, "Control", accent, colors.gray)
    draw(width - #stage - 1, 1, stage, muted, colors.gray)
    for n = 1, 4 do
        local size = math.floor((width - 7) / 4)
        draw(3 + (n - 1) * (size + 1), 2, string.rep(" ", size), nil,
            n <= step and accent or colors.gray)
    end
    draw(1, height, string.rep(" ", width), nil, colors.gray)
    center(height, HOST, muted, colors.gray)
    center(4, title)
end

local function prompt(y, label)
    draw(3, y, label, accent)
    term.setCursorPos(#label + 4, y)
    term.setTextColor(colors.white)
    return read():gsub("^%s+", ""):gsub("%s+$", "")
end

-- BEGIN shared transport
local ccHeaders = {["User-Agent"]="CraftControl/1.0"}
local function ccPost(url, body)
    local mc = (_HOST or ""):match("Minecraft (%d+%.%d+%.%d+)")
    if mc then body = body .. "&minecraft=" .. mc end
    return http.post(url, body, ccHeaders)
end
-- END shared transport

local function download(path)
    local response, _, failed = http.get(ROOT .. "/modules/" .. path, ccHeaders)
    if not response then
        if failed then failed.close() end
        return nil
    end
    local ok, content = pcall(response.readAll)
    response.close()
    if not ok and content == "Terminated" then error(content, 0) end
    if ok and content and content:find("%S") and not content:match("^%s*<") and (loadstring or load)(content) then
        return content
    end
end

local function save(path, content)
    local file = assert(fs.open(path, "w"))
    file.write(content)
    file.close()
end

local function save_config()
    local file = assert(fs.open("config.txt", "w"))
    file.writeLine(token)
    file.writeLine(module_name)
    file.writeLine(username)
    file.writeLine(choice)
    file.close()
end

function install_module()
    screen(4, updating and "Update module" or "Install module")
    local module = modules[tonumber(choice)]
    if not module then
        status("Unknown module in config.txt", colors.red)
        return
    end
    center(6, module.name, accent)
    -- Keep the current files in place until both downloads have succeeded.
    draw(4, 8, "1   Download module", muted)
    local program = download(module.file)
    if program then
        draw(4, 8, "+   Module downloaded", colors.lime)
        draw(4, 10, "2   Download startup script", muted)
    end
    local startup = program and download("startup.lua")
    if not startup then
        center(13, "Download failed", colors.red)
        center(14, "Check HTTP access and run the installer again.", muted)
        term.setCursorPos(1, 17)
        return
    end
    draw(4, 10, "+   Startup script downloaded", colors.lime)
    save("CN_module", program)
    save("startup", startup)
    draw(4, 12, "+   Files saved", colors.lime)
    center(14, updating and "Update complete" or "Setup complete", accent)
    if not updating then
        status("Press Enter to launch")
        term.setCursorPos(3, 17)
        read()
    end
    term.setTextColor(colors.white)
    shell.run("CN_module")
end

local function urlencode(str)
	return (string.gsub(str, "([^%w%-%._~])", function(c) return string.format("%%%02X", string.byte(c)) end))
end

-- Close each response before the next poll, including HTTP error responses.
local function pairing_post(url, data)
    local response, _, failed = ccPost(url, data)
    if not response then
        if failed then failed.close() end
        return ''
    end
    local ok, body = pcall(response.readAll)
    response.close()
    if not ok and body == 'Terminated' then error(body, 0) end
    return ok and body or ''
end

local function pair()
    screen(3, "Link your computer")
    center(6, "Connecting...", muted)
    local body = pairing_post(ROOT .. "/code/pair_start.php",
        "id=" .. os.getComputerID() .. "&name=" .. urlencode(module_name) .. "&module_type=" .. choice)
    local userCode, deviceCode = body:match("^ok\n(%w+)\n(%x+)$")
    if not userCode or #userCode ~= 8 or #deviceCode ~= 64 then
        status("Could not get a code. Retrying in 3s.", colors.orange)
        sleep(3)
        return pair()
    end

    center(6, "Sign in at " .. HOST, muted)
    center(7, 'Open "Link a module" and enter this code:', muted)
    local code = userCode:sub(1, 4) .. "-" .. userCode:sub(5)
    center(9,  "                   ", nil, colors.gray)
    center(10, "     " .. code .. "     ", colors.yellow, colors.gray)
    center(11, "                   ", nil, colors.gray)
    center(13, "Code expires in 10 minutes", muted)
    status("Waiting for approval...", accent)

    while true do
        sleep(3)
        local reply = pairing_post(ROOT .. "/code/pair_poll.php", "device_code=" .. deviceCode)
        local key, owner = reply:match("^ok\n(%x+)\n([%w_%-]+)$")
        if key then
            token, username = key, owner
            save_config()
            return install_module()
        elseif reply == "expired" or reply == "error" then
            status("Requesting a fresh code...", colors.orange)
            sleep(2)
            return pair()
        elseif reply == "pending" then
            status("Waiting for approval...", accent)
        else
            status("Connection interrupted. Retrying...", colors.orange)
        end
    end
end

local function name_module()
    local module = modules[tonumber(choice)]
    local retry = false
    while true do
        screen(2, "Name your module")
        center(6, module.name, accent)
        center(8, "Use a name you will spot on the dashboard.", muted)
        center(9, "Example: Main base - " .. module.name, muted)
        if retry then status("Use 1 to 100 characters. Try again.", colors.orange) end
        module_name = prompt(12, "Name >")
        if #module_name >= 1 and #module_name <= 100 then return pair() end
        retry = true
    end
end

local function start()
    if fs.exists("config.txt") then
        local file = assert(fs.open("config.txt", "r"))
        token = file.readLine()
        module_name = file.readLine()
        username = file.readLine()
        choice = file.readLine()
        file.close()
        updating = true
        return install_module()
    end

    screen(1, "Choose a module")
    for i, module in ipairs(modules) do
        draw(3, i + 5, " " .. i .. " ", colors.black, accent)
        draw(8, i + 5, module.name)
        draw(30, i + 5, module.hint, muted)
    end
    while true do
        term.setCursorPos(1, 14)
        term.clearLine()
        choice = prompt(14, "Module number >")
        if choice:match("^[1-6]$") then return name_module() end
        status("Choose a module number from 1 to 6.", colors.orange)
    end
end

start()

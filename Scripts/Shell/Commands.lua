---------------------------------------------------------------------------
-- Commands.lua -- Every command of the CLI
--
--   Commands:Add(name, group, usage, description, function(ctx) ... end, extra)
-- ctx is described in Shell.lua (args, flags, input, Out, Err, Text, Node...).
-- extra (optional table):
--   raw      the command gets the rest of the line untouched in ctx.raw
--   noglob   wildcards are not expanded
--   options  function returning the words Tab offers; files adds the files
--   hidden   not listed by help
---------------------------------------------------------------------------

-- All the modules used here are globals loaded by IARG-OS.lua

Commands = {}

local _list, _byName = {}, {}

local GROUPS = {
    { "files",  "Files" },
    { "text",   "Text (accept a file or a pipe)" },
    { "apps",   "Apps and games" },
    { "system", "System" },
    { "net",    "Network and AI" },
    { "fun",    "Fun" },
}

-- Short names for the same command
local SYNONYMS = {
    cls = "clear", dir = "ls", del = "rm", md = "mkdir", copy = "cp", move = "mv",
    ren = "rename", type = "cat", man = "help", open = "run", ai = "ask", sysinfo = "sys",
    exit = "clear", textpad = "edit", config = "settings",
}

function Commands:Add(name, group, usage, desc, fn, extra)
    local spec = { name = name, group = group, usage = usage, desc = desc, fn = fn }
    for k, v in pairs(extra or {}) do spec[k] = v end
    table.insert(_list, spec)
    _byName[name] = spec
end

function Commands:Get(name) return _byName[name] or _byName[SYNONYMS[name] or ""] end

function Commands:Names()
    local out = {}
    for _, s in ipairs(_list) do
        if not s.hidden then table.insert(out, s.name) end
    end
    table.sort(out)
    return out
end

-- Edit distance between two words
local function distance(a, b)
    local row = {}
    for j = 0, #b do row[j] = j end
    for i = 1, #a do
        local prev = row[0]
        row[0] = i
        for j = 1, #b do
            local cost = a:byte(i) == b:byte(j) and prev or prev + 1
            prev = row[j]
            row[j] = math.min(cost, row[j] + 1, row[j - 1] + 1)
        end
    end
    return row[#b]
end

local function sortedLetters(word)
    local letters = word:split("")
    table.sort(letters)
    return table.concat(letters)
end

-- Closest command to a mistyped name, or nil
function Commands:Nearest(name)
    local best, bestD = nil, #name > 4 and 3 or 2
    for _, n in ipairs(self:Names()) do
        -- Same letters in another order ("sl") is the closest mistake
        local d = sortedLetters(name) == sortedLetters(n) and 0 or distance(name, n)
        if d < bestD then best, bestD = n, d end
    end
    return best
end

local function pad(text, width) return text .. string.rep(" ", width - #text) end

local function splitLines(text)
    local out = {}
    if text == "" then return out end
    if text:sub(-1) ~= "\n" then text = text .. "\n" end
    for line in text:gmatch("([^\n]*)\n") do table.insert(out, line) end
    return out
end

local function toNumber(text, low, high)
    local n = tonumber(text or "")
    if not n or n < low or n > high then return nil end
    return n
end

---------------------------------------------------------------------------
-- Help

Commands:Add("help", "system", "help [command]", "List the commands or explain one", function(ctx)
    local name = ctx.args[1]
    if name then
        local spec = Commands:Get(name:lower())
        if not spec then ctx:Err("Unknown command: " .. name); return end
        ctx:Out(spec.usage, "success")
        ctx:Out("  " .. spec.desc)
        for syn, target in pairs(SYNONYMS) do
            if target == spec.name then ctx:Out("  Also: " .. syn, "dim") end
        end
        return
    end
    for _, g in ipairs(GROUPS) do
        local names = {}
        for _, s in ipairs(_list) do
            if s.group == g[1] and not s.hidden then table.insert(names, s.name) end
        end
        ctx:Out(g[2], "success")
        for _, ln in ipairs(Utils:WrapText(table.concat(names, "  "), BD.CLI_CHARS - 2)) do
            ctx:Out("  " .. ln)
        end
    end
    ctx:Out("'help <command>' explains one. Join them: a | b  a > file  a >> file  a ; b  a && b", "dim")
    ctx:Out("Tab completes, PageUp/PageDown scroll, Ctrl+C stops. 'keys' shows the keyboard.", "dim")
end, { options = function() return Commands:Names() end })

---------------------------------------------------------------------------
-- Files

Commands:Add("ls", "files", "ls [-l] [folder]", "List a folder; -l adds sizes and types", function(ctx)
    local paths = #ctx.args > 0 and ctx.args or { "." }
    local nodes = {}
    for _, p in ipairs(paths) do
        local node = ctx:Node(p)
        if not node then return end
        if node.type == BD.NT_FOLDER and #paths == 1 then
            for _, c in ipairs(node.children) do
                if not VFS:IsHidden(c) then table.insert(nodes, c) end
            end
        else
            table.insert(nodes, node)
        end
    end
    table.sort(nodes, function(a, b)
        local fa, fb = a.type == BD.NT_FOLDER, b.type == BD.NT_FOLDER
        if fa ~= fb then return fa end
        return a.name:lower() < b.name:lower()
    end)
    if #nodes == 0 then
        if not ctx.piped then ctx:Out("(empty)", "dim") end
        return
    end

    local function label(n) return n.type == BD.NT_FOLDER and n.name .. "/" or n.name end
    local function kind(n) return n.type == BD.NT_FOLDER and "prompt" or n.type == BD.NT_CFG and "success" or "text" end

    if ctx.flags.l then
        for _, n in ipairs(nodes) do
            local count = n.type == BD.NT_FOLDER and #n.children .. " items" or #(n.data or "") .. " ch"
            ctx:Out({ { pad(label(n), BD.VFS_MAX_NAME + 3), kind(n) }, { count, "dim" } })
        end
    elseif ctx.piped then
        for _, n in ipairs(nodes) do ctx:Out(n.name) end
    else
        local colW = 0
        for _, n in ipairs(nodes) do colW = math.max(colW, #label(n) + 2) end
        local perRow = math.max(1, math.floor(BD.CLI_CHARS / colW))
        local rows = math.ceil(#nodes / perRow)
        for r = 1, rows do
            local segs = {}
            for i = r, #nodes, rows do
                table.insert(segs, { pad(label(nodes[i]), colW), kind(nodes[i]) })
            end
            ctx:Out(segs)
        end
    end
end)

local _lastDir = nil

Commands:Add("cd", "files", "cd [folder | .. | -]", "Change folder; alone goes to ~, - goes back", function(ctx)
    local path = ctx.words[1] or "~"
    local node
    if path == "-" then
        node = VFS:Exists(_lastDir) and _lastDir or VFS:GetRoot()
    else
        node = ctx:Node(path)
    end
    if not node then return end
    if node.type ~= BD.NT_FOLDER then ctx:Err(path .. " is not a folder"); return end
    _lastDir = CLI:GetCWD()
    CLI:SetCWD(node)
end)

Commands:Add("pwd", "files", "pwd", "Show the current folder", function(ctx)
    ctx:Out(VFS:DisplayPath(CLI:GetCWD()))
end)

Commands:Add("tree", "files", "tree [folder]", "Draw a folder with everything inside", function(ctx)
    local top = ctx:Node(ctx.args[1] or ".")
    if not top then return end
    VFS:Walk(top, function(node, depth)
        local folder = node.type == BD.NT_FOLDER
        ctx:Out({
            { depth > 0 and string.rep("|  ", depth - 1) .. "+- " or "", "dim" },
            { (depth == 0 and VFS:DisplayPath(node) or node.name) .. (folder and "/" or ""), folder and "prompt" or "text" },
        })
    end)
end)

Commands:Add("mkdir", "files", "mkdir <folder>...", "Create folders", function(ctx)
    if #ctx.args == 0 then ctx:Usage(); return end
    for _, path in ipairs(ctx.args) do
        local parent, name = VFS:ResolveNew(path, CLI:GetCWD())
        local node, err = nil, name
        if parent then node, err = VFS:CreateFolder(parent, name) end
        if node then ctx:Note("Folder created: " .. VFS:DisplayPath(node)) else ctx:Err(err) end
    end
    ctx:Save()
end)

Commands:Add("touch", "files", "touch <file>...", "Create empty files", function(ctx)
    if #ctx.args == 0 then ctx:Usage(); return end
    for _, path in ipairs(ctx.args) do
        local parent, name = VFS:ResolveNew(path, CLI:GetCWD())
        local node, err = nil, name
        if parent then node, err = VFS:CreateFile(parent, name, VFS:TypeFor(name), "") end
        if node then ctx:Note("File created: " .. VFS:DisplayPath(node)) else ctx:Err(err) end
    end
    ctx:Save()
end)

Commands:Add("rm", "files", "rm [-r] <item>...", "Delete files; -r also folders with content", function(ctx)
    if #ctx.args == 0 then ctx:Usage(); return end
    for _, path in ipairs(ctx.args) do
        local node = ctx:Node(path)
        if not node then break end
        if not node.parent then ctx:Err("The root folder cannot be deleted"); break end
        if VFS:IsInside(CLI:GetCWD(), node) then ctx:Err("You are inside " .. node.name .. ". Leave it first."); break end
        if #node.children > 0 and not ctx.flags.r then
            ctx:Err(node.name .. " is not empty. Use: rm -r " .. path)
            break
        end
        local count = VFS:CountNodes(node)
        VFS:Delete(node)
        ctx:Note("Deleted: " .. path .. (count > 1 and " (" .. count .. " items)" or ""))
    end
    ctx:Save()
end)

-- Shared by cp and mv: where should source go? Returns folder and name.
local function destination(ctx, source, path)
    local target = VFS:Resolve(path, CLI:GetCWD())
    if target and target.type == BD.NT_FOLDER and target ~= source then return target, source.name end
    if path:sub(-1) == "/" and not target then ctx:Err("Folder not found: " .. path); return nil end
    if target and target.parent then return target.parent, target.name end
    local parent, name = VFS:ResolveNew(path, CLI:GetCWD())
    if not parent then ctx:Err(name); return nil end
    return parent, name
end

local function transfer(ctx, verb, fn)
    if #ctx.args < 2 then ctx:Usage(); return end
    local last = ctx.args[#ctx.args]
    if #ctx.args > 2 then
        local target = VFS:Resolve(last, CLI:GetCWD())
        if not target or target.type ~= BD.NT_FOLDER then ctx:Err(last .. " must be a folder"); return end
    end
    for i = 1, #ctx.args - 1 do
        local source = ctx:Node(ctx.args[i])
        if not source then break end
        local folder, name = destination(ctx, source, last)
        if not folder then break end
        local ok, err = fn(source, folder, name)
        if not ok then ctx:Err(err); break end
        ctx:Note(verb .. ": " .. ctx.args[i] .. " -> " .. VFS:DisplayPath(folder) .. "/" .. name)
    end
    ctx:Save()
end

Commands:Add("cp", "files", "cp [-r] <item>... <destination>", "Copy; -r also folders", function(ctx)
    transfer(ctx, "Copied", function(source, folder, name)
        if source.type == BD.NT_FOLDER and not ctx.flags.r then
            return false, source.name .. " is a folder. Use: cp -r"
        end
        local copy, err = VFS:Copy(source, folder, name)
        return copy ~= nil, err
    end)
end)

Commands:Add("mv", "files", "mv <item>... <destination>", "Move or rename", function(ctx)
    transfer(ctx, "Moved", function(source, folder, name) return VFS:Move(source, folder, name) end)
end)

Commands:Add("rename", "files", "rename <item> <new name>", "Rename without moving", function(ctx)
    if #ctx.args ~= 2 then ctx:Usage(); return end
    local node = ctx:Node(ctx.args[1])
    if not node then return end
    local name = ctx.args[2]
    local ok, err = VFS:ValidName(name)
    if ok then ok, err = VFS:Move(node, node.parent, name) end
    if not ok then ctx:Err(err); return end
    ctx:Note("Renamed: " .. ctx.args[1] .. " -> " .. name)
    ctx:Save()
end)

Commands:Add("find", "files", "find <name>", "Search items by name from here; accepts * and ?", function(ctx)
    local what = ctx.args[1]
    if not what then ctx:Usage(); return end
    local pattern = what:lower():gsub("[%^%$%(%)%%%.%[%]%+%-]", "%%%0"):gsub("%*", ".*"):gsub("%?", ".")
    if what:find("[%*%?]") then pattern = "^" .. pattern .. "$" end
    local count = 0
    VFS:Walk(CLI:GetCWD(), function(node, depth)
        if depth > 0 and node.name:lower():find(pattern) then
            count = count + 1
            ctx:Out(VFS:DisplayPath(node), node.type == BD.NT_FOLDER and "prompt" or "text")
        end
    end)
    if count == 0 then ctx:Note("Nothing found", "dim") end
end, { noglob = true })

Commands:Add("du", "files", "du [folder]", "Characters used by each item", function(ctx)
    local top = ctx:Node(ctx.args[1] or ".")
    if not top then return end
    local rows = {}
    for _, c in ipairs(VFS:GetChildren(top)) do
        if not VFS:IsHidden(c) then table.insert(rows, { VFS:SizeOf(c), c.name }) end
    end
    table.sort(rows, function(a, b) return a[1] > b[1] end)
    for _, r in ipairs(rows) do ctx:Out(string.format("%7d  %s", r[1], r[2])) end
    ctx:Out(string.format("%7d  total", VFS:SizeOf(top)), "success")
end)

Commands:Add("df", "files", "df", "Free space: FlashMemory and number of items", function(ctx)
    local function bar(label, used, total, unit)
        local cells = math.min(30, math.ceil(30 * used / total))
        ctx:Out(string.format("%-6s [%s%s] %d of %d %s (%d%%)", label, string.rep("#", cells),
            string.rep(".", 30 - cells), used, total, unit, math.floor(100 * used / total + 0.5)))
    end
    local used, size = SaveSystem:Usage()
    if used and size and size > 0 then bar("flash", used, size, "bytes") end
    bar("items", VFS:CountNodes(), BD.VFS_MAX_NODES, "items")
    if SaveSystem:LastError() then ctx:Err("Last save failed: " .. SaveSystem:LastError()) end
end)

---------------------------------------------------------------------------
-- Text

Commands:Add("cat", "text", "cat [-n] <file>...", "Show files; -n numbers the lines", function(ctx)
    local texts = {}
    for i = 1, math.max(1, #ctx.args) do
        local text = ctx:Text(i)
        if not text then return end
        table.insert(texts, text)
    end
    local all = table.concat(texts, "\n")
    if all == "" and not ctx.piped then ctx:Out("(empty file)", "dim"); return end
    if not ctx.flags.n then ctx:Out(all, "text"); return end
    for i, line in ipairs(splitLines(all)) do ctx:Out({ { string.format("%4d ", i), "dim" }, { line, "text" } }) end
end)

Commands:Add("head", "text", "head [-N] <file>", "First N lines (10)", function(ctx)
    local text = ctx:Text(1)
    if not text then return end
    local lines = splitLines(text)
    for i = 1, math.min(#lines, ctx.num or 10) do ctx:Out(lines[i], "text") end
end)

Commands:Add("tail", "text", "tail [-N] <file>", "Last N lines (10)", function(ctx)
    local text = ctx:Text(1)
    if not text then return end
    local lines = splitLines(text)
    for i = math.max(1, #lines - (ctx.num or 10) + 1), #lines do ctx:Out(lines[i], "text") end
end)

Commands:Add("grep", "text", "grep [-v] <text> [file]...", "Lines that contain a text; -v those that do not", function(ctx)
    local what = ctx.args[1]
    if not what or (not ctx.args[2] and not ctx.input) then ctx:Usage(); return end
    local many = #ctx.args > 2
    for i = 2, math.max(2, #ctx.args) do
        local node = ctx.args[i] and VFS:Resolve(ctx.args[i], CLI:GetCWD())
        if not (many and node and node.type == BD.NT_FOLDER) then
            local text = ctx:Text(i)
            if not text then return end
            for n, line in ipairs(splitLines(text)) do
                local hit = line:lower():find(what:lower(), 1, true) ~= nil
                if hit ~= (ctx.flags.v == true) then
                    ctx:Out({ { many and ctx.args[i] .. ":" .. n .. ": " or "", "dim" }, { line, "text" } })
                end
            end
        end
    end
end)

Commands:Add("sort", "text", "sort [-r] [-n] [-u] <file>", "Sort lines; -r reverse, -n numbers, -u no repeats", function(ctx)
    local text = ctx:Text(1)
    if not text then return end
    local lines = splitLines(text)
    local function key(s) return ctx.flags.n and (tonumber(s:match("%-?%d+%.?%d*")) or 0) or s:lower() end
    table.sort(lines, function(a, b)
        if ctx.flags.r then a, b = b, a end
        return key(a) < key(b)
    end)
    local last
    for _, line in ipairs(lines) do
        if not (ctx.flags.u and line == last) then ctx:Out(line, "text") end
        last = line
    end
end)

Commands:Add("wc", "text", "wc <file>", "Count lines, words and characters", function(ctx)
    local text = ctx:Text(1)
    if not text then return end
    local _, words = text:gsub("%S+", "")
    ctx:Out(#splitLines(text) .. " lines, " .. words .. " words, " .. #text .. " characters")
end)

Commands:Add("echo", "text", "echo <text>", "Print a text; with > it writes a file", function(ctx)
    ctx:Out(table.concat(ctx.words, " "), "text")
end)

Commands:Add("edit", "text", "edit [file]", "Open the text editor; creates the file if needed", function(ctx)
    local path = ctx.args[1]
    if not path then CLI:Launch("TextPad"); return end
    local node, err = VFS:Resolve(path, CLI:GetCWD()), nil
    if not node then
        node, err = VFS:Write(path, CLI:GetCWD(), "")
        if not node then ctx:Err(err); return end
        ctx:Save()
    end
    if node.type == BD.NT_FOLDER then ctx:Err(path .. " is a folder"); return end
    CLI:Launch("TextPad", node)
end)

---------------------------------------------------------------------------
-- Apps and games

-- name -> { app of the registry, description }
local APPS = {
    { "ai",     "AIChat",     "AI chat" },
    { "calc",   "Calculator", "calculator" },
    { "mixer",  "RetroMixer", "music sequencer [clip]" },
    { "sys",    "SysInfo",    "system monitor" },
    { "saver",  "Screensaver", "screensaver [matrix|stars|pipes]" },
    { "tetris", "Tetris",     "blocks" },
    { "chess",  "Chess",      "chess against the computer" },
    { "snake",  "Snake",      "snake" },
    { "mines",  "Mines",      "minesweeper" },
}

local function launcher(ctx, usage)
    local name = (ctx.args[1] or ""):lower()
    if name == "textpad" or name == "edit" then
        table.remove(ctx.args, 1)
        Commands:Get("edit").fn(ctx)
        return
    end
    for _, a in ipairs(APPS) do
        if a[1] == name then CLI:Launch(a[2], ctx.args[2]); return end
    end
    if name ~= "" then ctx:Err("Unknown app: " .. name) end
    ctx:Out(usage, "success")
    for _, a in ipairs(APPS) do ctx:Out("  " .. pad(a[1], 9) .. a[3]) end
    ctx:Out("  " .. pad("textpad", 9) .. "text editor [file]")
end

local function appNames()
    local out = { "textpad" }
    for _, a in ipairs(APPS) do table.insert(out, a[1]) end
    return out
end

Commands:Add("run", "apps", "run <app> [file]", "Open an app; alone lists them", function(ctx)
    launcher(ctx, "run <app>")
end, { options = appNames, files = true })

Commands:Add("game", "apps", "game tetris|chess|snake|mines", "Play a game", function(ctx)
    launcher(ctx, "game <name>")
end, { options = function() return { "tetris", "chess", "snake", "mines" } end })

for _, a in ipairs(APPS) do
    if a[1] == "tetris" or a[1] == "chess" or a[1] == "snake" or a[1] == "mines" or a[1] == "mixer" then
        local app = a[2]
        Commands:Add(a[1], "apps", a[1], "Open " .. a[3], function(ctx) CLI:Launch(app, ctx.args[1]) end)
    end
end

Commands:Add("sys", "apps", "sys", "System monitor", function() CLI:Launch("SysInfo") end)

Commands:Add("calc", "apps", "calc [expression]", "Calculate, e.g. calc 2*(3+4)^2; alone opens the app", function(ctx)
    if ctx.raw == "" then CLI:Launch("Calculator"); return end
    local v, err = Expr:Eval(ctx.raw)
    if not v then ctx:Err(err); return end
    ctx:Out("= " .. Expr:Format(v), "success")
end, { raw = true })

Commands:Add("scores", "apps", "scores [tetris|snake|mines]", "Best results of the games", function(ctx)
    local games = ctx.args[1] and { ctx.args[1]:lower() } or { "tetris", "snake", "mines" }
    for _, game in ipairs(games) do
        local list = SaveSystem:GetScores(game)
        ctx:Out(game:upper(), "success")
        if #list == 0 then ctx:Out("  (no results yet)", "dim") end
        for i = 1, math.min(5, #list) do
            ctx:Out(string.format("  %d. %7d   %s", i, list[i].score, list[i].date or ""))
        end
    end
end, { options = function() return { "tetris", "snake", "mines" } end })

---------------------------------------------------------------------------
-- System

Commands:Add("clear", "system", "clear", "Clear the screen", function() CLI:Clear() end)

Commands:Add("theme", "system", "theme [number|name|next]", "Change the colours; alone lists the themes", function(ctx)
    local arg = table.concat(ctx.args, " "):lower()
    if arg == "" then
        for i = 0, BD.THEME_LAST do
            ctx:Out(string.format("  %2d %s%s", i, BD.THEMES[i].name, i == OSConfig.theme and "  <- current" or ""),
                i == OSConfig.theme and "success" or "output")
        end
        return
    end
    local pick = tonumber(arg)
    if arg == "next" then pick = (OSConfig.theme + 1) % (BD.THEME_LAST + 1) end
    if not pick then
        for i = 0, BD.THEME_LAST do
            if BD.THEMES[i].name:lower():find(arg, 1, true) then pick = i; break end
        end
    end
    if not pick or not BD.THEMES[pick] then ctx:Err("Unknown theme: " .. arg); return end
    OSConfig.theme = pick
    Topbar:SetTheme(BD.THEMES[pick])
    CLI:SetTheme(BD.THEMES[pick])
    ctx:Note("Theme " .. pick .. ": " .. BD.THEMES[pick].name)
    ctx:Save()
end, { options = function()
    local out = { "next" }
    for i = 0, BD.THEME_LAST do table.insert(out, (BD.THEMES[i].name:lower():gsub(" ", "_"))) end
    return out
end })

Commands:Add("volume", "system", "volume [0-100]", "Show or change the volume", function(ctx)
    if ctx.args[1] then
        local v = toNumber(ctx.args[1], 0, 100)
        if not v then ctx:Usage(); return end
        SoundSystem:SetVolume(v)
        OSConfig.volume = SoundSystem:GetVolume()
        SoundSystem:Sfx("success")
        ctx:Save()
    end
    ctx:Out("Volume: " .. SoundSystem:GetVolume() .. "%" .. (SoundSystem:IsAvailable() and "" or " (no AudioChip0)"))
end)

Commands:Add("sound", "system", "sound [on|off|stop|<effect>]", "Turn the effects on or off, or try one", function(ctx)
    local arg = (ctx.args[1] or ""):lower()
    if arg == "on" or arg == "off" then
        OSConfig.sfx = arg == "on"
        SoundSystem:SetSfx(OSConfig.sfx)
        SoundSystem:Sfx("success")
        ctx:Note("Sound effects " .. arg)
        ctx:Save()
    elseif arg == "stop" then
        SoundSystem:StopAll()
    elseif arg == "boot" then
        if not SoundSystem:PlaySample("boot.wav") then ctx:Err("boot.wav cannot be played") end
    elseif arg == "" then
        ctx:Out("Effects are " .. (SoundSystem:IsSfxOn() and "on" or "off") .. ". Try: sound boot, or sound "
            .. table.concat(SoundSystem:EffectNames(), "|"))
    elseif not SoundSystem:Sfx(arg) then
        ctx:Err("Cannot play: " .. arg)
    end
end, { options = function()
    local out = SoundSystem:EffectNames()
    for _, n in ipairs({ "on", "off", "stop", "boot" }) do table.insert(out, n) end
    return out
end })

Commands:Add("user", "system", "user [name]", "Show or change your name", function(ctx)
    if ctx.args[1] then
        OSConfig.username = table.concat(ctx.args, " "):sub(1, 20)
        ctx:Save()
    end
    ctx:Out("User: " .. OSConfig.username)
end)

Commands:Add("keys", "system", "keys [mix|es|us]", "Keyboard layout; alone shows where the symbols are", function(ctx)
    local arg = ctx.args[1]
    if arg then
        if not Utils:SetLayout(arg:lower()) then ctx:Usage(); return end
        OSConfig.keymap = Utils:GetLayout()
        ctx:Save()
    end
    ctx:Out("Layout: " .. Utils:GetLayout() .. "   (mix = IARG-OS classic, es = Spanish, us = American)", "success")
    local names = { "Alpha1", "Alpha2", "Alpha3", "Alpha4", "Alpha5", "Alpha6", "Alpha7", "Alpha8", "Alpha9", "Alpha0",
        "Minus", "Equals", "LeftBracket", "RightBracket", "Semicolon", "Quote", "Comma", "Period", "Slash",
        "Backslash", "BackQuote", "Less" }
    local rows = {}
    for _, key in ipairs(names) do
        local plain, shift = Utils:InputToChar(key, false), Utils:InputToChar(key, true)
        Utils:SetAltGr(true)
        local alt = Utils:InputToChar(key, false)
        Utils:SetAltGr(false)
        table.insert(rows, pad(key:gsub("Alpha", "Key "), 13) .. (plain or " ") .. "  " .. (shift or " ") .. "  " .. (alt or " "))
    end
    ctx:Out("Key, alone, with Shift, with AltGr:", "dim")
    ctx:Out(Utils:Columns(rows, BD.CLI_CHARS))
end, { options = function() return { "mix", "es", "us" } end })

Commands:Add("alias", "system", "alias [name=commands]", "Create a shortcut, e.g. alias ll=ls -l", function(ctx)
    if ctx.raw == "" then
        local names = {}
        for name, value in pairs(Shell:Aliases()) do table.insert(names, name .. " = " .. value) end
        table.sort(names)
        ctx:Out(#names > 0 and table.concat(names, "\n") or "No aliases. Try: alias ll=ls -l")
        return
    end
    local name, value = ctx.raw:match("^([%w_%-]+)%s*=%s*(.-)$")
    if not name or value == "" then ctx:Usage(); return end
    value = value:match('^"(.*)"$') or value:match("^'(.*)'$") or value
    Shell:SetAlias(name:lower(), value)
    ctx:Note("Alias: " .. name .. " = " .. value)
    ctx:Save()
end, { raw = true })

Commands:Add("unalias", "system", "unalias <name>", "Delete a shortcut", function(ctx)
    local name = ctx.args[1]
    if not name then ctx:Usage(); return end
    if not Shell:Aliases()[name] then ctx:Err("No such alias: " .. name); return end
    Shell:SetAlias(name, nil)
    ctx:Note("Alias deleted: " .. name)
    ctx:Save()
end)

Commands:Add("history", "system", "history", "Last lines you typed", function(ctx)
    local h = CLI:GetHistory()
    for i = #h, 1, -1 do ctx:Out(h[i], "text") end
end)

Commands:Add("sh", "system", "sh <file>", "Run the commands of a file; ~/autorun.sh runs at start", function(ctx)
    local text = ctx:Text(1)
    if not text then return end
    local done = ctx:Defer()
    Shell:RunLines(splitLines(text), function(t, kind)
        if kind == "error" then ctx:Note(t, kind) else ctx:Out(t, kind) end
    end, function(ok)
        ctx.failed = not ok
        done()
    end)
end)

Commands:Add("sleep", "system", "sleep <seconds>", "Wait, useful in scripts", function(ctx)
    local s = toNumber(ctx.args[1], 0, 3600)
    if not s then ctx:Usage(); return end
    Shell:After(s, ctx:Defer())
end)

local DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September",
    "October", "November", "December" }

Commands:Add("date", "system", "date", "Date and time", function(ctx)
    local d = gdt.RealityChip:GetDateTime()
    ctx:Out(string.format("%s, %d %s %d, %02d:%02d:%02d", DAYS[d.wday] or "?", d.day, MONTHS[d.month], d.year,
        d.hour, d.min, d.sec))
end)

-- Day of the week of a date, 0 = Monday (Sakamoto's method)
local function weekday(y, m, d)
    local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
    if m < 3 then y = y - 1 end
    return (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + t[m] + d + 6) % 7
end

Commands:Add("cal", "system", "cal [month] [year]", "Calendar", function(ctx)
    local now = gdt.RealityChip:GetDateTime()
    local m = ctx.args[1] and toNumber(ctx.args[1], 1, 12) or not ctx.args[1] and now.month
    local y = ctx.args[2] and toNumber(ctx.args[2], 1600, 9999) or not ctx.args[2] and now.year
    if not m or not y then ctx:Usage(); return end
    m, y = math.floor(m), math.floor(y)
    local leap = (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
    local days = ({ 31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[m]
    ctx:Out("  " .. MONTHS[m] .. " " .. y, "success")
    ctx:Out(" Mo Tu We Th Fr Sa Su", "dim")
    local segs, col = { { string.rep("   ", weekday(y, m, 1)), "text" } }, weekday(y, m, 1)
    for d = 1, days do
        local today = d == now.day and m == now.month and y == now.year
        table.insert(segs, { string.format(today and ">%2d" or " %2d", d), today and "prompt" or col > 4 and "dim" or "text" })
        col = col + 1
        if col == 7 or d == days then
            ctx:Out(segs)
            segs, col = {}, 0
        end
    end
end)

Commands:Add("uptime", "system", "uptime", "Time since the gadget was turned on", function(ctx)
    local t = math.floor(gdt.CPU0.Time)
    ctx:Out(string.format("Up %d h %02d min %02d s", math.floor(t / 3600), math.floor(t / 60) % 60, t % 60))
end)

Commands:Add("fetch", "system", "fetch", "Summary of the computer", function(ctx)
    local art = {
        " .--------------. ", " | .----------. | ", " | | >_ IARG  | | ", " | |          | | ",
        " | '----------' | ", " '------..------' ", "  ___.--''--.___  ", " |::::::::::::::| ",
    }
    local used, size = SaveSystem:Usage()
    local t = math.floor(gdt.CPU0.Time)
    local info = {
        { "", OSConfig.username .. "@iarg-os" },
        { "OS      ", "IARG-OS " .. BD.VERSION },
        { "Screen  ", BD.SW .. "x" .. BD.SH .. ", " .. BD.CLI_CHARS .. " columns" },
        { "Theme   ", BD.THEMES[OSConfig.theme].name },
        { "Uptime  ", math.floor(t / 60) .. " min" },
        { "Disk    ", used and size and used .. " of " .. size .. " bytes" or "no FlashMemory" },
        { "Items   ", VFS:CountNodes() .. " of " .. BD.VFS_MAX_NODES },
        { "Network ", Net:Problem() or "ready" },
    }
    for i, row in ipairs(art) do
        ctx:Out({ { row .. " ", "prompt" }, { info[i][1], "success" }, { info[i][2], i == 1 and "prompt" or "text" } })
    end
end)

Commands:Add("saver", "system", "saver [matrix|stars|pipes|<minutes>|off]", "Screensaver now, or after some minutes", function(ctx)
    local arg = (ctx.args[1] or ""):lower()
    local minutes = arg == "off" and 0 or toNumber(arg, 0, 600)
    if minutes then
        OSConfig.saver = minutes
        ctx:Note(minutes == 0 and "Automatic screensaver off" or "Screensaver after " .. minutes .. " min in the console")
        ctx:Save()
    else
        CLI:Launch("Screensaver", arg)
    end
end, { options = function() return { "matrix", "stars", "pipes", "off" } end })

Commands:Add("settings", "system", "settings", "Current settings and how to change them", function(ctx)
    local function row(label, value, how)
        ctx:Out({ { pad(label, 12), "success" }, { pad(tostring(value), 26), "text" }, { how, "dim" } })
    end
    row("Theme", BD.THEMES[OSConfig.theme].name, "theme <name>")
    row("Volume", SoundSystem:GetVolume() .. "%", "volume <0-100>")
    row("Effects", SoundSystem:IsSfxOn() and "on" or "off", "sound on|off")
    row("Keyboard", Utils:GetLayout(), "keys mix|es|us")
    row("User", OSConfig.username, "user <name>")
    row("Screensaver", OSConfig.saver == 0 and "off" or OSConfig.saver .. " min", "saver <minutes>|off")
    row("AI model", AIClient:Config().model, "edit ~/ai.cfg")
end)

Commands:Add("ver", "system", "ver", "Version of the system", function(ctx)
    ctx:Out("IARG-OS " .. BD.VERSION)
end)

Commands:Add("reboot", "system", "reboot", "Restart the system; the files are kept", function()
    CLI:Launch("__reboot__")
end)

Commands:Add("format", "system", "format confirm", "Delete ALL the files, settings and scores", function(ctx)
    if ctx.args[1] ~= "confirm" then
        ctx:Err("This deletes every file, setting and score, and cannot be undone.")
        ctx:Out("To do it, type: format confirm", "dim")
        return
    end
    SaveSystem:Wipe()
    OSConfig = { username = "user", theme = 0 }
    ctx:Save()
    CLI:Launch("__reboot__")
end)

---------------------------------------------------------------------------
-- Network and AI

local ASK_SYSTEM = "You are IARG, the assistant of IARG-OS, a small retro computer with a text console. "
    .. "Answer in the user's language, in plain text without markdown or emoji, under 80 words. "
    .. "Only if a console command does what the user wants, finish with one line 'CMD: ' and that "
    .. "command. Commands: %s. They support pipes, > and quotes."

local _suggested = nil

Commands:Add("ask", "net", "ask <question>", "Ask the AI; a file can be piped: cat a.txt | ask summarize", function(ctx)
    if ctx.raw == "" and not ctx.input then CLI:Launch("AIChat"); return end
    local question = Utils:ToUTF8(ctx.raw)
    if ctx.input then question = question .. "\n\n" .. Utils:ToUTF8(ctx.input) end
    local usages = {}
    for _, s in ipairs(_list) do
        if not s.hidden then table.insert(usages, s.usage) end
    end
    local done = ctx:Defer()
    AIClient:Chat(string.format(ASK_SYSTEM, table.concat(usages, ", ")), { { role = "user", content = question } },
        function(text, err)
            if err then ctx:Err(err); done(); return end
            text = AIClient:ToScreen(text)
            local cmd = text:match("CMD:%s*([^\n]+)")
            text = text:gsub("\n*%s*CMD:[^\n]*", "")
            for _, ln in ipairs(Utils:WrapText(text, BD.CLI_CHARS)) do ctx:Out(ln, "text") end
            if cmd and not ctx.piped then
                _suggested = cmd:match("^%s*(.-)%s*$")
                ctx:Note("Suggested: " .. _suggested, "prompt")
                ctx:Note("Type 'do' to run it.", "dim")
            end
            done()
        end)
end, { raw = true })

Commands:Add("do", "net", "do", "Run the command suggested by the AI", function(ctx)
    local cmd = _suggested
    if not cmd then ctx:Err("Nothing suggested yet. Use: ask <question>"); return end
    _suggested = nil
    ctx:Note("> " .. cmd, "prompt")
    local done = ctx:Defer()
    Shell:RunLines({ cmd }, function(t, kind)
        if kind == "error" then ctx:Note(t, kind) else ctx:Out(t, kind) end
    end, function(ok)
        ctx.failed = not ok
        done()
    end)
end)

local WEATHER = {
    [0] = "clear", [1] = "mostly clear", [2] = "partly cloudy", [3] = "cloudy", [45] = "fog", [48] = "fog",
    [51] = "light drizzle", [53] = "drizzle", [55] = "heavy drizzle", [56] = "icy drizzle", [57] = "icy drizzle",
    [61] = "light rain", [63] = "rain", [65] = "heavy rain", [66] = "icy rain", [67] = "icy rain",
    [71] = "light snow", [73] = "snow", [75] = "heavy snow", [77] = "snow grains", [80] = "light showers",
    [81] = "showers", [82] = "heavy showers", [85] = "snow showers", [86] = "snow showers",
    [95] = "storm", [96] = "storm with hail", [99] = "storm with hail",
}

Commands:Add("weather", "net", "weather <city>", "Weather now and the next days (open-meteo.com)", function(ctx)
    local city = table.concat(ctx.args, " ")
    if city == "" then city = OSConfig.city or "" end
    if city == "" then ctx:Usage(); return end
    local done = ctx:Defer()
    local function fail(err) ctx:Err("Weather: " .. err); done() end

    Net:Get("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" .. Net:Escape(city), function(text, err)
        if err then fail(err); return end
        local data = Json:Decode(text)
        local place = type(data) == "table" and data.results and data.results[1]
        if not place then fail("city not found: " .. city); return end
        Net:Get("https://api.open-meteo.com/v1/forecast?timezone=auto&forecast_days=4&latitude=" .. place.latitude
            .. "&longitude=" .. place.longitude
            .. "&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m"
            .. "&daily=weather_code,temperature_2m_max,temperature_2m_min", function(text2, err2)
            if err2 then fail(err2); return end
            local w = Json:Decode(text2)
            if type(w) ~= "table" or not w.current or not w.daily then fail("unexpected answer"); return end
            if OSConfig.city ~= city then OSConfig.city = city; ctx:Save() end
            ctx:Out(Utils:FixEncoding(place.name .. ", " .. (place.country or "")), "success")
            ctx:Out(string.format("  Now  %d C, %s, humidity %d%%, wind %d km/h", math.floor(w.current.temperature_2m + 0.5),
                WEATHER[w.current.weather_code] or "?", w.current.relative_humidity_2m, w.current.wind_speed_10m), "text")
            for i = 2, #w.daily.time do
                local y, m, d = w.daily.time[i]:match("(%d+)-(%d+)-(%d+)")
                local day = DAYS[(weekday(tonumber(y), tonumber(m), tonumber(d)) + 1) % 7 + 1]
                ctx:Out(string.format("  %s  %3d to %d C, %s", day:sub(1, 3), math.floor(w.daily.temperature_2m_min[i] + 0.5),
                    math.floor(w.daily.temperature_2m_max[i] + 0.5), WEATHER[w.daily.weather_code[i]] or "?"))
            end
            done()
        end)
    end)
end)

Commands:Add("wget", "net", "wget <url> [file]", "Download a text; without file it is shown", function(ctx)
    local url, file = ctx.args[1], ctx.args[2]
    if not url then ctx:Usage(); return end
    if not url:find("^https?://") then url = "https://" .. url end
    local done = ctx:Defer()
    Net:Get(url, function(text, err)
        if err then ctx:Err(err); done(); return end
        if text:find("%z") then ctx:Err("Not a text"); done(); return end
        text = text:gsub("\r\n", "\n")
        if text:find("<html") or text:find("<HTML") then
            -- Keep only the readable part of a web page
            text = text:gsub("<script.->.-</script>", ""):gsub("<style.->.-</style>", ""):gsub("<[^>]*>", "")
            text = text:gsub("&nbsp;", " "):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
                :gsub("&#39;", "'"):gsub("&amp;", "&"):gsub("[ \t]+", " "):gsub("\n%s*\n+", "\n")
        end
        text = Utils:FixEncoding(text)
        if #text > BD.TP_MAX_CHARS then
            text = text:sub(1, BD.TP_MAX_CHARS)
            ctx:Note("Cut to " .. BD.TP_MAX_CHARS .. " characters", "dim")
        end
        if file then
            local node, why = VFS:Write(file, CLI:GetCWD(), text)
            if node then ctx:Note("Saved: " .. VFS:DisplayPath(node)); ctx:Save() else ctx:Err(why) end
        else
            ctx:Out(text, "text")
        end
        done()
    end)
end)

---------------------------------------------------------------------------
-- Fun

local FORTUNES = {
    "There are 10 kinds of people: those who read binary and those who do not.",
    "It works on my gadget.",
    "A backup today is a smile tomorrow.",
    "Have you tried turning it off and on again?",
    "The best code is the code you did not have to write.",
    "Weeks of coding can save you hours of planning.",
    "To err is human; to really mess up you need root.",
    "Your next Tetris piece will not be the long one.",
    "640K ought to be enough for anybody.",
    "The cloud is just someone else's gadget.",
    "Bug: a feature nobody has documented yet.",
    "A cable you throw away today will be needed tomorrow.",
}

Commands:Add("fortune", "fun", "fortune", "A random thought", function(ctx)
    ctx:Out(FORTUNES[math.random(#FORTUNES)], "text")
end)

Commands:Add("cowsay", "fun", "cowsay <text>", "A cow says it; also: fortune | cowsay", function(ctx)
    local text = #ctx.words > 0 and table.concat(ctx.words, " ") or ctx.input or "Moo"
    local lines, w = Utils:WrapText(text, 50), 0
    for _, ln in ipairs(lines) do w = math.max(w, #ln) end
    ctx:Out(" " .. string.rep("_", w + 2))
    for _, ln in ipairs(lines) do ctx:Out("| " .. pad(ln, w) .. " |") end
    ctx:Out(" " .. string.rep("-", w + 2))
    ctx:Out("    \\   ^__^\n     \\  (oo)\\_______\n        (__)\\       )\\/\\\n            ||----w |\n            ||     ||")
end)

Commands:Add("dice", "fun", "dice [2d6]", "Roll dice", function(ctx)
    local n, sides = (ctx.args[1] or "1d6"):lower():match("^(%d*)d(%d+)$")
    n, sides = toNumber(n == "" and "1" or n, 1, 50), toNumber(sides, 2, 1000)
    if not n or not sides then ctx:Usage(); return end
    local total, rolls = 0, {}
    for i = 1, n do
        rolls[i] = math.random(sides)
        total = total + rolls[i]
    end
    ctx:Out(table.concat(rolls, " + ") .. (n > 1 and " = " .. total or ""), "text")
end)

Commands:Add("play", "fun", "play <notes>", "Play notes, e.g. play C4 E4 G4:2 - C5 (- rest, :2 length)", function(ctx)
    local text = #ctx.words > 0 and table.concat(ctx.words, " ") or ctx.input
    if not text then ctx:Usage(); return end
    if not SoundSystem:IsAvailable() then ctx:Err("No AudioChip0"); return end
    local ok, bad = SoundSystem:Melody(text)
    if not ok then ctx:Err(bad and "Not a note: " .. bad or "The notes cannot be played") end
end)

---------------------------------------------------------------------------

return Commands

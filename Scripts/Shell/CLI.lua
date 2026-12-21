---------------------------------------------------------------------------
-- CLI.lua -- Command Line Interface for IARG-OS
--
-- Available commands:
--   ls                    - list current directory contents
--   cd <name>             - enter folder
--   cd ..                 - go up one level
--   mkdir <name>          - create folder
--   touch <name>          - create empty text file
--   rm <name>             - delete file or empty folder
--   rename <old> <new>    - rename item
--   mv <src> <dst>        - move/rename item
--   cat <name>            - print file contents
--   run textpad [file]    - open text editor
--   run ai                - open AI chat
--   run calc              - open calculator
--   run mixer [clip]      - open RetroMixer sequencer
--   game tetris|chess     - launch a game
--   sys                   - system & network info
--   theme <0-9>           - change visual theme
--   sound <action>        - test the audio (boot|error|success|stop)
--   help                  - show help
--   clear / cls           - clear screen
--
-- Nodes whose name starts with "__" are internal (e.g. the AI session) and
-- are hidden from ls.
---------------------------------------------------------------------------

-- BD, VFS, SaveSystem are globals loaded by IARG-OS.lua

CLI = {}

local _video    = nil
local _font     = nil
local _theme    = nil
local _keyboard = nil
local _onLaunch = nil

local outputBuf  = {}
local MAX_OUTPUT = 200

local inputLine = ""
local cursorPos = 0
local blinkT    = 0

local history = {}
local histIdx = 0

local outputScrollOffset = 0
local maxScrollOffset    = 0

local scrollKey    = nil
local scrollTimer  = 0
local scrollSpeed  = 6
local scrollActive = false

local cwd = nil

---------------------------------------------------------------------------
-- Local text print

local function tp(x, y, txt, col)
    if not _font or not _video then return end
    for i = 1, #txt do
        local ch = txt:sub(i, i)
        local spriteCol, spriteRow = Utils:GetSpriteCoords(ch)
        _video:DrawSprite(
            vec2(x + (i-1) * BD.CHAR_W, y),
            _font,
            spriteCol,
            spriteRow,
            col, color.clear)
    end
end

---------------------------------------------------------------------------
-- Convert UTF-8 special chars to custom font sprite bytes
-- Sprite positions: ñ=row3col31 Ñ=row4col0 ¿=row4col1 ¡=row4col3

local function fixEncoding(s)
    return Utils:FixEncoding(s)
end

---------------------------------------------------------------------------
-- Current working directory string

local function cwdStr()
    if not cwd then return "/" end
    local p = VFS:GetPath(cwd)
    p = p:gsub("^root", "~")
    return p
end

---------------------------------------------------------------------------
-- Add line to output buffer

function CLI:_out(txt, col)
    col = col or _theme.output
    local maxCols = BD.CLI_CHARS
    if #txt == 0 then
        table.insert(outputBuf, {text = "", color = col})
    else
        while #txt > 0 do
            table.insert(outputBuf, {text = txt:sub(1, maxCols), color = col})
            txt = txt:sub(maxCols + 1)
        end
    end
    while #outputBuf > MAX_OUTPUT do
        table.remove(outputBuf, 1)
    end
    outputScrollOffset = 0
    local sw = _video and _video.Width or BD.SW
    local sh = _video and _video.Height or BD.SH
    local promptY     = sh - BD.CHAR_H - 2
    local outputBottom = promptY - 4
    local visLines    = math.floor((outputBottom - BD.CONTENT_Y) / BD.CHAR_H)
    maxScrollOffset   = math.max(0, #outputBuf - visLines)
end

---------------------------------------------------------------------------
-- Helper function to find file with space-to-underscore conversion

local function findFileWithSpaces(directory, filename)
    -- First try exact match
    local exactMatch = VFS:FindChild(directory, filename)
    if exactMatch then
        return exactMatch
    end
    
    -- If not found, try replacing spaces with underscores
    local underscoreName = filename:gsub(" ", "_")
    local underscoreMatch = VFS:FindChild(directory, underscoreName)
    if underscoreMatch then
        return underscoreMatch
    end
    
    -- If still not found, try replacing underscores with spaces
    local spaceName = filename:gsub("_", " ")
    local spaceMatch = VFS:FindChild(directory, spaceName)
    if spaceMatch then
        return spaceMatch
    end
    
    return nil
end

---------------------------------------------------------------------------
-- Short feedback sounds (only if the sample exists in the ROM)

local function sfx(name)
    if SoundSystem and SoundSystem.PlaySample then
        SoundSystem:PlaySample(name)
    end
end

-- Resolves "a/b/c" from cwd. Returns parentFolder, lastName (or nil, error).
-- Supports "..", "~" and a leading "/" for the root.
local function resolvePath(path)
    local folder = cwd
    if path:sub(1,1) == "/" then folder = VFS:GetRoot() end
    local parts = {}
    for part in path:gmatch("[^/]+") do table.insert(parts, part) end
    if #parts == 0 then return VFS:GetRoot(), nil end
    for i = 1, #parts - 1 do
        local part = parts[i]
        if part == ".." then
            if not folder.parent then return nil, "cannot go above root" end
            folder = folder.parent
        elseif part == "~" then
            folder = VFS:GetRoot()
        elseif part ~= "." then
            local nextDir = VFS:FindChild(folder, part)
            if not nextDir or nextDir.type ~= BD.NT_FOLDER then
                return nil, "path not found: " .. part
            end
            folder = nextDir
        end
    end
    return folder, parts[#parts]
end

---------------------------------------------------------------------------
-- Init

function CLI:Init(video, font, themeData, keyboard, onLaunch)
    _video    = video
    _font     = font
    _theme    = themeData
    _keyboard = keyboard
    _onLaunch = onLaunch
    cwd       = VFS:GetRoot()
    outputBuf = {}
    inputLine = ""
    cursorPos = 0
    history   = {}
    histIdx   = 0
    outputScrollOffset = 0
    maxScrollOffset    = 0

    self:_out("IARG-OS v0.1 -- Console Mode", _theme.success)
    self:_out("Type 'help' to see available commands.", _theme.dim)
    self:_out("", _theme.text)
end

function CLI:SetTheme(t) _theme = t end
function CLI:GetCWD()    return cwd end

---------------------------------------------------------------------------
-- Execute command

function CLI:_execute(cmdStr)
    if cmdStr ~= "" then
        table.insert(history, 1, cmdStr)
        if #history > 50 then table.remove(history) end
    end
    histIdx = 0

    self:_out(cwdStr() .. " " .. BD.PROMPT_PREFIX .. cmdStr, _theme.prompt)
    if cmdStr == "" then return end

    local parts = {}
    for p in cmdStr:gmatch("%S+") do table.insert(parts, p) end
    local cmd  = parts[1]:lower()
    local arg1 = parts[2]
    local arg2 = parts[3]

    if cmd == "clear" or cmd == "cls" then
        outputBuf = {}
        outputScrollOffset = 0
        maxScrollOffset    = 0

    elseif cmd == "help" then
        self:_out("Available commands:", _theme.success)
        self:_out("  ls                 List current directory", _theme.output)
        self:_out("  cd <name>          Enter folder", _theme.output)
        self:_out("  cd ..              Go up one level", _theme.output)
        self:_out("  mkdir <name>       Create folder", _theme.output)
        self:_out("  touch <name>       Create text file", _theme.output)
        self:_out("  rm <name>          Delete file or folder", _theme.output)
        self:_out("  rename <old> <new> Rename item", _theme.output)
        self:_out("  mv <src> <dst>     Move/rename item", _theme.output)
        self:_out("  cat <name>         Print file contents", _theme.output)
        self:_out("  run textpad [file] Open text editor", _theme.output)
        self:_out("  run ai             Open AI chat (needs ai.cfg)", _theme.output)
        self:_out("  run calc           Open calculator", _theme.output)
        self:_out("  run mixer [clip]   Open RetroWave sequencer", _theme.output)
        self:_out("  sys                System & network info", _theme.output)
        self:_out("  game tetris|chess  Launch a game", _theme.output)
        self:_out("  theme <0-9>        Change visual theme", _theme.output)
        self:_out("  sound <action>     Audio test: boot|error|success|stop", _theme.output)
        self:_out("  help               Show this help", _theme.output)
        self:_out("  clear              Clear screen", _theme.output)
        self:_out("Navigation:", _theme.success)
        self:_out("  Up/Down arrows     Navigate command history", _theme.output)
        self:_out("  Ctrl+Up/Down       Scroll terminal output", _theme.output)
        self:_out("  Left/Right arrows  Move cursor in input", _theme.output)
        self:_out("  Ctrl+L             Clear screen", _theme.output)

    elseif cmd == "ls" then
        local children = {}
        for _, node in ipairs(VFS:GetChildren(cwd)) do
            if not VFS:IsHidden(node) then table.insert(children, node) end
        end
        if #children == 0 then
            self:_out("  (empty)", _theme.dim)
        else
            for _, node in ipairs(children) do
                local suffix = node.type == BD.NT_FOLDER and "/" or ""
                local info   = ""
                if (node.type == BD.NT_TXT or node.type == BD.NT_CFG) and node.data then
                    info = "  [" .. #node.data .. " ch]"
                end
                local col = node.type == BD.NT_FOLDER and _theme.prompt or _theme.text
                self:_out("  " .. node.name .. suffix .. info, col)
            end
        end

    elseif cmd == "cd" then
        if not arg1 then
            self:_out("Usage: cd <name> | cd ..", _theme.error)
        elseif arg1 == ".." then
            if cwd.parent then cwd = cwd.parent
            else self:_out("Already at root.", _theme.dim) end
        elseif arg1 == "~" or arg1 == "/" then
            cwd = VFS:GetRoot()
        else
            local target = VFS:FindChild(cwd, arg1)
            if not target then
                self:_out("Not found: " .. arg1, _theme.error)
            elseif target.type ~= BD.NT_FOLDER then
                self:_out(arg1 .. " is not a folder.", _theme.error)
            else
                cwd = target
            end
        end

    elseif cmd == "mkdir" then
        if not arg1 or arg1 == "" then
            self:_out("Usage: mkdir <name>", _theme.error)
        elseif VFS:FindChild(cwd, arg1) then
            self:_out("Already exists: " .. arg1, _theme.error)
        else
            local node = VFS:CreateFolder(cwd, arg1)
            if node then
                self:_out("Folder created: " .. arg1, _theme.success)
                SaveSystem:Save(OSConfig)
                sfx("success.wav")
            else
                self:_out("Error: node limit reached (" .. BD.VFS_MAX_NODES .. ").", _theme.error)
                sfx("error.wav")
            end
        end

    elseif cmd == "touch" then
        if not arg1 or arg1 == "" then
            self:_out("Usage: touch <name>", _theme.error)
        elseif VFS:FindChild(cwd, arg1) then
            self:_out("Already exists: " .. arg1, _theme.error)
        else
            local ntype = arg1:match("%.cfg$") and BD.NT_CFG or BD.NT_TXT
            local node  = VFS:CreateFile(cwd, arg1, ntype, "")
            if node then
                self:_out("File created: " .. arg1, _theme.success)
                SaveSystem:Save(OSConfig)
                sfx("success.wav")
            else
                self:_out("Error: node limit reached (" .. BD.VFS_MAX_NODES .. ").", _theme.error)
                sfx("error.wav")
            end
        end

    elseif cmd == "rm" then
        if not arg1 then
            self:_out("Usage: rm <name>", _theme.error)
        else
            local target = findFileWithSpaces(cwd, arg1)
            if not target then
                self:_out("Not found: " .. arg1, _theme.error)
            elseif target.type == BD.NT_FOLDER and #target.children > 0 then
                self:_out("Folder is not empty.", _theme.error)
            else
                VFS:Delete(target)
                self:_out("Deleted: " .. arg1, _theme.success)
                SaveSystem:Save(OSConfig)
            end
        end

    elseif cmd == "rename" then
        if not arg1 or not arg2 then
            self:_out("Usage: rename <old_name> <new_name>", _theme.error)
        else
            local target = findFileWithSpaces(cwd, arg1)
            if not target then
                self:_out("Not found: " .. arg1, _theme.error)
            elseif VFS:FindChild(cwd, arg2) then
                self:_out("Already exists: " .. arg2, _theme.error)
            else
                VFS:Rename(target, arg2)
                self:_out("Renamed: " .. arg1 .. " -> " .. arg2, _theme.success)
                SaveSystem:Save(OSConfig)
            end
        end

    elseif cmd == "mv" then
        if not arg1 or not arg2 then
            self:_out("Usage: mv <source> <destination>", _theme.error)
            self:_out("  mv a.txt b.txt   mv a.txt docs/   mv a.txt ../b.txt", _theme.dim)
        else
            local source = findFileWithSpaces(cwd, arg1)
            if not source then
                self:_out("Not found: " .. arg1, _theme.error)
            else
                local destParent, destName = resolvePath(arg2)
                if destParent and destName then
                    -- "mv a.txt docs" moves into the folder docs if it exists
                    local target = VFS:FindChild(destParent, destName)
                    if target and target.type == BD.NT_FOLDER and target ~= source then
                        destParent = target
                        destName = source.name
                    end
                elseif destParent then
                    destName = source.name   -- "mv a.txt /"
                end
                if arg2:sub(-1) == "/" and destParent and destName ~= source.name then
                    -- trailing slash means "into this folder"
                    local folder = VFS:FindChild(destParent, destName)
                    if folder and folder.type == BD.NT_FOLDER then
                        destParent = folder
                        destName = source.name
                    else
                        destParent, destName = nil, "path not found: " .. arg2
                    end
                end
                if not destParent then
                    self:_out("Error: " .. tostring(destName), _theme.error)
                else
                    local ok, err = VFS:Move(source, destParent, destName)
                    if ok then
                        self:_out("Moved: " .. arg1 .. " -> " .. VFS:GetPath(source):gsub("^root", "~"), _theme.success)
                        SaveSystem:Save(OSConfig)
                    else
                        self:_out("Error: " .. tostring(err), _theme.error)
                    end
                end
            end
        end

    elseif cmd == "cat" then
        if not arg1 then
            self:_out("Usage: cat <filename>", _theme.error)
        else
            local target = findFileWithSpaces(cwd, arg1)
            if not target then
                self:_out("Not found: " .. arg1, _theme.error)
            elseif target.type == BD.NT_FOLDER then
                self:_out(arg1 .. " is a folder.", _theme.error)
            elseif not target.data or #target.data == 0 then
                self:_out("(empty file)", _theme.dim)
            else
                local lineNum = 0
                for line in (target.data .. "\n"):gmatch("([^\n]*)\n") do
                    lineNum = lineNum + 1
                    self:_out(line, _theme.text)
                    if lineNum > 40 then
                        self:_out("... (" .. #target.data .. " chars total)", _theme.dim)
                        break
                    end
                end
            end
        end

    elseif cmd == "run" then
        if not arg1 then
            self:_out("Usage: run textpad [file] | run ai | run calc | run mixer [clip]", _theme.error)
        elseif arg1:lower() == "textpad" then
            local fileNode = nil
            if arg2 then
                fileNode = findFileWithSpaces(cwd, arg2)
                if not fileNode then
                    fileNode = VFS:CreateFile(cwd, arg2, BD.NT_TXT, "")
                    if fileNode then
                        self:_out("Created: " .. arg2, _theme.dim)
                        SaveSystem:Save(OSConfig)
                    end
                end
                if fileNode and fileNode.type ~= BD.NT_TXT and fileNode.type ~= BD.NT_CFG then
                    self:_out(arg2 .. " is not an editable file.", _theme.error)
                    fileNode = nil
                end
            else
                -- No file specified - create untitled node in memory only
                fileNode = nil -- Don't create any file until user saves manually
            end
            if _onLaunch then _onLaunch("TextPad", fileNode) end
        elseif arg1:lower() == "ai" then
            if _onLaunch then _onLaunch("AIChat", nil) end
        elseif arg1:lower() == "calc" then
            self:_out("Launching Calculator...", _theme.success)
            if _onLaunch then _onLaunch("Calculator", nil) end
        elseif arg1:lower() == "mixer" then
            local fileNode = nil
            if arg2 then
                fileNode = findFileWithSpaces(cwd, arg2)
                if fileNode then
                    self:_out("Loading clip: " .. arg2, _theme.success)
                else
                    self:_out("Clip not found: " .. arg2, _theme.error)
                    fileNode = nil
                end
            end
            self:_out("Launching RetroMixer...", _theme.success)
            if _onLaunch then _onLaunch("RetroMixer", fileNode) end
        else
            self:_out("Unknown app: " .. arg1, _theme.error)
            self:_out("Available apps: textpad, ai, calc, mixer", _theme.dim)
        end

    elseif cmd == "game" then
        if not arg1 then
            self:_out("Usage: game <name>", _theme.error)
            self:_out("Available games:", _theme.success)
            self:_out("  tetris", _theme.output)
            self:_out("  chess", _theme.output)
        else
            local name = arg1:lower()
            if name == "tetris" then
                if _onLaunch then _onLaunch("Tetris", nil) end
            elseif name == "chess" then
                if _onLaunch then _onLaunch("Chess", nil) end
            else
                self:_out("Unknown game: " .. arg1, _theme.error)
                self:_out("Available: tetris, chess", _theme.dim)
            end
        end

    elseif cmd == "sys" then
        if _onLaunch then _onLaunch("SysInfo", nil) end

    elseif cmd == "theme" then
        if not arg1 then
            self:_out("Usage: theme <0-9>", _theme.error)
            for i = 0, 9 do
                local td = BD.THEME_DATA[i]
                if td then
                    self:_out("  " .. i .. " = " .. td.name, _theme.dim)
                end
            end
        else
            local n = tonumber(arg1)
            if not n or not BD.THEMES[n] then
                self:_out("Invalid theme. Valid values: 0-9", _theme.error)
            else
                OSConfig.theme = n
                _theme = BD.THEMES[n]
                SaveSystem:Save(OSConfig)
                self:_out("Theme applied: " .. n, _theme.success)
                if _onLaunch then _onLaunch("__theme__", n) end
            end
        end

    elseif cmd == "sound" then
        local samples = { boot = "boot.wav", error = "error.wav", success = "success.wav" }
        local action = arg1 and arg1:lower() or nil
        if not SoundSystem or not SoundSystem:IsAvailable() then
            self:_out("Sound system not available (no AudioChip0).", _theme.error)
        elseif not action then
            self:_out("Usage: sound <boot|error|success|stop>", _theme.output)
            self:_out("Volume: " .. math.floor(SoundSystem:GetVolume() * 100) .. "%  " ..
                (SoundSystem:IsPlaying() and "(playing)" or "(idle)"), _theme.dim)
        elseif action == "stop" then
            SoundSystem:Stop()
            self:_out("Sound stopped", _theme.dim)
        elseif samples[action] then
            if SoundSystem:PlaySample(samples[action]) then
                self:_out("Playing " .. samples[action], _theme.success)
            else
                self:_out(samples[action] .. " not found in ROM", _theme.error)
            end
        else
            self:_out("Unknown sound action: " .. action, _theme.error)
        end

    else
        self:_out("Unknown command: '" .. cmd .. "'. Type 'help'.", _theme.error)
    end
end

---------------------------------------------------------------------------
-- HandleKey

function CLI:HandleKey(name, shift, ctrl)
    if ctrl then
        if name == "UpArrow" then
            if outputScrollOffset < maxScrollOffset then
                scrollKey = "UpArrow"; scrollTimer = 0; scrollActive = true
                outputScrollOffset = outputScrollOffset + 1
            end
            return
        end
        if name == "DownArrow" then
            if outputScrollOffset > 0 then
                scrollKey = "DownArrow"; scrollTimer = 0; scrollActive = true
                outputScrollOffset = outputScrollOffset - 1
            end
            return
        end
    end

    if name == "UpArrow" then
        if #history > 0 then
            histIdx   = math.min(histIdx + 1, #history)
            inputLine = history[histIdx]
            cursorPos = #inputLine
        end
        return
    end
    if name == "DownArrow" then
        if histIdx > 1 then
            histIdx   = histIdx - 1
            inputLine = history[histIdx]
            cursorPos = #inputLine
        elseif histIdx == 1 then
            histIdx = 0; inputLine = ""; cursorPos = 0
        end
        return
    end

    if name == "LeftArrow"  then cursorPos = math.max(0, cursorPos-1);          return end
    if name == "RightArrow" then cursorPos = math.min(#inputLine, cursorPos+1); return end
    if name == "Home"       then cursorPos = 0;                                  return end
    if name == "End"        then cursorPos = #inputLine;                         return end

    if name == "Backspace" then
        if cursorPos > 0 then
            inputLine = inputLine:sub(1,cursorPos-1) .. inputLine:sub(cursorPos+1)
            cursorPos = cursorPos - 1
        end
        return
    end
    if name == "Delete" then
        if cursorPos < #inputLine then
            inputLine = inputLine:sub(1,cursorPos) .. inputLine:sub(cursorPos+2)
        end
        return
    end

    if name == "Return" or name == "KeypadEnter" then
        self:_execute(inputLine)
        inputLine = ""; cursorPos = 0
        return
    end

    if ctrl and name == "L" then
        outputBuf = {}; outputScrollOffset = 0; maxScrollOffset = 0
        return
    end

    local maxLen = BD.CLI_CHARS - #cwdStr() - 4
    if #inputLine < maxLen then
        local char = self:_inputToChar(name, shift)
        if char then
            inputLine = inputLine:sub(1,cursorPos) .. char .. inputLine:sub(cursorPos+1)
            cursorPos = cursorPos + 1
        end
    end

    scrollKey = nil; scrollActive = false; scrollTimer = 0
end

---------------------------------------------------------------------------
-- HandleKeyRelease

function CLI:HandleKeyRelease(name, shift, ctrl)
    if ctrl and (name == "UpArrow" or name == "DownArrow") then
        if scrollKey == name then
            scrollKey = nil; scrollActive = false; scrollTimer = 0
        end
    end
end

---------------------------------------------------------------------------
-- InputName to printable character

function CLI:_inputToChar(name, shift)
    return Utils:InputToChar(name, shift)
end

---------------------------------------------------------------------------
-- Update

function CLI:Update()
    blinkT = blinkT + 1
    if blinkT >= BD.CURSOR_BLINK * 2 then blinkT = 0 end

    if scrollActive and scrollKey then
        scrollTimer = scrollTimer + 1
        if scrollTimer >= scrollSpeed then
            if scrollKey == "UpArrow" then
                if outputScrollOffset < maxScrollOffset then
                    outputScrollOffset = outputScrollOffset + 1
                else scrollActive = false end
            elseif scrollKey == "DownArrow" then
                if outputScrollOffset > 0 then
                    outputScrollOffset = outputScrollOffset - 1
                else scrollActive = false end
            end
            scrollTimer = 0
        end
    end
end

---------------------------------------------------------------------------
-- Draw

function CLI:Draw()
    if not _video or not _theme then return end

    local sw = _video.Width
    local sh = _video.Height

    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(sw-1, sh-1), _theme.bg)

    local promptY   = sh - BD.CHAR_H - 2
    local promptStr = cwdStr() .. " " .. BD.PROMPT_PREFIX

    _video:DrawLine(vec2(0, promptY-2), vec2(sw-1, promptY-2), _theme.dim)

    local outputBottom = promptY - 4
    local visLines     = math.floor((outputBottom - BD.CONTENT_Y) / BD.CHAR_H)

    maxScrollOffset = math.max(0, #outputBuf - visLines)
    if outputScrollOffset > maxScrollOffset then outputScrollOffset = maxScrollOffset end

    local startIdx = math.max(1, #outputBuf - visLines + 1 - outputScrollOffset)
    local endIdx   = math.min(#outputBuf, startIdx + visLines - 1)
    for i = startIdx, endIdx do
        local entry = outputBuf[i]
        local lineY = BD.CONTENT_Y + (i - startIdx) * BD.CHAR_H + 2
        if lineY < outputBottom then
            tp(BD.CLI_X, lineY, fixEncoding(entry.text), entry.color)
        end
    end

    if outputScrollOffset > 0 then
        local ind = "^" .. outputScrollOffset
        tp(sw - (#ind+1)*BD.CHAR_W - 2, outputBottom - BD.CHAR_H, ind, _theme.dim)
    end

    tp(BD.CLI_X, promptY, promptStr, _theme.prompt)

    local inputX = BD.CLI_X + #promptStr * BD.CHAR_W
    tp(inputX, promptY, inputLine, _theme.text)

    if blinkT < BD.CURSOR_BLINK then
        local cx = inputX + cursorPos * BD.CHAR_W
        _video:DrawLine(vec2(cx, promptY), vec2(cx, promptY+BD.CHAR_H-1), _theme.cursor)
    end
end

---------------------------------------------------------------------------

return CLI
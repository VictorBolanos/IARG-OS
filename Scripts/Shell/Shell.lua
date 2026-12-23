---------------------------------------------------------------------------
-- Shell.lua -- Command line interpreter
--
-- Runs what the user types in the CLI and the .sh scripts:
--   cmd a "b c"      quoted arguments
--   a | b            the output of a is the input of b
--   a > f, a >> f    write / append the output to a file
--   a ; b, a && b    one after another; && stops if a failed
--   *.txt, no?e      wildcards
-- The commands are in Commands.lua. Those marked as raw (ask, calc, alias)
-- receive the rest of the line untouched, without any of the above.
--
-- Commands can finish later (network, sleep), so execution goes forward with
-- callbacks. Cancel() makes every pending callback of the current run void.
---------------------------------------------------------------------------

-- VFS, Commands, CLI, SaveSystem are globals loaded by IARG-OS.lua

Shell = {}

local MAX_DEPTH = 4     -- scripts that call scripts

local _run    = 0       -- id of the current run
local _busy   = false
local _depth  = 0
local _timers = {}      -- { left, fn, run }

---------------------------------------------------------------------------
-- Aliases, saved in OSConfig.aliases as "name=text" lines

local function readAliases()
    local out = {}
    for name, value in (OSConfig.aliases or ""):gmatch("([^=\n]+)=([^\n]*)") do out[name] = value end
    return out
end

function Shell:Aliases() return readAliases() end

function Shell:SetAlias(name, value)
    local all, lines = readAliases(), {}
    all[name] = value
    for k, v in pairs(all) do table.insert(lines, k .. "=" .. v) end
    table.sort(lines)
    OSConfig.aliases = table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- Parser

-- Reads the token at i (not a space). Returns { op } or { text, quoted } and
-- the next index. Quotes only count at the start of a word: don't is a word.
local function readToken(line, i)
    local two = line:sub(i, i + 1)
    if two == "&&" or two == ">>" then return { op = two }, i + 2 end
    local c = line:sub(i, i)
    if c == "|" or c == ";" or c == ">" then return { op = c }, i + 1 end
    if c == '"' or c == "'" then
        local close = line:find(c, i + 1, true)
        if close then return { text = line:sub(i + 1, close - 1), quoted = true }, close + 1 end
    end
    local j = line:find("[%s|;>]", i + 1) or #line + 1
    local amp = line:find("&&", i, true)
    if amp and amp < j then j = amp end
    return { text = line:sub(i, j - 1) }, j
end

-- Replaces an alias at position i by its text
local function expandAlias(line, i)
    local aliases, seen = readAliases(), {}
    while true do
        local tok, after = readToken(line, i)
        local name = tok.text
        if not name or tok.quoted or seen[name] or not aliases[name] then return line, tok, after end
        seen[name] = true
        line = line:sub(1, i - 1) .. aliases[name] .. line:sub(after)
    end
end

-- Returns a list of { cond, cmds = { {name, args, raw} }, file, append }
local function parse(line)
    local list, pipe, cond, needCmd, i = {}, nil, ";", false, 1
    while true do
        i = line:find("%S", i)
        if not i then
            if needCmd then return nil, "a command is missing at the end" end
            return list
        end
        local tok, after
        line, tok, after = expandAlias(line, i)
        if tok.op == ";" and not needCmd then
            i = after
            continue
        elseif not tok.text then
            return nil, "unexpected '" .. tok.op .. "'"
        end
        local cmd = { name = tok.text:lower(), args = {} }
        pipe = pipe or { cond = cond, cmds = {} }
        table.insert(pipe.cmds, cmd)

        local op = nil
        local spec = Commands:Get(cmd.name)
        if spec and spec.raw then
            cmd.raw = line:sub(after):match("^%s*(.-)%s*$")
            i = #line + 1
        else
            while true do
                i = line:find("%S", after)
                if not i then i = #line + 1; break end
                tok, after = readToken(line, i)
                i = after
                if tok.op == ">" or tok.op == ">>" then
                    pipe.append = tok.op == ">>"
                    local at = line:find("%S", after)
                    if at then tok, after = readToken(line, at) end
                    if not at or not tok.text then return nil, "a file name is missing after >" end
                    pipe.file = tok.text
                    i = after
                elseif tok.op then
                    op = tok.op
                    break
                else
                    table.insert(cmd.args, tok)
                end
            end
        end

        needCmd = op == "|" or op == "&&"
        if op ~= "|" then
            table.insert(list, pipe)
            pipe, cond = nil, op or ";"
        end
    end
end

-- Files matching a wildcard in its last part, or the text itself if none
local function expandGlob(text)
    local dir, pattern = text:match("^(.*/)([^/]*)$")
    if not dir then dir, pattern = "", text end
    local folder = VFS:Resolve(dir, CLI:GetCWD())
    if not folder then return { text } end
    pattern = "^" .. pattern:gsub("[%^%$%(%)%%%.%[%]%+%-]", "%%%0"):gsub("%*", ".*"):gsub("%?", ".") .. "$"
    local out = {}
    for _, c in ipairs(VFS:GetChildren(folder)) do
        if not VFS:IsHidden(c) and c.name:match(pattern) then table.insert(out, dir .. c.name) end
    end
    table.sort(out)
    return #out > 0 and out or { text }
end

---------------------------------------------------------------------------
-- Context given to each command
--   args    positional arguments          flags  letters of "-la" -> true
--   words   all the arguments, in order   num    number of "-5"
--   raw     untouched text (raw commands) input  text from the pipe or nil
--   piped   true if the output is not going to the screen

local Ctx = {}
Ctx.__index = Ctx

-- text is a string (may have several lines) or a list of { text, kind }.
-- kind is a theme colour: output, text, prompt, success, error, dim
function Ctx:Out(text, kind)
    if not self.captured then self.sink(text, kind); return end
    if type(text) == "table" then
        local plain = {}
        for _, seg in ipairs(text) do table.insert(plain, seg[1]) end
        text = table.concat(plain)
    end
    table.insert(self.captured, text)
end

-- Messages about the command itself: shown on screen, never piped
function Ctx:Note(text, kind) self.sink(text, kind or "success") end

function Ctx:Err(text)
    self.failed = true
    self.sink(text, "error")
    SoundSystem:Sfx("error")
end

function Ctx:Usage()
    self:Err("Usage: " .. self.spec.usage)
end

-- The command will finish later: call the returned function then
function Ctx:Defer()
    self.deferred = true
    return self.finish
end

-- Node at path, or nil after showing the error
function Ctx:Node(path)
    local node, err = VFS:Resolve(path, CLI:GetCWD())
    if not node then self:Err(err) end
    return node
end

-- Text of the file args[i], or of the pipe if there is no such argument.
-- Returns nil after showing the error.
function Ctx:Text(i)
    local path = self.args[i]
    if not path then
        if self.input then return self.input end
        self:Usage()
        return nil
    end
    local node = self:Node(path)
    if not node then return nil end
    if node.type == BD.NT_FOLDER then self:Err(path .. " is a folder"); return nil end
    return node.data or ""
end

-- Writes the disk to the FlashMemory
function Ctx:Save()
    if not SaveSystem:Save(OSConfig) then
        self:Err("Not saved: " .. tostring(SaveSystem:LastError()))
    end
end

---------------------------------------------------------------------------
-- Execution

local function runCommand(cmd, input, piped, sink, cb)
    local spec = Commands:Get(cmd.name)
    local ctx = setmetatable({
        name = cmd.name, spec = spec, raw = cmd.raw, input = input, piped = piped, sink = sink,
        args = {}, words = {}, flags = {}, captured = piped and {} or nil,
    }, Ctx)
    if not spec then
        local near = Commands:Nearest(cmd.name)
        ctx:Err("Unknown command: " .. cmd.name .. (near and (". Did you mean " .. near .. "?") or ". Type 'help'."))
        cb(false)
        return
    end
    for _, tok in ipairs(cmd.args) do
        local text = tok.text
        if not tok.quoted and text:match("^%-%a+$") then
            for letter in text:sub(2):gmatch(".") do ctx.flags[letter] = true end
            table.insert(ctx.words, text)
        elseif not tok.quoted and text:match("^%-%d+$") then
            ctx.num = tonumber(text:sub(2))
            table.insert(ctx.words, text)
        else
            local values = { text }
            if not tok.quoted and not spec.noglob and text:find("[%*%?]") then values = expandGlob(text) end
            for _, v in ipairs(values) do
                table.insert(ctx.args, v)
                table.insert(ctx.words, v)
            end
        end
    end

    local run, finished, returned = _run, false, false
    local function done()
        cb(not ctx.failed, ctx.captured and table.concat(ctx.captured, "\n"))
    end
    ctx.finish = function()
        if finished or run ~= _run then return end
        finished = true
        if returned then done() end
    end
    local ok, err = pcall(spec.fn, ctx)
    returned = true
    if not ok then
        log("Command " .. cmd.name .. ": " .. tostring(err))
        ctx:Err(cmd.name .. ": internal error: " .. tostring(err))
        finished = true
    elseif not ctx.deferred then
        finished = true
    end
    if finished then done() end
end

local function runPipe(pipe, k, input, sink, cb)
    local last = k == #pipe.cmds
    local piped = not last or pipe.file ~= nil
    runCommand(pipe.cmds[k], input, piped, sink, function(ok, text)
        if not last then
            if ok then runPipe(pipe, k + 1, text or "", sink, cb) else cb(false) end
            return
        end
        if ok and pipe.file then
            local node, err = VFS:Write(pipe.file, CLI:GetCWD(), text or "", pipe.append)
            if node and not SaveSystem:Save(OSConfig) then
                node, err = nil, "not saved: " .. tostring(SaveSystem:LastError())
            end
            if not node then sink(pipe.file .. ": " .. err, "error"); ok = false end
        end
        cb(ok)
    end)
end

local function runList(list, i, prevOk, sink, cb)
    local pipe = list[i]
    if not pipe then cb(prevOk); return end
    if pipe.cond == "&&" and not prevOk then runList(list, i + 1, false, sink, cb); return end
    runPipe(pipe, 1, nil, sink, function(ok) runList(list, i + 1, ok, sink, cb) end)
end

-- Runs several lines in order. cb(ok) at the end.
function Shell:RunLines(lines, sink, cb)
    if _depth >= MAX_DEPTH then
        sink("Too many nested scripts", "error")
        cb(false)
        return
    end
    _depth = _depth + 1
    local function step(i, ok)
        local line = lines[i]
        if not line then
            _depth = _depth - 1
            cb(ok)
            return
        end
        if line:match("^%s*#") then step(i + 1, ok); return end
        local list, err = parse(line)
        if not list then
            sink("Syntax error: " .. err, "error")
            step(i + 1, false)
            return
        end
        runList(list, 1, true, sink, function(res) step(i + 1, res) end)
    end
    step(1, true)
end

-- Runs a line typed by the user
function Shell:Run(line)
    _busy = true
    _depth = 0
    local run = _run
    self:RunLines({ line }, function(text, kind)
        if run == _run then CLI:Out(text, kind) end
    end, function() _busy = false end)
end

function Shell:IsBusy() return _busy end

function Shell:Cancel()
    if not _busy then return false end
    _run = _run + 1
    _busy, _timers = false, {}
    return true
end

-- Calls fn after some seconds, unless the run is cancelled
function Shell:After(seconds, fn)
    table.insert(_timers, { left = seconds, fn = fn })
end

function Shell:Update(dt)
    local due = {}
    for i = #_timers, 1, -1 do
        local t = _timers[i]
        t.left = t.left - dt
        if t.left <= 0 then
            table.remove(_timers, i)
            table.insert(due, t.fn)
        end
    end
    for _, fn in ipairs(due) do fn() end
end

---------------------------------------------------------------------------
-- Tab completion

-- Completes the word that ends at the cursor. Returns the new text before
-- the cursor and the list of candidates.
function Shell:Complete(before)
    local start = 1
    for i = #before, 1, -1 do
        if before:sub(i, i):find("[%s|;>&]") then start = i + 1; break end
    end
    local _, quotes = before:gsub('"', "")
    if quotes % 2 == 1 then start = before:match('.*()"') + 1 end
    local head, word = before:sub(1, start - 1), before:sub(start)
    local quoted = head:sub(-1) == '"'
    local prev = head:gsub('"$', ""):match("(.-)%s*$")
    local options, dir = {}, ""

    if prev == "" or prev:sub(-1):find("[|;&]") then
        for _, name in ipairs(Commands:Names()) do table.insert(options, { name, " " }) end
        for name in pairs(readAliases()) do table.insert(options, { name, " " }) end
    else
        local spec = Commands:Get((prev:match("([^|;&]*)$"):match("^%s*(%S+)") or ""):lower())
        local fixed = spec and spec.options and spec.options()
        for _, name in ipairs(fixed or {}) do table.insert(options, { name, " " }) end
        dir = word:match("^(.*/)") or ""
        local folder = VFS:Resolve(dir, CLI:GetCWD())
        if folder and (not fixed or spec.files) then
            for _, c in ipairs(VFS:GetChildren(folder)) do
                if not VFS:IsHidden(c) then
                    table.insert(options, { dir .. c.name, c.type == BD.NT_FOLDER and "/" or " " })
                end
            end
        end
    end

    local found = {}
    for _, o in ipairs(options) do
        if o[1]:sub(1, #word):lower() == word:lower() then table.insert(found, o) end
    end
    if #found == 0 then return before, {} end
    table.sort(found, function(a, b) return a[1] < b[1] end)

    -- Longest common beginning
    local common = found[1][1]
    for _, o in ipairs(found) do
        while o[1]:sub(1, #common):lower() ~= common:lower() do common = common:sub(1, -2) end
    end
    if common:find(" ") and not quoted then head = head .. '"'; quoted = true end
    if #found == 1 then
        local tail = found[1][2]
        if quoted and tail == " " then tail = '" ' end
        return head .. common .. tail, {}
    end
    local names = {}
    for _, o in ipairs(found) do table.insert(names, o[1]:sub(#dir + 1) .. (o[2] == "/" and "/" or "")) end
    return head .. common, names
end

---------------------------------------------------------------------------

return Shell

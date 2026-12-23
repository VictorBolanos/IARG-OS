-- Tests of IARG-OS. See run.py. Each test starts from a rebooted gadget.

local OLD_SAVE = [[{version=2, config={username="victor", theme=3}, highScores={{score=1200, lines=12, level=2, date="2025-10-01"}},
 vfs={{id=1,name="~",type="folder",pid=0},{id=2,name="notes.txt",type="txt",pid=1,data="hello\nworld"},
 {id=3,name="old.wavy",type="txt",pid=1,data="-- RetroMixer Clip v1.0\ntotalColumns = 8\nbpm = 120\ngrid = {}\ngrid[1] = {}\ngrid[1][1] = {\n  active = true,\n  note = \"C4\",\n  mode = 1,\n  duration = 0.5\n}\ngrid[1][2] = {\n  active = false,\n  note = nil,\n  mode = 1,\n  duration = 0.5\n}\ngrid[2][3] = {\n  active = true,\n  note = \"E4\",\n  mode = 3,\n  duration = 0.5\n}\n"},
 {id=4,name="ai.cfg",type="cfg",pid=1,data="apikey=TESTKEY"}}}]]

local tests = {}
local function test(name, fn) table.insert(tests, { name, fn }) end

local function has(text, what)
    if not text:find(what, 1, true) then error("expected '" .. what .. "' in:\n" .. text, 2) end
end
local function hasNot(text, what)
    if text:find(what, 1, true) then error("unexpected '" .. what .. "' in:\n" .. text, 2) end
end
local function same(a, b)
    if a ~= b then error("expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function run(line, what)
    local s = T.run("clear;" .. line)
    if what then
        for _, w in ipairs(type(what) == "table" and what or { what }) do
            if not s:find(w, 1, true) then error(line .. ": expected '" .. w .. "' in:\n" .. s, 2) end
        end
    end
    hasNot(s, "stopped by an error")
    return s
end
local function app(line, name)
    run(line)
    if activeApp ~= name then error(line .. ": the app did not open:\n" .. T.screen(), 2) end
end

---------------------------------------------------------------------------

test("boot", function()
    T.boot("{}")
    T.tick(BD.BOOT_PROGRESS_END - 6); T.shot("boot")
    T.boot("{}")
    T.tick(BD.BOOT_DONE + 5)
    T.shot("console")
    hasNot(T.screen(), "press any key")
end)

test("old save", function()
    run("ls", { "notes.txt", "old.wavy", "ai.cfg" })
    run("cat notes.txt", { "hello", "world" })
    run("scores tetris", "1200")
    same(OSConfig.username, "victor"); same(OSConfig.theme, 3)
end)

test("files", function()
    run("mkdir docs; cd docs; touch a.txt; ls", "a.txt")
    run("echo one > b.txt; echo two >> b.txt; cat b.txt", { "one", "two" })
    run("cat b.txt | grep two", "two")
    run("cat b.txt | sort -r | head -1", "two")
    run("cp b.txt c.txt; ls *.txt", { "b.txt", "c.txt" })
    run("mv c.txt ..; ls ..", "c.txt")
    run("rename b.txt zz.txt; ls", "zz.txt")
    run("cd ..; rm docs")
    same(VFS:Exists(VFS:Resolve("~/docs", VFS:GetRoot())), true)
    run("rm -r docs; ls"); same(VFS:Resolve("~/docs", VFS:GetRoot()), nil)
    run("tree", "notes.txt"); run("find *.txt", "notes.txt"); run("du", "notes.txt"); run("df", "of")
    run("wc notes.txt", "2"); run("tail -1 notes.txt", "world"); run("mkdir 'a b'; cd 'a b'; pwd", "a b")
    run("nosuch"); has(T.screen(), "nosuch"); run("sl", "ls")
    run("cat nofile"); run("rm nofile"); run("mv nofile x"); run("cd nofile")
    run("false && echo no")
    T.boot(T.flash.content); T.tick(BD.BOOT_DONE + 5)
    run("ls", { "a b", "c.txt" })
end)

test("every command", function()
    for _, n in ipairs(Commands:Names()) do
        if n ~= "reboot" and n ~= "sleep" then
            for _, l in ipairs({ n, "help " .. n, n .. " zzz", n .. " -z 1 2 3" }) do
                if not (n == "format") then
                    run(l)
                    T.tick(3)
                    if activeApp then T.key("Escape") end
                    if activeApp then error(l .. " did not close with Escape: " .. activeApp) end
                    hasNot(T.screen(), "stopped by an error")
                end
            end
        end
    end
    for _, e in ipairs(SoundSystem:EffectNames()) do same(SoundSystem:Sfx(e), true) end
end)

test("shell shots", function()
    run("help"); T.shot("help")
    run("theme 0; fetch"); T.shot("fetch")
    run("fortune | cowsay; cal; date", "2026"); T.shot("cal")
    run("tree; df; settings"); T.shot("settings")
    run("theme"); T.shot("themes")
    run("theme next"); run("keys"); T.shot("keys")
    run("calc 2*(3+4)^2", "= 98"); run("calc sqrt(2)", "1.414"); run("calc 1/0"); run("calc sin(30)", "0.5")
    run("play C4 E4 G4:2 - C5"); has(table.concat(T.sounds, "\n"), "track lead 4")
    run("alias ll=ls -l"); run("ll", "notes.txt"); run("unalias ll")
    run("volume 50; volume", "50"); run("sound off; sound"); run("sound on")
    run("dice 2d6"); run("uptime"); run("history"); run("user ana; user", "ana"); run("ver", "2.0")
end)

-- One screen of each kind in every theme, to look at them
test("themes", function()
    for i = 0, BD.THEME_LAST do
        run("theme " .. i .. "; ls; nosuch; settings"); T.shot("theme-" .. i)
    end
    run("theme light")
    for _, name in ipairs({ "calc", "mixer old", "chess", "mines", "sys", "tetris", "edit notes.txt" }) do
        run(name); T.shot("light-" .. name:match("%a+")); T.key("Escape")
    end
end)

test("completion and history", function()
    T.type("cat not"); T.key("Tab"); T.key("Return"); T.tick(3); has(T.screen(), "world")
    T.key("UpArrow"); T.key("Return"); T.tick(3)
    T.type(string.rep("x", 200)); T.tick(); T.key("Home"); T.key("End"); T.key("Return"); T.tick(2)
    for _ = 1, 60 do T.key("PageUp") end
    for _ = 1, 60 do T.key("PageDown") end
end)

test("scripts", function()
    run("echo echo first > s.sh; echo sleep 1 >> s.sh; echo echo second >> s.sh; clear; sh s.sh", "first")
    T.tick(80); has(T.screen(), "second")
    run("echo sh loop.sh > loop.sh; sh loop.sh"); T.tick(200)
    T.key("C", "ctrl"); T.tick(3)
    run("echo echo hi-auto > autorun.sh; reboot"); T.tick(BD.BOOT_DONE + 10); has(T.screen(), "hi-auto")
end)

test("textpad", function()
    app("edit notes.txt", "TextPad"); has(T.screen(), "hello")
    T.type("Big "); T.key("End", "ctrl"); T.key("Return"); T.type("    more"); T.key("Return"); T.type("x")
    T.shot("textpad")
    T.key("Escape"); T.shot("textpad-exit"); T.type("q"); T.key("Escape")
    T.key("S", "ctrl"); has(T.screen(), "Saved"); T.key("Escape"); same(activeApp, nil)
    run("cat notes.txt", { "Big hello", "    more", "    x" })
    app("edit notes.txt", "TextPad")
    T.key("C", "ctrl"); T.key("V", "ctrl"); T.key("Z", "ctrl"); T.key("X", "ctrl"); T.key("X", "ctrl"); T.key("V", "ctrl")
    T.key("Z", "ctrl"); T.key("Z", "ctrl"); T.key("Z", "ctrl"); has(T.screen(), "Big hello")
    T.key("F", "ctrl"); T.type("WORLD"); T.key("Return"); has(T.screen(), "Line 2/")
    T.key("F3"); T.key("G", "ctrl"); T.type("3"); T.key("Return"); has(T.screen(), "Line 3/")
    T.key("R", "ctrl"); for _ = 1, 9 do T.key("Backspace") end; T.type("new.md"); T.key("Return")
    has(T.screen(), "new.md")
    T.key("Escape"); if activeApp then T.type("n") end; same(activeApp, nil); run("ls", "new.md")
    app("run textpad", "TextPad"); T.type(string.rep("long line ", 14)); T.key("Home"); T.key("End"); T.key("LeftArrow", "ctrl")
    T.key("RightArrow", "ctrl"); T.key("Backspace"); T.key("Delete"); T.key("Tab"); T.key("PageDown"); T.key("PageUp")
    T.key("S", "ctrl"); T.type("t1"); T.key("Return"); has(T.screen(), "Saved"); T.key("Escape")
    run("ls", "t1.txt")
    app("edit big.txt", "TextPad")
    for _ = 1, 30 do T.key("Return") end
    T.key("Backspace"); T.key("Escape"); T.type("n"); same(activeApp, nil)
end)

test("ai", function()
    app("run ai", "AIChat")
    T.type("hello there"); T.key("Return"); T.tick(5); has(T.screen(), "thinking")
    local r = T.requests[#T.requests]
    has(r.body, "hello there"); assert(Json:Decode(r.body), "bad JSON")
    T.answer('{"choices":[{"message":{"role":"assistant","content":"Hola, \\u00bfqu\\u00e9 tal?\\nLine **two**"}}]}')
    T.tick(2); has(T.screen(), "Line two"); T.shot("ai")
    T.type("again"); T.key("Return"); T.answer('{"error":{"message":"rate limit"}}', 429); T.tick(2)
    has(T.screen(), "again")
    T.key("Return"); T.tick(60 * 45); has(T.screen(), "no answer")
    T.key("C", "ctrl"); T.type(string.rep("word ", 60)); T.tick(2); T.shot("ai-long"); T.key("C", "ctrl")
    T.key("PageUp"); T.key("PageDown"); T.key("S", "ctrl"); T.tick(); has(T.screen(), "chat1.txt")
    T.key("Escape"); same(activeApp, nil)
    hasNot(run("ls"), "__aichat")
    T.boot(T.flash.content); T.tick(BD.BOOT_DONE + 5)
    app("run ai", "AIChat"); has(T.screen(), "Line two"); T.key("L", "ctrl"); T.tick(); hasNot(T.screen(), "Line two")
    T.key("Escape")
    run("ask how do I list files"); T.answer('{"choices":[{"message":{"content":"Use: ls"}}]}'); T.tick(5)
    has(T.screen(), "ls"); T.shot("ask")
    run("weather Madrid"); T.answer("not json"); T.tick(5); T.shot("weather-bad")
    run("wget http://x.y/z f.txt"); T.answer("downloaded"); T.tick(5); run("cat f.txt", "downloaded")
end)

test("calculator", function()
    app("run calc", "Calculator"); T.type("2+3*4"); T.key("Return"); has(T.screen(), "= 14")
    T.type("*2"); T.key("Return"); has(T.screen(), "= 28")
    T.type("2+"); T.key("Return"); T.key("UpArrow"); T.key("DownArrow")
    for x = 0, BD.SW - 1, 11 do for y = BD.CONTENT_Y, BD.SH - 1, 13 do T.click(x, y) end end
    T.shot("calc"); T.key("Escape"); same(activeApp, nil)
end)

test("sysinfo", function()
    app("sys", "SysInfo"); T.tick(600); has(T.screen(), "37%"); T.shot("sys1")
    T.key("Tab"); has(T.screen(), "FlashMemory"); T.shot("sys2"); T.key("Escape")
end)

test("mixer", function()
    app("mixer old", "RetroMixer"); has(T.screen(), "Opened old.wavy"); has(T.screen(), "BPM 30"); has(T.screen(), "Len 3")
    T.sounds = {}
    T.key("Space"); T.tick(190); has(table.concat(T.sounds, "|"), "play C4.wav 1"); has(table.concat(T.sounds, "|"), "play E4.wav 2")
    T.key("Space")
    T.key("L", "ctrl"); T.type("qwe"); T.key("RightArrow"); T.type("3a"); T.key("Tab"); T.key("DownArrow"); T.key("Tab"); T.type("dm")
    for _ = 1, 20 do T.key("RightArrow") end
    T.type("p"); T.key("D", "ctrl"); T.key("D", "ctrl"); T.key("D", "ctrl")
    for _ = 1, 40 do T.key("RightArrow") end
    for _ = 1, 70 do T.key("LeftArrow", "ctrl") end
    for _ = 1, 20 do T.key("RightArrow", "ctrl") end
    T.key("PageUp"); T.key("Space"); T.tick(200); T.shot("mixer")
    T.key("S", "ctrl"); T.type("song"); T.key("Return"); T.tick(); has(T.screen(), "Saved")
    T.click(60, 40); T.click(60, 40, "MouseRight"); T.click(10, 40)
    for x = 0, BD.SW - 1, 17 do for y = BD.CONTENT_Y, BD.SH - 1, 11 do T.click(x, y) end end
    T.key("O", "ctrl"); T.type("nope"); T.key("Return"); T.tick(); has(T.screen(), "no such clip"); T.key("Escape")
    T.key("Escape"); same(activeApp, nil)
    run("cat song.wavy", { "wavy 2", "length 21" })
    app("mixer song", "RetroMixer"); has(T.screen(), "Len 21"); has(T.screen(), "BPM 125"); T.key("Escape")
end)

test("tetris", function()
    app("tetris", "Tetris"); T.shot("tetris")
    local keys = { "LeftArrow", "RightArrow", "UpArrow", "DownArrow", "Space", "C", "Z", "P", "P" }
    for _ = 1, 900 do T.key(keys[math.random(#keys)]) end
    T.tick(5); T.shot("tetris-over"); T.key("Return")
    T.key("Space"); T.key("Escape"); if activeApp then error("open") end
    run("scores"); assert(#SaveSystem:GetScores("tetris") >= 2)
end)

test("snake", function()
    app("snake", "Snake"); T.tick(); T.key("UpArrow"); T.tick(30); T.key("P"); T.tick(5); T.shot("snake-pause"); T.key("P")
    local keys = { "LeftArrow", "UpArrow", "RightArrow", "DownArrow" }
    for i = 1, 400 do T.key(keys[math.random(4)]); T.tick(4); if i % 50 == 0 then T.key("Return") end end
    T.tick(3000); has(T.screen(), "GAME OVER"); T.shot("snake"); T.key("Return"); T.key("Escape")
end)

test("mines", function()
    app("mines", "Mines"); T.key("Alpha3"); T.key("Space"); T.key("RightArrow"); T.key("F"); T.shot("mines")
    for _, l in ipairs({ "Alpha1", "Alpha2", "Alpha3" }) do
        T.key(l)
        for _ = 1, 150 do T.click(math.random(0, 335), math.random(12, 159), math.random() < 0.2 and "MouseRight" or "MouseLeft") end
    end
    T.key("Escape"); same(activeApp, nil)
end)

test("saver", function()
    for _, s in ipairs({ "matrix", "stars", "pipes" }) do
        app("saver " .. s, "Screensaver"); T.tick(500); T.shot("saver-" .. s); T.key("A"); same(activeApp, nil)
    end
    T.dt = 1; T.tick(310); T.dt = 1 / 60; same(activeApp, "Screensaver"); T.click(5, 5); same(activeApp, nil)
end)

test("held keys", function()
    T.send("A", true); T.tick(60); T.send("A", false); T.tick(); has(T.screen(), "aaaa")
end)

test("full disk", function()
    T.flash.Size = 1500
    run("touch a.txt"); app("edit a.txt", "TextPad"); T.type(string.rep("a", 900)); T.key("S", "ctrl")
    has(T.screen(), "Not saved"); T.key("Escape"); same(activeApp, "TextPad"); T.type("n"); same(activeApp, nil)
    T.flash.Size = 32768
end)

local function square(name)     -- "e2" -> click on it
    T.click(112 + (name:byte(1) - 97) * 16 + 8, 16 + (8 - tonumber(name:sub(2))) * 16 + 8)
end
local longest = 0       -- longest wait for the computer, in seconds
local function ready()
    local start = T.time
    for _ = 1, 1500 do
        if not T.screen():find("Thinking") then longest = math.max(longest, T.time - start); return end
        T.tick(4)
    end
    error("too slow")
end

test("chess", function()
    app("chess", "Chess"); T.shot("chess")
    for level = 1, 3 do
        T.key("Alpha" .. level); square("e2"); if level == 1 then T.shot("chess-pick") end
        square("e4"); has(T.screen(), "e2e4"); has(T.screen(), "Thinking")
        local t = T.time; ready(); print("  level " .. level .. ": " .. string.format("%.1f s", T.time - t))
        has(T.screen(), "Your turn")
    end
    T.key("U"); T.tick(); hasNot(T.screen(), "e2e4")
end)

-- Random player: must reach the end of a game without errors. Clicks one of
-- the squares marked as targets if there are any, or else any square.
local function chessGame(level)
    app("chess", "Chess")
    T.key("Alpha" .. level)
    for _ = 1, 9000 do
        if T.screen():find("Enter to continue") then
            print(string.format("  longest wait at level %d: %.1f s", level, longest))
            T.shot("chess-over"); T.key("Return"); T.tick(); has(T.screen(), "Your turn")
            T.key("Escape"); same(activeApp, nil)
            return
        end
        local spots = {}
        for _, op in ipairs(T.frame) do
            local x, y = op:match("^%a+ (%d+) (%d+) %d+ %d+ 120 230 130 255$")
            if x then table.insert(spots, { tonumber(x), tonumber(y) }) end
        end
        local s = spots[math.random(math.max(1, #spots))] or { math.random(112, 239), math.random(16, 143) }
        T.click(s[1], s[2])
        if T.screen():find("Promote") then T.shot("chess-promote"); T.key("Q") end
        ready()
    end
    error("the game did not end:\n" .. T.screen())
end
test("chess game easy", function() chessGame(1) end)
test("chess game medium", function() chessGame(2) end)
test("chess game hard", function() chessGame(3) end)

---------------------------------------------------------------------------

for _, t in ipairs(tests) do
    if t[1] == ONLY then
        T.logs, T.sounds, T.requests = {}, {}, {}
        local ok, err = xpcall(function()
            T.boot(OLD_SAVE)
            T.tick(BD.BOOT_DONE + 5)
            t[2]()
            if #T.logs > 0 then error("log: " .. table.concat(T.logs, "\n")) end
        end, function(e) return (tostring(e) .. "\n" .. debug.traceback():gsub("[^\n]*gadget%.luau", "  tests")) end)
        print((ok and "ok    " or "FAIL  ") .. t[1])
        if not ok then print(err) end
    end
end
print(string.format("@@TICK %.1f", (T.slowest or 0) * 1000))

# GRAPH - mapa compacto de IARG-OS (generado por tools/build_graph.py; no editar a mano)

Lee esto al empezar en vez de abrir archivos enteros. Para el codigo de una funcion:
`python -I tools/build_graph.py show VFS:Move cmd:ls`. Lista completa con lineas: `FUNCTIONS.md` (con grep).

## Archivos

| Archivo | Lineas | Func. | Que es | Usa |
|---|---|---|---|---|
| `IARG-OS.lua` | 398 | 31 | Main script. Link to CPU0. | BD, CLI, Net, SaveSystem, Shell, SoundSystem, Topbar, Utils, VFS |
| `Scripts/Apps/AIChat.lua` | 256 | 17 | AI chat (run ai) | AIClient, BD, Net, SaveSystem, Utils, VFS |
| `Scripts/Apps/Calculator.lua` | 164 | 10 | Scientific calculator (run calc) | BD, Expr, SoundSystem, Utils |
| `Scripts/Apps/RetroMixer.lua` | 431 | 41 | "RetroWave 3000", an 8 channel sequencer (run mixer [clip]) | BD, CLI, SaveSystem, SoundSystem, Utils, VFS |
| `Scripts/Apps/Screensaver.lua` | 156 | 15 | Screensavers (saver [matrix|stars|pipes]) | BD, Utils |
| `Scripts/Apps/SysInfo.lua` | 181 | 16 | System monitor (sys) | BD, Net, SaveSystem, SoundSystem, Utils, VFS |
| `Scripts/Apps/TextPad.lua` | 426 | 48 | Text editor | BD, SaveSystem, Utils, VFS |
| `Scripts/Core/AIClient.lua` | 87 | 4 | Client for any OpenAI-compatible chat API | Json, Net, Utils, VFS |
| `Scripts/Core/Expr.lua` | 150 | 17 | Math expression evaluator (calculator app and "calc" command) |  |
| `Scripts/Core/Json.lua` | 117 | 7 | Minimal JSON encoder/decoder for the network features |  |
| `Scripts/Core/Net.lua` | 97 | 10 | HTTP requests over Wifi0 with callbacks and a timeout | Utils |
| `Scripts/Core/SaveSystem.lua` | 130 | 10 | FlashMemory persistence | BD, VFS |
| `Scripts/Core/SoundSystem.lua` | 166 | 14 | Audio system for IARG-OS |  |
| `Scripts/Core/Utils.lua` | 338 | 16 | Shared utilities for IARG-OS | BD |
| `Scripts/Core/VFS.lua` | 286 | 27 | Virtual File System | BD |
| `Scripts/Data/BD.lua` | 172 | 1 | Global constants for IARG-OS (CLI mode) |  |
| `Scripts/Games/Chess.lua` | 660 | 36 | Chess against the computer (game chess) | BD, SoundSystem, Utils |
| `Scripts/Games/Mines.lua` | 207 | 13 | Minesweeper (game mines) | BD, SaveSystem, SoundSystem, Utils |
| `Scripts/Games/Snake.lua` | 174 | 12 | Snake (game snake) | BD, SaveSystem, SoundSystem, Utils |
| `Scripts/Games/Tetris.lua` | 463 | 25 | Classic Tetris for IARG-OS | BD, SaveSystem, SoundSystem, Utils |
| `Scripts/Shell/CLI.lua` | 211 | 19 | Console: output buffer, input line, history and keys | BD, Shell, SoundSystem, Utils, VFS |
| `Scripts/Shell/Commands.lua` | 949 | 82 | Every command of the CLI | AIClient, BD, CLI, Expr, Json, Net, SaveSystem, Shell, SoundSystem, Topbar, Utils, VFS |
| `Scripts/Shell/Shell.lua` | 425 | 27 | Command line interpreter | BD, CLI, Commands, SaveSystem, SoundSystem, VFS |
| `Scripts/Shell/Topbar.lua` | 85 | 5 | Top bar with logo, title, status icons and real-time clock | BD, Net, SaveSystem, SoundSystem, Utils |

## Orden de carga

BD > Utils > Json > Expr > VFS > SaveSystem > SoundSystem > Net > AIClient > Topbar > Shell > Commands > CLI > TextPad > AIChat > Calculator > SysInfo > RetroMixer > Screensaver > Tetris > Chess > Snake > Mines

## update()

drawBoot > openConsole > repeatKey > guard > Shell:IsBusy > tonumber > launchApp > activeModule > video:RenderOnScreen > video:Clear > Topbar:Draw > VFS:DisplayPath > CLI:GetCWD

`eventChannel1` :323-345 -> Utils:SetAltGr, openConsole, pressKey

`eventChannel2` :350-353 -> guard

`eventChannel3` :358-365 -> activeModule, guard

## Apps (tabla APPS de IARG-OS.lua)

TextPad, AIChat, Calculator, SysInfo, RetroMixer, Screensaver, Tetris, Chess, Snake, Mines

## Comandos del CLI (`show cmd:nombre`)

- **system**: help :105, clear :516, theme :518, volume :546, sound :558, user :582, keys :590, alias :613, unalias :629, history :638, sh :643, sleep :655, date :665, cal :678, uptime :700, fetch :705, saver :727, settings :739, ver :752, reboot :756, format :760
- **files**: ls :134, cd :185, pwd :199, tree :203, mkdir :215, touch :226, rm :237, cp :285, mv :295, rename :299, find :311, du :326, df :338
- **text**: cat :353, head :366, tail :373, grep :380, sort :399, wc :415, echo :422, edit :426
- **apps**: run :477, game :481, sys :492, calc :494, scores :501
- **net**: ask :782, do :807, weather :830, wget :864
- **fun**: fortune :912, cowsay :916, dice :926, play :938

## Claves de OSConfig (se guardan en la flash)

- `aliases`: Shell.lua
- `city`: Commands.lua
- `keymap`: Commands.lua, IARG-OS.lua
- `saver`: Commands.lua, IARG-OS.lua, Screensaver.lua
- `sfx`: Commands.lua, IARG-OS.lua
- `theme`: Commands.lua, IARG-OS.lua
- `username`: Commands.lua
- `volume`: Commands.lua, IARG-OS.lua

## Funciones que nadie llama

Ninguna.

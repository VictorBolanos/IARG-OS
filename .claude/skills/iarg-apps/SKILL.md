---
name: iarg-apps
description: How IARG-OS apps and CLI commands work - app contract (Init/HandleKey/HandleMouse/Update/Draw/OnClose/KeyRepeat), registering a new app in the APPS table of IARG-OS.lua, adding a command with Commands:Add and its ctx (args, flags, pipes, Defer, Save), the Shell interpreter, screen layout constants, text drawing with the custom font, themes, keyboard layouts and text fields, and the controls of every existing app. Use when adding or changing an app, a game, a CLI command, a screen layout or the topbar.
---

# Apps y comandos de IARG-OS

Antes de leer archivos: `docs/graph/GRAPH.md` y `python -I tools/build_graph.py show Modulo:Funcion cmd:nombre`.

## Contrato de una app
Cada app es un módulo global con su estado en `local` de archivo:

```lua
MyApp = { KeyRepeat = { LeftArrow = true, RightArrow = true } }   -- o "all", o nada
local _video, _font, _theme, _onClose

function MyApp:Init(video, font, theme, onClose)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    -- reinicia TODO el estado: Init se llama cada vez que se abre la app
end
function MyApp:HandleKey(name, shift, ctrl)
    if name == "Escape" then _onClose() end
end
function MyApp:HandleMouse(button, x, y, down) end   -- opcional
function MyApp:Update() end                           -- una vez por tick
function MyApp:Draw()                                 -- solo el área de contenido
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(BD.SW - 1, BD.SH - 1), _theme.bg)
end
function MyApp:OnClose() end                          -- opcional: parar sonido, cancelar red, guardar récord

return MyApp
```

- **No pintes la barra superior** (y < `BD.CONTENT_Y`): la pinta `Topbar`.
- **Salir:** `Escape` llama a `_onClose()`. Con cambios sin guardar, pide confirmación (`Utils:DrawDialog`), como TextPad.
- `KeyRepeat`: teclas que se repiten al mantenerlas (tabla de nombres, o `"all"` en apps de texto). Sin él, repiten flechas, Backspace, Delete y RePág/AvPág. El motor no repite teclas; lo hace `IARG-OS.lua`.
- Un error en cualquier método no para el gadget: `guard` cierra la app y lo enseña en el CLI.
- El tiempo real sale de `gdt.CPU0.DeltaTime`, no de contar ticks.

## Registrar una app nueva
1. Crea `Scripts/Apps/MyApp.lua` (o `Scripts/Games/`) y añade su `require` en `IARG-OS.lua`. El nombre del archivo no puede repetir otro del gadget.
2. `IARG-OS.lua`, tabla `APPS`: `MyApp = { title = "My App", get = function() return MyApp end }`. Si `Init` recibe algo más, añade `init = function(m, t, data, close) m:Init(video, font, t, close, data) end`. `quiet = true` quita el aviso `… closed.`.
3. `Scripts/Shell/Commands.lua`, lista `APPS`: `{ "myapp", "MyApp", "descripción" }`; con eso ya vale `run myapp`. Para un comando propio, `Commands:Add("myapp", "apps", …, function(ctx) CLI:Launch("MyApp", ctx.args[1]) end)`.
4. Una prueba en `tools/test/tests.lua`, `python tools/test/run.py` y `python -I tools/build_graph.py`.

## Añadir un comando
En `Scripts/Shell/Commands.lua`. `help`, Tab y las sugerencias de comandos mal escritos salen solos.

```lua
Commands:Add("upper", "text", "upper <file>", "Print a file in capitals", function(ctx)
    local text = ctx:Text(1)          -- el archivo o lo que llega por la tubería
    if not text then return end        -- ctx:Text ya ha enseñado el error
    ctx:Out(text:upper())
end, { files = true })
```

- **Grupos:** `files`, `text`, `apps`, `system`, `net`, `fun`.
- **`extra`:** `raw` (recibe el resto de la línea sin interpretar en `ctx.raw`), `noglob` (no expande `*`), `options` (función con las palabras para Tab), `files` (Tab completa rutas), `hidden`.

| `ctx` | Qué es |
|---|---|
| `args`, `flags`, `num` | Argumentos sin opciones; `-la` → `flags.l` y `flags.a`; `-5` → `num = 5`. |
| `words`, `raw` | Todas las palabras; el texto tal cual tras el comando. |
| `input`, `piped` | Texto que llega por `|`; `true` si la salida va a otro comando o a un archivo. |
| `Out(text, kind)` | Salida (va a la tubería o al archivo si los hay). `kind`: `success`, `error`, `dim`, `output`, `text`, `prompt`. |
| `Note(text, kind)` | Siempre a la pantalla, nunca a la tubería. |
| `Err(text)`, `Usage()` | Error (marca el comando como fallido, para `&&`); error con el modo de uso. |
| `Node(path)`, `Text(i)` | Nodo del VFS o `nil` con el error ya enseñado; texto del argumento `i` o de la tubería. |
| `Save()` | Guarda en la Flash y avisa si no cabe. Tras cualquier cambio en archivos o en `OSConfig`. |
| `Defer()` | Para comandos que terminan más tarde (red, espera): devuelve `done`, que hay que llamar **siempre**, también si hay error. |

El intérprete (`Shell.lua`) entiende comillas, `|`, `>`, `>>`, `;`, `&&`, `*` y `?`, alias, scripts (`sh archivo`) y `~/autorun.sh`, que se ejecuta al arrancar.

## Pantalla y texto
| Constante | Valor | Qué |
|---|---|---|
| `BD.SW` × `BD.SH` | 336 × 160 | Pantalla. |
| `BD.CONTENT_Y` / `CONTENT_H` | 12 / 148 | Área de las apps. |
| `BD.CHAR_W` × `CHAR_H` | 4 × 7 | Avance de la fuente: 21 líneas en el contenido. |
| `BD.CLI_CHARS` | 83 | Caracteres por línea. |

- `Utils:DrawText(video, font, x, y, txt, col, plain)` y `Utils:DrawCentered(video, font, x, w, y, txt, col, plain)`. `plain = true` usa la fuente sin borde: para texto oscuro sobre un fondo vivo. El tema claro la usa siempre.
- `Utils:WrapText(txt, maxChars)` devuelve líneas. `Utils:Columns(items, ancho)` reparte una lista en columnas. `Utils:DrawDialog(video, font, theme, título, líneas, color)` pinta un cuadro centrado.
- **Caracteres:** ASCII 32–126 más `ñ Ñ ¿ ¡` en los bytes 127–130. El texto de fuera (red, IA) pasa por `Utils:FixEncoding(s)`; el que sale, por `Utils:ToUTF8(s)`. Tras `FixEncoding`, un byte = un carácter.
- El texto que se sale de la pantalla hace fallar las pruebas: recórtalo o envuélvelo.

## Teclado y campos de texto
- `Utils:InputToChar(name, shift)` devuelve el carácter según la distribución (`keys mix|es|us`). AltGr lo sigue `Utils:SetAltGr`. Las tablas están en `LAYOUTS`; no dupliques tablas de teclas.
- Campo de una línea: `field = { text = "", cursor = 0 }`, `Utils:EditField(field, name, shift, ctrl, maxLen)` en `HandleKey` y `Utils:FieldView(field, ancho)` al pintar.
- Nombres de teclas: skill `rg-luau`.

## Temas
`BD.THEMES[0..BD.THEME_LAST]` (12), con `bg`, `text`, `prompt`, `output`, `error`, `success`, `dim`, `topbar`, `tbtext`, `tbclock`, `cursor`. Para uno nuevo, añade la entrada RGB en `BD.THEME_DATA` con **todas** las claves (y `light = true` si el fondo es claro) y sube `THEME_LAST`. El tema llega a la app en `Init`.

## Controles de cada app
| App | Lanzar | Controles |
|---|---|---|
| CLI | — | Tab completa, ↑/↓ historial, Ctrl+↑/↓ o RePág/AvPág scroll, Ctrl+←/→ palabra, Ctrl+C cancela, Ctrl+U borra hasta el inicio, Ctrl+L limpia. |
| TextPad | `edit [archivo]` | Ctrl+S guardar, Ctrl+Shift+S guardar como, Ctrl+R renombrar, Ctrl+F buscar, F3 siguiente, Ctrl+G ir a línea, Ctrl+Z deshacer, Ctrl+C/X/V líneas, Esc. |
| AIChat | `run ai` | Enter envía, ↑ repite el último mensaje, Ctrl+L chat nuevo, Ctrl+C deja de esperar, Ctrl+S guarda el chat, RePág/AvPág scroll, Esc. |
| Calculator | `run calc` | Escribir y Enter, o los botones con el ratón; ↑/↓ anteriores, Ctrl+L limpia, Esc. |
| SysInfo | `sys` | Tab o flechas cambian de página, Esc. |
| RetroMixer | `mixer [clip]` | Flechas, Q–P A–L Z–C notas, Supr borra, 1–5 modo, Espacio reproduce, RePág/AvPág tempo, Tab instrumento, M silencia, Ctrl+←/→ longitud, Ctrl+D duplica, Ctrl+L limpia, Ctrl+S/O guardar/abrir. |
| Screensaver | `saver [matrix\|stars\|pipes]` | Cualquier tecla sale. Solo, tras `OSConfig.saver` minutos en el CLI. |
| Tetris | `tetris` | ←/→, ↑ o Z girar, ↓ bajar, Espacio soltar, C guardar pieza, P pausa, Enter otra partida, Esc. |
| Chess | `chess` | Ratón, o flechas y Enter; 1–3 nivel, N nueva, U deshacer, Esc (la partida se conserva). |
| Snake | `snake` | Flechas o WASD, P pausa, Enter otra partida, Esc. |
| Mines | `mines` | Ratón (izq. abre, der. bandera), o flechas, Espacio/Enter y F; 1–3 nivel, Esc. |

La cabecera de cada archivo lleva sus controles: actualízala si los cambias.

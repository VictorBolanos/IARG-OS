---
name: iarg-apps
description: How IARG-OS apps and CLI commands work - app contract (Init/HandleKey/HandleMouse/Update/Draw/onClose), registering a new app in the APPS table of IARG-OS.lua plus its CLI command, screen layout constants, text drawing with the custom font, themes, keyboard-to-char input, and the controls of every existing app (CLI, TextPad, AIChat, Calculator, Tetris, Chess, SysInfo, RetroMixer). Use when adding or changing an app, a CLI command, a screen layout or the topbar.
---

# Apps y comandos de IARG-OS

## Contrato de una app
Cada app es un módulo global con su estado en `local` de archivo:

```lua
MyApp = {}
local _video, _font, _theme, _onClose

function MyApp:Init(video, font, theme, onClose)   -- puede recibir más (wifi, fileNode, cwd…)
    _video, _font, _theme, _onClose = video, font, theme, onClose
    -- reinicia TODO el estado: Init se llama cada vez que se abre la app
end
function MyApp:HandleKey(name, shift, ctrl)
    if name == "Escape" then if _onClose then _onClose() end; return end
end
function MyApp:HandleMouse(button, x, y, down) end  -- solo si usa ratón
function MyApp:Update() end                          -- lógica, una vez por tick
function MyApp:Draw()                                -- pinta SOLO el área de contenido
    _video:FillRect(vec2(0, BD.CONTENT_Y), vec2(_video.Width-1, _video.Height-1), _theme.bg)
end

return MyApp
```

- **No pintes la barra superior** (y < `BD.CONTENT_Y`): la pinta `Topbar` antes que tu `Draw`.
- **Salir:** `Escape` llama a `onClose`. Si hay cambios sin guardar, pide confirmación como TextPad y Chess.
- El tema llega en `Init`. Si el usuario cambia de tema con la app abierta, no se entera (solo CLI y Topbar tienen `SetTheme`).

## Registrar una app nueva (3 sitios)
`IARG-OS.lua` despacha teclado, ratón, `Update` y `Draw` con un registro, sin ramas por app.
1. Crea `Scripts/Apps/MyApp.lua` (o `Scripts/Games/`) y, en `IARG-OS.lua`, `MyApp = require("/Scripts/Apps/MyApp.lua")` junto al resto. El nombre del archivo no puede repetir otro del gadget.
2. `IARG-OS.lua`: una entrada en `APPS` (`MyApp = { key = "myapp", title = "MyApp" }`) y otra en `APP_MODULES` (`myapp = function() return MyApp end`). Si su `Init` no es `Init(video, font, theme, onClose)`, añade `init = function(m, t, data, close) m:Init(...) end`. `launchApp` llama a `Init` dentro de `pcall`; el `onClose` genérico pone `activeApp = nil` y escribe `MyApp closed.`.
3. `CLI.lua`: el comando que la lanza (`run myapp`, `game myapp`…) con `_onLaunch("MyApp", data)`, más su línea en `help` y en los mensajes de uso.

`HandleKey(name, shift, ctrl)` recibe `_shiftHeld`/`_ctrlHeld`. `HandleMouse` solo se llama si el módulo lo define. `eventChannel2` (Wifi) va siempre a `AIChat:HandleWifiEvent`: otra app con red necesita su rama ahí.

## Comandos del CLI
Viven en `CLI:_execute(cmdStr)`, una cadena de `elseif cmd == "..."`. `parts` son las palabras; `arg1`, `arg2` las dos primeras tras el comando (los nombres con espacios no funcionan: `findFileWithSpaces` prueba también con `_`).
- Escribe con `self:_out(texto, color)`; usa los colores del tema: `_theme.success`, `.error`, `.dim`, `.output`, `.text`, `.prompt`.
- Si el comando cambia archivos, termina con `SaveSystem:Save(OSConfig)`.
- Añade la línea en `help` (alineada a la columna 21) y en la cabecera de `CLI.lua`.
- Comandos actuales: `ls` (oculta los nodos `__*`), `cd <n>|..|~|/`, `mkdir`, `touch` (`.cfg` → tipo cfg), `rm` (carpetas solo vacías), `rename`, `mv <src> <dst>` (rutas con `..`, `~` y `/`; destino carpeta o nombre nuevo), `cat` (40 líneas como mucho), `run textpad|ai|calc|mixer`, `game tetris|chess`, `sys`, `theme <0-9>`, `sound <boot|error|success|stop>`, `help`, `clear`/`cls`.
- Teclas del CLI: ↑/↓ historial (50), Ctrl+↑/↓ scroll (mantenido = continuo), ←/→/Home/End, Ctrl+L limpia.

## Pantalla y layout
| Constante | Valor | Qué |
|---|---|---|
| `BD.SW` × `BD.SH` | 336 × 160 | Pantalla (`video.Width`/`Height`). |
| `BD.TOPBAR_H` | 12 | Barra superior. |
| `BD.CONTENT_Y` / `CONTENT_H` | 12 / 148 | Área de las apps. |
| `BD.CHAR_W` × `CHAR_H` | 4 × 7 | Avance de la fuente: **84 caracteres** por línea a todo lo ancho y unas 21 líneas en el contenido. |
| `BD.CLI_CHARS` | 82 | Ancho del CLI. |
| `BD.CURSOR_BLINK` | 30 | Ticks del parpadeo del cursor. |

Patrón de prompt abajo (CLI y AIChat): `promptY = Height - CHAR_H - 2`, línea separadora en `promptY - 2`, cursor como línea vertical de `CHAR_H` px en `x + cursor * CHAR_W`.

## Texto
- **Cada app tiene su `tp(x, y, txt, col)` local** que pinta carácter a carácter con `Utils:GetSpriteCoords(ch)` sobre `fontPrincipal.png`. Copia ese patrón (o usa `Utils:DrawText`, que tiene mal el `¡`; ver CLAUDE.md).
- **Ancho de columna:** `floor(anchoPx / 4)` caracteres. Envoltura: `Utils:WrapText(txt, maxChars)` devuelve una lista de líneas y corta palabras más largas que la línea.
- **Caracteres especiales:** la fuente solo tiene ASCII 32–126 más `ñ Ñ ¿ ¡` en los bytes 127–130. El texto UTF-8 que venga de fuera (la IA, lo que teclea el usuario) pasa por `Utils:FixEncoding(s)` antes de pintarse: convierte ñ/Ñ/¿/¡ a esos bytes y quita las tildes. `#txt` cuenta bytes: tras `FixEncoding`, un byte = un carácter.
- Centrar: `x = floor((ancho - #txt * BD.CHAR_W) / 2)`. Alinear a la derecha: `x = borde - #txt * BD.CHAR_W`.

## Entrada de texto
`Utils:InputToChar(name, shift)` devuelve el carácter o `nil`. Con Shift, además de las mayúsculas, hay atajos: `[`→á, `;`→é, `'`→í, `,`→ó, `.`→ú (con sus mayúsculas en `{ : " < >`), `?`→¿, `!`→¡, y `` ` ``→ñ (Shift: Ñ). Ojo: varias combinaciones con Shift (`Shift+,`, `Shift+.`, `Shift+'`, `Shift+[`) devuelven la tilde antes que el símbolo de la tabla de abajo, así que `:`, `;`, `@` y `[` con Shift no salen. Si tocas esto, revisa que las teclas no se pisen.

## Temas
`BD.THEMES[0..9]` (Default, Light, Matrix Green, Matrix Red, Monokai, Deep Ocean, Xenospace, Hacker Gold, Caleido, Void), cada uno con `bg`, `text`, `prompt`, `output`, `error`, `success`, `dim`, `topbar`, `tbtext`, `tbclock`, `cursor`. El tema activo es `BD.THEMES[OSConfig.theme]`. Para un tema nuevo: añade la entrada RGB en `BD.THEME_DATA` con **todas** las claves, sube el `0-9` de `theme` y su mensaje de error en `CLI.lua`. Calculator, Chess y RetroMixer usan `getThemeColor(nombre)` con colores de respaldo.

## Controles de cada app
| App | Lanzar | Controles |
|---|---|---|
| TextPad | `run textpad [archivo]` | Edición normal, Ctrl+S guardar (sin archivo, pide nombre), Ctrl+Shift+S guardar como (`.txt`), Ctrl+Tab renombrar, Esc salir (pide confirmación si hay cambios). |
| AIChat | `run ai` | Enter envía, Ctrl+L borra el chat, Ctrl+↑/↓ scroll, Esc sale. |
| Calculator | `run calc` | Flechas mueven por la rejilla, Enter pulsa, teclado numérico directo, Ctrl+C borra, Esc sale. |
| Tetris | `game tetris` | ←/→ mover, ↑ girar, ↓ bajar, Space caída, P pausa, Esc sale. Récords en la Flash. |
| Chess | `game chess` | Ratón para seleccionar y mover, 1–3 dificultad, N nueva partida, Esc sale. Juegas con blancas; la IA mueve las negras en `Update`. |
| SysInfo | `sys` | Tab cambia de vista (sistema/red), R refresca, Esc sale. |
| RetroMixer | `run mixer [clip]` | Rejilla de 8 canales: ↑/↓ canal, ←/→ paso, Enter activa la celda, Delete la borra; teclas Q–P notas, 1–9 presets, Ctrl+I ayuda (5 páginas). Guarda clips `.wavy` en la raíz del VFS. |

Lee la cabecera y `HandleKey` de la app antes de cambiarla: esta tabla es un resumen.

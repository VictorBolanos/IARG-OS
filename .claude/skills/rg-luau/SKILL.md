---
name: rg-luau
description: Retro Gadgets Luau API reference and engine gotchas for the IARG-OS gadget (CPU update loop, event channels, KeyboardChip, Mouse, Wifi HTTP, VideoChip drawing, ROM sprite sheets and audio samples, FlashMemory, AudioChip, RealityChip, types, local forward declarations). Use before writing or reviewing any Lua code in this project.
---

# Retro Gadgets Luau: referencia para IARG-OS

## Estructura del programa
- **Script raíz:** `IARG-OS.lua`, en el `CPU0`. Su cuerpo se ejecuta **una vez**; después el motor llama a `update()` cada tick.
- **Módulos del gadget:** `gdt.<Modulo><N>` (`gdt.VideoChip0`, `gdt.Wifi0`…). El `RealityChip` se usa como `gdt.RealityChip`, sin número. Para un módulo opcional, `pcall(function() x = gdt.Mouse0 end)`, como ya hace el código: acceder a uno que no existe da error.
- **Eventos:** funciones globales `eventChannel<N>(sender, event)`. El canal se asigna en el módulo. Aquí: 1 = teclado, 2 = Wifi, 3 = ratón. El CPU procesa **como mucho un evento por canal y tick**, antes de `update()`: si el usuario teclea muy rápido, las teclas llegan en ticks seguidos.
- **`sleep(s)` bloquea todo el CPU.** No lo uses. Para esperar, cuenta ticks o usa `gdt.CPU0.DeltaTime`.
- **Tiempo:** el código cuenta **ticks** (`BD.CURSOR_BLINK = 30`, el arranque, el `playTimer >= 60` de RetroMixer) y supone 60 por segundo. Para algo que dependa del tiempo real (tempo, temporizadores), usa `gdt.CPU0.DeltaTime` (segundos del último tick) o `gdt.CPU0.Time`.
- **`require("/Scripts/Core/X.lua")`** devuelve lo que haga `return` el archivo y queda cacheado. Con `/` inicial, la ruta es desde la raíz del gadget; sin ella, relativa a la carpeta del script que llama. Aquí siempre se usa la absoluta, y todos los `require` están en `IARG-OS.lua`. Las hojas, en cambio, van sin `/`: `rom.User.SpriteSheets["Img/Fonts/fontPrincipal.png"]`.
- **`log(...)`** escribe en la consola del CPU (la ve el usuario en el editor del juego). Es lo que hay que usar para depurar, no el CLI.

## Gotcha de Luau: funciones `local` y orden
Una función `local` solo es visible **después** de su declaración. Si un closure o una tabla de arriba la nombra antes, Luau la busca como global y vale `nil`:
```lua
local api = { play = function() return playNote() end }  -- MAL: playNote es global nil
local function playNote() ... end

local playNote                                            -- BIEN: declaración adelantada
local api = { play = function() return playNote() end }
playNote = function() ... end
```
Tampoco declares dos veces la misma `local function`: la segunda pisa a la primera sin aviso (pasa en `RetroMixer.lua`).

## Tipos
- `vec2(x, y)`: `X` e `Y` de solo lectura. Admite `+`, `-` y `*` por escalar; **`vec2 - número` da error**.
- `Color(r,g,b)` y `ColorRGBA(r,g,b,a)` de 0 a 255; constantes `color.black/white/red/…/clear`. Nunca uses `vec3` como color.
- **No llames a `Color()` al cargar un módulo**: este proyecto construye los colores en `initOS()` (`BD.BuildThemes()`). Guarda RGB en tablas y conviértelos ahí.

## VideoChip (`VideoChip0`, 336×160)
| Llamada | Notas |
|---|---|
| `Clear(color)` | Borra todo. `update()` lo hace cada tick, después de `RenderOnScreen()`. |
| `DrawSprite(pos, sheet, sx, sy, tint, bg)` | `sx`, `sy` son **celdas** de la rejilla de la hoja, desde 0. |
| `DrawCustomSprite(pos, sheet, offset, size, tint, bg)` | Recorta un rectángulo de píxeles, sin rejilla (logo e iconos de la barra). |
| `FillRect(p1, p2, c)` / `DrawRect` | Esquinas inclusivas. |
| `DrawLine`, `DrawCircle`/`FillCircle`, `DrawTriangle`/`FillTriangle` | Primitivas. |
| `RenderOnScreen()` | Vuelca lo pintado. El código lo llama al principio del pintado, así que lo que se ve es el frame anterior. |
| `Width`, `Height` | Úsalos en lugar de constantes cuando puedas. |

El orden de llamada es el orden de capas. Con `ColorRGBA` se pueden hacer fundidos (lo hace el arranque).

## KeyboardChip (canal 1)
- Evento `KeyboardChipEvent` con `InputName` (`"KeyboardChip.A"`, `"KeyboardChip.Return"`…), `ButtonDown` y `ButtonUp`. `IARG-OS.lua` le quita el prefijo y pasa `name` a la app.
- **Shift y Ctrl** los sigue `IARG-OS.lua` en `_shiftHeld` y `_ctrlHeld` (`LeftShift`/`RightShift`, `LeftControl`/`RightControl`). No te fíes de `event.Shift`/`event.Ctrl`.
- Nombres útiles: `A`–`Z`, `Alpha0`–`Alpha9`, `Keypad0`–`Keypad9`, `Return`, `KeypadEnter`, `Escape`, `Backspace`, `Delete`, `Tab`, `Space`, `UpArrow`/`DownArrow`/`LeftArrow`/`RightArrow`, `Home`, `End`, `F1`…, `Minus`, `Equals`, `Period`, `Comma`, `Slash`, `Semicolon`, `Quote`, `LeftBracket`, `RightBracket`, `Backslash`, `BackQuote`.
- Tecla → carácter: `Utils:InputToChar(name, shift)` (ver `iarg-apps`). No dupliques tablas de teclas.
- Al soltar una tecla, solo el CLI recibe `HandleKeyRelease` (scroll continuo con Ctrl+flechas).

## Ratón (canal 3)
Evento `MouseEvent`: el código lee `event.Button` (1 = izquierdo), `event.X`, `event.Y` (píxeles de pantalla) y `event.ButtonDown`. Las coordenadas incluyen la barra superior: resta `BD.CONTENT_Y` si tu layout empieza en el contenido. Es el uso que ya hace el código; si algo no cuadra, compruébalo con `log`.

## Wifi (canal 2)
- `handle = wifi:WebCustomRequest(url, method, headersTable, contentType, body)`; también existen `WebGet`, `WebPostForm`, etc.
- La respuesta llega como `WifiWebResponseEvent` con `RequestHandle`, `IsError`, `ErrorMessage`, `ResponseCode`, `Text` y `ContentType`. Compara siempre `RequestHandle` con el handle guardado.
- `wifi.AccessDenied`: el jugador no ha dado permiso de red al gadget.
- No hay librería JSON: hay que construir y parsear a mano (ver `iarg-ai`).

## FlashMemory
- `Save(tabla)` devuelve bool; `Load()` devuelve la tabla. `Size` y `Usage` de solo lectura.
- Solo datos planos (números, strings, bools, tablas). **Sin funciones, metatablas ni referencias cíclicas**: por eso el VFS se serializa como lista con `pid` en lugar de `parent`.
- Cada `Save` sobrescribe **todo**: si guardas una parte, conserva el resto (ver `iarg-vfs`).

## AudioChip
- `Play(sample, ch)`, `PlayLoop(sample, ch)`, `Stop(ch)`, `SetChannelVolume(0..100, ch)`, `SetChannelPitch(p, ch)`, `IsPlaying(ch)`, `ChannelsCount`, `Volume`.
- Cada canal es monofónico. Los samples son `rom.User.AudioSamples["x.wav"]` y se importan a mano (`rgsync` no sincroniza audio).

## RealityChip
`gdt.RealityChip:GetDateTime()` devuelve una tabla con `year`, `month`, `day`, `hour`, `min`, `sec`.

## Checklist antes de dar código al usuario
- [ ] Cada `local function` está declarada antes de cualquier closure que la use, y no hay duplicadas.
- [ ] Cada función de otro módulo que llamas existe (grep `function Modulo:Nombre`).
- [ ] Ningún `sleep`, ni `Color()` en la carga de un módulo.
- [ ] Ningún mensaje de depuración en el CLI: usa `log`.
- [ ] Las hojas y samples que usas existen (`tools\rgsync.cmd status`), y los índices de celda caben en la hoja (`rg-sprites`).
- [ ] Si tocas datos persistentes, llamas a `SaveSystem:Save(OSConfig)` y no pisas `highScores` ni otros campos.
- [ ] Explica al usuario cómo probarlo: qué comando escribir, qué teclas pulsar y qué debería ver.

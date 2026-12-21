# CLAUDE.md — IARG-OS

**IARG-OS** ("Intelligent Autonomous RetroGadget OS") es un gadget de **Retro Gadgets** escrito en **Luau**: un PC retro con un sistema operativo de consola. Tiene arranque animado, barra superior con reloj, un CLI con sistema de archivos virtual guardado en FlashMemory, temas de color y apps: editor de texto, **chat con IA** (por Wifi, contra una API tipo OpenAI), calculadora, Tetris, ajedrez con IA, información del sistema y un secuenciador musical.

Los textos que ve el usuario están en inglés, y el código y sus comentarios también (hay algún comentario suelto en español). El usuario habla en español.

## Reglas de trabajo

- **No hagas commit, push ni PR** sin el OK explícito del usuario en la conversación. El repo es `https://github.com/VictorBolanos/IARG-OS` (rama `main`).
- **La verdad es el gadget.** Si el gadget y el repo no coinciden, mira `tools\rgsync.cmd status` antes de tocar nada: lo editado en el juego hay que bajarlo (`pull`) antes de commitear.
- **No hay test runner.** El código solo se ejecuta dentro de Retro Gadgets, y cada cambio lo prueba el usuario in-game. Antes de dárselo:
  - Revisa la sintaxis a mano y que cada función llamada exista (grep). Pendientes conocidos: [Estado y pendientes](#estado-y-pendientes-a-2026-12-21).
  - Dile qué comando escribir en el CLI, qué teclas pulsar y qué debería ver.
- **Las funciones `local` hay que declararlas antes de usarlas**, también dentro de tablas y closures (`local f` arriba y `f = function ... end` después). Si no, Luau busca una global que vale `nil`. Era el bug que dejaba mudo a RetroMixer.
- **Nada de mensajes de depuración en el buffer del CLI.** Para depurar, usa `log(...)`, que sale en la consola del CPU. Las teclas de depuración van detrás de un flag apagado (como `CHESS_DEBUG_KEYS`).
- **Secretos:** la API key de la IA vive en `ai.cfg`, dentro del VFS, y por tanto en la FlashMemory del gadget. **Nunca la escribas en el código ni en el repo**, y avisa al usuario de que, si publica el gadget en el Workshop con la memoria llena, la key se va con él.
- **Sprites:** usa `tools/rgsprite.py` (ver la skill `rg-sprites`). Escribe a un archivo temporal y solo sobrescribe con el OK del usuario: lo que se guarda aquí lo sube `rgsync` al gadget.

## Archivos

Las carpetas del repo son las mismas que las del gadget. El script del CPU va en la raíz; el código, en `Scripts/`, y las hojas de sprites, en `Img/`.

| Archivo | Rol |
|---|---|
| `IARG-OS.lua` | Script raíz del `CPU0`. Hace los `require` (como globales), el arranque (`drawBoot`), `initOS()`, el registro de apps (`APPS` + `APP_MODULES`, `launchApp`), los `eventChannel1/2/3` y `update()`, que despachan a la app activa con `activeModule()`. |
| `Scripts/Data/BD.lua` | Constantes: pantalla, fuente, CLI, arranque, TextPad, tipos de nodo del VFS, versión de guardado y los **10 temas** (`THEME_DATA` en RGB → `BD.BuildThemes()` → `BD.THEMES[i]` con `Color`). |
| `Scripts/Core/Utils.lua` | Teclado → carácter (`InputToChar`, con atajos para tildes, ñ, ¿ y ¡), `GetSpriteCoords`, `FixEncoding` (UTF-8 → glifos de la fuente), `ToUTF8` (al revés, para la red), `WrapText` y `DrawText`. |
| `Scripts/Core/VFS.lua` | Sistema de archivos virtual: árbol de nodos, crear, borrar, renombrar, mover (`Move`), buscar, `IsHidden` (nombres `__*`), `Serialize`/`Deserialize`. Máximo `BD.VFS_MAX_NODES` (80) nodos. |
| `Scripts/Core/SaveSystem.lua` | Guarda en `FlashMemory0` `{version, config, vfs, highScores}`; los récords se guardan en memoria para que ningún guardado los pise. |
| `Scripts/Core/SoundSystem.lua` | Envoltorio de `AudioChip0` sobre un canal: sonido de arranque (`boot.wav`), `PlayWav`, volumen. |
| `Scripts/Shell/Topbar.lua` | Barra superior de 12 px: logo, carpeta actual y reloj del `RealityChip`. |
| `Scripts/Shell/CLI.lua` | Consola: buffer de salida con scroll, historial, cursor y todos los comandos (`ls`, `cd`, `mkdir`, `touch`, `rm`, `rename`, `mv`, `cat`, `run`, `game`, `sys`, `theme`, `sound`, `help`, `clear`). |
| `Scripts/Apps/TextPad.lua` | Editor de texto (`run textpad [archivo]`): guardar, guardar como y confirmación al salir con cambios. |
| `Scripts/Apps/AIChat.lua` | Chat con IA (`run ai`) por `Wifi0`, contra Groq u otra API compatible con OpenAI. Prompt de sistema, historial de 20 mensajes y sesión en el nodo oculto `__aichat_session__`, guardada tras cada respuesta. |
| `Scripts/Apps/Calculator.lua` | Calculadora con rejilla de botones e historial (`run calc`). |
| `Scripts/Apps/SysInfo.lua` | Información del hardware y la red, con dos vistas (`sys`). Se carga en la global `SystemInfo`. |
| `Scripts/Apps/RetroMixer.lua` | Secuenciador "RetroWave 3000": rejilla de 8 canales, notas con muestras `.wav` del ROM y clips `.wavy` guardados en el VFS (`run mixer [clip]`). Es el archivo más grande (unas 2270 líneas). |
| `Scripts/Games/Tetris.lua` | Tetris con récords en la FlashMemory (`game tetris`). |
| `Scripts/Games/Chess.lua` | Ajedrez contra la IA, con ratón, niveles y piezas de `sprChess.png` (`game chess`). |
| `Img/Fonts/fontPrincipal.png` | Fuente principal, celda 5×8 (glifo de 4×7), con borde oscuro. |
| `Img/Fonts/fontLight.png` | La misma fuente sin borde. Aún no se usa. |
| `Img/System/sprOsLogoSmall.png` | Logo "IARg" de la barra superior (24×10). |
| `Img/System/sprSystem.png` | Iconos de 9×9: reloj, carpeta y archivo de texto. |
| `Img/Games/sprChess.png` | Piezas de ajedrez de 16×16. |
| `grids.json` | Celda (`gridSize`) de cada hoja, para `rgsync`. |
| `tools/rgsync.cmd` | Lanzador de `rgsync` (doble clic = `watch`). |
| `tools/rgsprite.py`, `tools/palettes/resurrect64.pal` | Herramienta de pixel art y paleta (copiadas del RPG). |

En el gadget hay además una hoja llamada `stickers` (sin `.png`), que `rgsync` no sincroniza (`NO VALE`). Para sincronizarla, hay que renombrarla en el juego a `stickers.png`.

## Arquitectura

- **Módulos globales.** `IARG-OS.lua` hace `X = require("/Scripts/<Carpeta>/X.lua")` de cada módulo y cada uno define la global `X = {}` y la devuelve. Los módulos se usan entre sí por esa global (`BD`, `Utils`, `VFS`, `SaveSystem`, `CLI`…), sin `require` propios. El orden de los `require` importa: `BD` y `Utils` van primero.
- **Estado de cada módulo en `local` de archivo** (`_video`, `_font`, `_theme`…), con métodos `Modulo:Init(...)` que lo rellenan. No hay clases ni instancias.
- **Ciclo de vida:** `update()` pinta el arranque durante `BD.BOOT_DONE` ticks → en el siguiente tick llama a `initOS()` (temas, carga de la Flash, Topbar y CLI) → `osReady = true` → bucle normal: lógica de la app activa, `video:RenderOnScreen()`, `video:Clear`, `Topbar:Draw` y `Draw` de la app.
- **`Color()` no se llama al cargar `BD.lua`**: los temas se construyen en `initOS()` con `BD.BuildThemes()`. Mantén ese patrón para cualquier `Color` global.
- **Apps:** `activeApp` vale `nil` (CLI) o la `key` de la app en `APPS` (`"textpad"`, `"aichat"`…). Cada app tiene `Init(video, font, theme, …, onClose)`, `HandleKey(name, shift, ctrl)`, `Update()`, `Draw()` y, si usa ratón, `HandleMouse(button, x, y, down)`. Al cerrarse, llama a `onClose`, que pone `activeApp = nil`. Añadir una = `require` + entrada en `APPS` y `APP_MODULES` + comando del CLI (skill `iarg-apps`).
- **Persistencia:** todo pasa por `SaveSystem:Save(OSConfig)`, que serializa el VFS entero. Cada comando que cambia archivos la llama. Detalles: skill `iarg-vfs`.

## Hardware

| Variable | Módulo | Uso |
|---|---|---|
| `video` | `VideoChip0` | Pantalla de 336×160 (`BD.SW`×`BD.SH`). La barra superior ocupa 12 px; el contenido va de `BD.CONTENT_Y` = 12 hasta abajo. |
| `flash` | `FlashMemory0` | VFS, configuración y récords. |
| `rom` | `ROM` | Hojas de sprites y samples de audio. |
| `reality` | `RealityChip` | Hora real (`GetDateTime()`). |
| `keyboard` | `KeyboardChip0` | Teclado, en el **EventChannel 1** del CPU0. |
| `wifi` | `Wifi0` | Peticiones HTTP de AIChat, en el **EventChannel 2**. |
| `mouse` | `Mouse0` | Ratón, en el **EventChannel 3** (lo usan Chess, SysInfo y RetroMixer). Opcional. |
| `audioChip` | `AudioChip0` | Sonido. Opcional. |

Samples que el código espera en el ROM: `boot.wav`, `success.wav`, `error.wav` y las notas de RetroMixer (`A2.wav`, `C3.wav`…`G3.wav`, `A4.wav`…`G4.wav`, `C5.wav`…`F5.wav`). **`rgsync` no sincroniza audio**: los `.wav` se importan a mano en el juego. Comprueba con el usuario cuáles existen antes de depender de uno.

## Sincronizar con el gadget (`rgsync`)

Gadget `A501C89B` ("IARG-OS"), enlazado en `.rgsync/config.json` (no se versiona). La herramienta es común a todos los gadgets y está en `..\rgsync\rgsync.py` (ver su `README.md`).

- `tools\rgsync.cmd` con doble clic muestra `status` y entra en `watch`: guardar un `.lua` o un `.png` lo sube; lo que se edita en el juego se baja; si cambió en los dos lados, sale `CONFLICTO` y no toca nada.
- Otros comandos: `tools\rgsync.cmd status | push [F] | pull [F] | grid F WxH | backups | restore [N]`.
- **Para que el juego cargue los cambios:** guardar el gadget en el archivo y volver a sacarlo.
- Un `.lua` o un `.png` nuevo se **crea** en el gadget al subirlo. Un `.png` nuevo usa la celda de `grids.json` (apúntala antes).
- Mover un archivo en el repo lo mueve en el gadget (y crea las carpetas que falten); moverlo en el juego lo mueve aquí.
- Tras editar, si `watch` no está corriendo, la IA puede hacer `tools\rgsync.cmd push` y luego pedir al usuario que guarde y vuelva a sacar el gadget.
- `status` avisa de `REFERENCIAS ROTAS`. Ahora sale una, `SpriteSheets["StandardFont"]` en `IARG-OS.lua`, que es **falsa**: es la fuente del sistema (`rom.System`), no del usuario.

## Carpetas y referencias

Comprobado en el RPG y en la [documentación de `require`](https://docs.retrogadgets.game/interfaces/require.html):

- **Scripts:** `require("/Scripts/Core/VFS.lua")`. La `/` inicial es la raíz del gadget; sin ella, la ruta es relativa a la carpeta del script que llama. En este proyecto se usa siempre la ruta absoluta, y **todos los `require` están en `IARG-OS.lua`**.
- **Sprites:** `rom.User.SpriteSheets["Img/Fonts/fontPrincipal.png"]`: ruta desde la raíz, **sin `/` inicial**. El nombre solo no funciona.
- **Archivo nuevo:** lógica del sistema en `Scripts/Core`, datos en `Scripts/Data`, consola y barra en `Scripts/Shell`, apps en `Scripts/Apps`, juegos en `Scripts/Games`, y cada hoja en su carpeta de `Img/`. El nombre no puede repetir el de otro archivo aunque esté en otra carpeta (`rgsync` lo marca `NO VALE`).
- **Si mueves o renombras algo, cambia sus referencias.** `rgsync` avisa con `REFERENCIAS ROTAS`, pero no las arregla.

## Skills del proyecto (`.claude/skills/`)

| Skill | Para qué |
|---|---|
| `rg-luau` | API de Retro Gadgets que usa este gadget (VideoChip, KeyboardChip, Mouse, Wifi, FlashMemory, AudioChip, RealityChip), gotchas de Luau y checklist antes de entregar código. |
| `iarg-apps` | Anatomía de una app, cómo añadir una app o un comando al CLI, pintar texto y temas, layout de pantalla y controles de cada app. |
| `iarg-vfs` | VFS, tipos de nodo, `SaveSystem`, formato de la FlashMemory, límites y formatos de archivo (`ai.cfg`, `.wavy`, sesión de la IA). |
| `iarg-ai` | AIChat: Wifi, petición y respuesta, `ai.cfg`, proveedores, parseo del JSON y cómo ampliar la IA del sistema. |
| `rg-sprites` | Sprites con `rgsprite.py`, catálogo de hojas, mapa de la fuente (ñ, ¿, ¡) y estilo. |

## Estado y pendientes (a 2026-12-21)

La auditoría de 2026-12-21 arregló: RetroMixer (funciones `local` usadas antes de declararse, carga de clips con `load()`, que no existe, y salida de depuración en el CLI), `mv` (faltaba `VFS:Move`), los récords de Tetris (se borraban al guardar), la sesión de AIChat (no se guardaba, crecía sin límite y salía en `ls`), `SoundTest`, la tecla F2, `event.Shift`/`event.Ctrl`, el glifo `¡`, la ayuda del CLI, el despacho triplicado (ahora hay registro de apps), la Calculadora (dígitos y operadores no funcionaban) y SysInfo (uptime 60 veces más rápido y lecturas de propiedades sin `pcall`).

Pendiente, sin arreglar:
1. **SysInfo enseña valores simulados:** temperatura, carga de CPU, señal Wifi, MAC y SSID son inventados.
2. **RetroMixer tiene el tempo fijo** (una columna cada 60 ticks); `bpm` se guarda en el clip pero no se usa ni se puede editar.
3. **Chess** tiene teclas de depuración F1–F3 (forzar victoria/derrota, reset) desactivadas con `CHESS_DEBUG_KEYS = false`.
4. **Hoja `stickers`** sin `.png`: `rgsync` no la sincroniza.
5. **`Utils:InputToChar`**: varias combinaciones con Shift devuelven tildes antes que el símbolo (`:`, `;`, `@`, `[` no salen con Shift; ver `iarg-apps`).
6. **Las apps no se enteran de `theme`** si están abiertas (solo CLI y Topbar tienen `SetTheme`).

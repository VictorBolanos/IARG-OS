# CLAUDE.md — IARG-OS

**IARG-OS** ("Intelligent Autonomous RetroGadget OS") es un gadget de **Retro Gadgets** escrito en **Luau**: un PC retro con un sistema operativo de consola. Tiene arranque animado, barra superior con reloj, un CLI con unos 55 comandos (tuberías, redirecciones, alias, scripts `.sh`), un sistema de archivos virtual guardado en FlashMemory, 12 temas de color y apps: editor de texto, **chat con IA** (por Wifi, contra una API tipo OpenAI), calculadora, monitor del sistema, secuenciador musical, salvapantallas, Tetris, ajedrez con IA, Snake y Buscaminas.

Los textos que ve el usuario están en inglés, y el código y sus comentarios también (hay algún comentario suelto en español). El usuario habla en español.

## Empieza por el grafo (`docs/graph/`)

Para gastar menos, **no abras archivos enteros**: mira primero el grafo del código.

1. Lee `docs/graph/GRAPH.md` (unos 5 KB): archivos, quién usa a quién, orden de carga, apps, comandos y claves de configuración, con sus líneas.
2. Busca y lee solo lo que necesites:

| Comando (`python -I tools/build_graph.py …`) | Qué da |
|---|---|
| `find TEXTO` | Funciones y comandos cuyo nombre contiene el texto. |
| `show VFS:Move cmd:ls` | El código de esas funciones y nada más. |
| `outline Scripts/Core/VFS.lua` | Las funciones de un archivo con líneas y quién las llama. |
| `impact Utils:DrawText` | Todo lo que depende de una función: míralo antes de cambiarla. |
| `check` | Si el grafo está al día. |

3. **Tras cambiar código, regenéralo** con `python -I tools/build_graph.py` (sin argumentos, menos de un segundo). `docs/graph/` no se edita a mano ni se abre entero: `FUNCTIONS.md` se consulta con grep y `graph.json` es para herramientas.

## Reglas de trabajo

- **No hagas commit, push ni PR** sin el OK explícito del usuario en la conversación. El repo es `https://github.com/VictorBolanos/IARG-OS` (rama `main`).
- **La verdad es el gadget.** Si el gadget y el repo no coinciden, mira `tools\rgsync.cmd status` antes de tocar nada: lo editado en el juego hay que bajarlo (`pull`) antes de commitear.
- **Pasa las pruebas antes de entregar:** `python tools/test/run.py` (ver [Pruebas](#pruebas)). Es un simulador, no el juego: el usuario prueba in-game cada cambio. Dile qué comando escribir en el CLI, qué teclas pulsar y qué debería ver.
- **Las funciones `local` hay que declararlas antes de usarlas**, también dentro de tablas y closures (`local f` arriba y `f = function ... end` después). Si no, Luau busca una global que vale `nil`. Era el bug que dejaba mudo a RetroMixer.
- **Nada de mensajes de depuración en el buffer del CLI.** Para depurar, usa `log(...)`, que sale en la consola del CPU. Las teclas de depuración van detrás de un flag apagado.
- **Secretos:** la API key de la IA vive en `ai.cfg`, dentro del VFS, y por tanto en la FlashMemory del gadget. **Nunca la escribas en el código ni en el repo**, y avisa al usuario de que, si publica el gadget en el Workshop con la memoria llena, la key se va con él.
- **Sprites:** usa `tools/rgsprite.py` (ver la skill `rg-sprites`). Escribe a un archivo temporal y solo sobrescribe con el OK del usuario: lo que se guarda aquí lo sube `rgsync` al gadget.

## Archivos

Las carpetas del repo son las mismas que las del gadget. El script del CPU va en la raíz; el código, en `Scripts/`, y las hojas de sprites, en `Img/`.

| Archivo | Rol |
|---|---|
| `IARG-OS.lua` | Script raíz del `CPU0`. `require` de todo (como globales), arranque (`drawBoot`, se salta con una tecla), registro `APPS`, `launchApp`, `guard` (un error cierra la app y sale en el CLI), repetición de teclas, `eventChannel1/2/3`, salvapantallas por inactividad y `update()`. |
| `Scripts/Data/BD.lua` | Constantes: versión, pantalla, fuente, CLI, arranque, límites, tipos de nodo y los **12 temas** (`THEME_DATA` en RGB → `BD.BuildThemes()` → `BD.THEMES[i]` con `Color`). |
| `Scripts/Core/Utils.lua` | Teclado → carácter (`InputToChar`, distribuciones `mix`/`es`/`us`), campos de texto (`EditField`, `FieldView`), codificación (`FixEncoding`, `ToUTF8`), `WrapText`, `Columns` y dibujo (`DrawText`, `DrawCentered`, `DrawDialog`). |
| `Scripts/Core/Json.lua` | `Json:Decode` y `Json:Quote`. |
| `Scripts/Core/Expr.lua` | Evaluador de expresiones de `calc` y la calculadora. |
| `Scripts/Core/VFS.lua` | Sistema de archivos virtual: rutas (`Resolve`, `ResolveNew`), crear, escribir, mover, copiar, borrar y `Serialize`/`Deserialize`. Máximo `BD.VFS_MAX_NODES` (160) nodos. |
| `Scripts/Core/SaveSystem.lua` | Guarda en `FlashMemory0` `{version, config, vfs, highScores, scores}`. Si la Flash no se puede leer, se bloquea y no escribe encima. |
| `Scripts/Core/SoundSystem.lua` | Efectos (`Sfx`), samples, melodías y notas de RetroMixer sobre `AudioChip0`. |
| `Scripts/Core/Net.lua` | Peticiones HTTP por `Wifi0` con callback, cancelación y tiempo límite (40 s). |
| `Scripts/Core/AIClient.lua` | Cliente de la API de IA (`ai.cfg`), compartido por el chat y `ask`. |
| `Scripts/Shell/Topbar.lua` | Barra superior de 12 px: logo, título, avisos y reloj del `RealityChip`. |
| `Scripts/Shell/Shell.lua` | Intérprete: comillas, `|`, `>`, `>>`, `;`, `&&`, comodines, alias, scripts, Tab y el contexto `ctx` de los comandos. |
| `Scripts/Shell/Commands.lua` | Todos los comandos (`Commands:Add`). |
| `Scripts/Shell/CLI.lua` | Consola: salida con scroll, línea de entrada, historial y teclas. |
| `Scripts/Apps/TextPad.lua` | Editor (`edit archivo`): deshacer, buscar, ir a línea, copiar y pegar líneas. |
| `Scripts/Apps/AIChat.lua` | Chat con IA (`run ai`). Sesión en el nodo oculto `__aichat_session__`. |
| `Scripts/Apps/Calculator.lua` | Calculadora científica con botones e historial (`run calc`). |
| `Scripts/Apps/SysInfo.lua` | Monitor del sistema (`sys`), solo con datos reales. Se carga en la global `SystemInfo`. |
| `Scripts/Apps/RetroMixer.lua` | Secuenciador "RetroWave 3000" de 8 canales, clips `.wavy` (`mixer [clip]`). |
| `Scripts/Apps/Screensaver.lua` | Salvapantallas `matrix`, `stars` y `pipes` (`saver`). |
| `Scripts/Games/*.lua` | `Tetris`, `Chess` (niveles, vidas, reglas completas), `Snake` y `Mines`. |
| `Img/Fonts/fontPrincipal.png` | Fuente principal, celda 5×8 (glifo de 4×7), con borde oscuro. |
| `Img/Fonts/fontLight.png` | La misma fuente sin borde: tema claro y texto oscuro sobre fondo vivo. |
| `Img/System/sprOsLogoSmall.png` | Logo "IARg" de la barra superior (24×10). |
| `Img/System/sprSystem.png` | Iconos de 9×9: reloj, carpeta y archivo de texto. |
| `Img/Games/sprChess.png` | Piezas de ajedrez de 16×16. |
| `grids.json` | Celda (`gridSize`) de cada hoja, para `rgsync`. |
| `tools/rgsync.cmd` | Lanzador de `rgsync` (doble clic = `watch`). |
| `tools/build_graph.py`, `docs/graph/` | Grafo del código (arriba). |
| `tools/test/` | Pruebas fuera del juego: `run.py`, `mock.lua` (API simulada) y `tests.lua`. |
| `tools/rgsprite.py`, `tools/palettes/resurrect64.pal` | Herramienta de pixel art y paleta (copiadas del RPG). |

En el gadget hay además una hoja llamada `stickers` (sin `.png`), que `rgsync` no sincroniza (`NO VALE`). Para sincronizarla, hay que renombrarla en el juego a `stickers.png`.

## Arquitectura

- **Módulos globales.** `IARG-OS.lua` hace `X = require("/Scripts/<Carpeta>/X.lua")` de cada módulo y cada uno define la global `X = {}` y la devuelve. Los módulos se usan entre sí por esa global (`BD`, `Utils`, `VFS`, `SaveSystem`, `CLI`…), sin `require` propios. El orden de los `require` importa: `BD` y `Utils` van primero.
- **Estado de cada módulo en `local` de archivo** (`_video`, `_font`, `_theme`…), con métodos `Modulo:Init(...)` que lo rellenan. No hay clases ni instancias.
- **Ciclo de vida:** `update()` pinta el arranque (`startSystem()` en el tick 1: temas, Flash, sonido, red) → `openConsole()` (y `~/autorun.sh` si existe) → bucle normal: repetición de teclas, `Net`, `Shell`, `Update` de la app o del CLI, `video:RenderOnScreen()`, `video:Clear`, `Draw` de la app y `Topbar:Draw`.
- **`Color()` no se llama al cargar `BD.lua`**: los temas se construyen en `startSystem()` con `BD.BuildThemes()`. Mantén ese patrón para cualquier `Color` global.
- **Apps:** `activeApp` vale `nil` (CLI) o la clave de la app en `APPS` (`"TextPad"`, `"AIChat"`…). Cada app tiene `Init(video, font, theme, onClose)`, `HandleKey(name, shift, ctrl)`, `Update()`, `Draw()` y, si hace falta, `HandleMouse(button, x, y, down)`, `OnClose()` y `KeyRepeat`. Añadir una = `require` + entrada en `APPS` + comando (skill `iarg-apps`).
- **Comandos:** `Commands:Add(nombre, grupo, uso, descripción, function(ctx) … end, extra)`. `help`, Tab y las sugerencias salen de ahí.
- **Nada bloquea:** la red y `sleep` funcionan con callbacks (`ctx:Defer()`), y el ajedrez piensa a trozos en una corrutina.
- **Persistencia:** todo pasa por `SaveSystem:Save(OSConfig)`, que serializa el VFS entero. En un comando, usa `ctx:Save()`, que avisa si no cabe. Detalles: skill `iarg-vfs`.

## Pruebas

`python tools/test/run.py [--shots CARPETA] [TEXTO]` ejecuta el gadget entero en `luau.exe` con una API de Retro Gadgets simulada: todos los comandos, todas las apps, una partida de ajedrez por nivel, guardado antiguo, disco lleno… Falla si algo da error o pinta fuera de la pantalla. Tarda unos 15 segundos.

- Necesita `luau.exe` ([releases de Luau](https://github.com/luau-lang/luau/releases)) en el PATH o su ruta en la variable `LUAU`.
- `TEXTO` ejecuta solo las pruebas cuyo nombre lo contiene. `--shots` guarda un PNG de cada pantalla (necesita Pillow): míralos si cambias algo visual.
- Al añadir una app o un comando, añade su prueba en `tests.lua`. Si usas una función de la API que falta en `mock.lua`, compruébala en la documentación antes de añadirla.
- **No prueba** el sonido, la red ni el teclado reales, ni la velocidad del CPU del juego.

## Hardware

| Variable | Módulo | Uso |
|---|---|---|
| `video` | `VideoChip0` | Pantalla de 336×160 (`BD.SW`×`BD.SH`). La barra superior ocupa 12 px; el contenido va de `BD.CONTENT_Y` = 12 hasta abajo. |
| `flash` | `FlashMemory0` | VFS, configuración y récords. |
| `rom` | `ROM` | Hojas de sprites y samples de audio. |
| `reality` | `RealityChip` | Hora real (`GetDateTime()`). |
| `keyboard` | `KeyboardChip0` | Teclado, en el **EventChannel 1** del CPU0. |
| `wifi` | `Wifi0` | Peticiones HTTP de `Net`, en el **EventChannel 2**. |
| `mouse` | `Mouse0` | Ratón, en el **EventChannel 3** . Opcional. |
| `audioChip` | `AudioChip0` | Sonido. Opcional. |

Samples del ROM (19): `boot.wav` y las notas de RetroMixer (`A2.wav`, `C3.wav`…`G3.wav`, `A4.wav`…`G4.wav`, `C5.wav`…`F5.wav`). Los efectos son del sintetizador y no necesitan `.wav`. El audio no se sincroniza solo: se sube con `rgsync audio` (ver `..\rgsync\README.md`).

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

## Estado y pendientes (a 2026-12-23)

Versión 2.0: auditoría completa y reescritura del intérprete, las apps y los juegos. Pasa las pruebas del simulador, pero **falta que el usuario la pruebe en el juego**.

Pendiente:
1. **Comprobar in-game:** teclas de la distribución `es` (deducidas, sin verificar), AltGr, volumen de los efectos, sonido de los instrumentos de RetroMixer y los datos de `sys`.
2. **Hoja `stickers`** sin `.png`: `rgsync` no la sincroniza.
3. **Las apps no se enteran de `theme`** si están abiertas (no se puede cambiar de tema desde una app, así que no se nota).
4. **La fuente no tiene tildes:** solo ASCII, `ñ Ñ ¿ ¡`.

---
name: iarg-vfs
description: IARG-OS virtual file system and persistence - VFS node structure and API (Resolve, ResolveNew, Write, Move, Copy, Delete), node types, the 160-node limit, name rules, SaveSystem and the FlashMemory save format (version, config, vfs, highScores, scores), flash lock, when to save, compatibility with old saves, OSConfig keys, and the text file formats stored in the VFS (ai.cfg, __aichat_session__, RetroMixer .wavy clips, .sh scripts). Use when touching files, folders, saving/loading, scores, OS config or any data that must survive a reboot.
---

# VFS y guardado

## Nodos (`Scripts/Core/VFS.lua`)
```lua
{ id=n, name="notes.txt", type=BD.NT_TXT, parent=<nodo|nil>, children={}, data="texto" }
```
- Tipos (`BD`): `NT_FOLDER` = `"folder"`, `NT_TXT` = `"txt"`, `NT_CFG` = `"cfg"`. `VFS:TypeFor(nombre)` elige el del archivo.
- **`data` es siempre un string** (`nil` en carpetas).
- La raíz se llama `"root"` y se enseña como `~`.
- Límites: `BD.VFS_MAX_NODES` = 160 nodos con la raíz, `BD.VFS_MAX_NAME` = 32 caracteres por nombre, `BD.TP_MAX_CHARS` = 8000 por archivo en TextPad.
- Los nombres que empiezan por `__` son internos: ocultos y no accesibles por ruta.

| API | Qué hace |
|---|---|
| `Resolve(path, cwd)` | Nodo de una ruta (`..`, `~`, `/`), o `nil, error`. |
| `ResolveNew(path, cwd)` | Carpeta y nombre para algo que se va a crear, o `nil, error`. |
| `Write(path, cwd, text, append)` | Crea o sobrescribe un archivo. Devuelve el nodo o `nil, error`. |
| `CreateFile(parent, name, type, data)`, `CreateFolder(parent, name)` | Devuelven el nodo o `nil, error` (nombre repetido, límite de nodos). |
| `Move(node, folder, name)`, `Copy(node, folder, name)`, `Delete(node)` | Rechazan meter una carpeta dentro de sí misma y pisar un nombre. |
| `FindChild(folder, name)`, `GetChildren(folder)`, `Walk(node, fn)` | Recorrer. |
| `ValidName(name)`, `IsHidden(node)`, `IsInside(node, folder)` | Comprobaciones. |
| `Exists(node)` | `false` si el nodo (o su carpeta) se borró: compruébalo si guardas un nodo entre ticks. |
| `DisplayPath(node)`, `CountNodes(node)`, `SizeOf(node)` | `~/docs/a.txt`, número de nodos, bytes. |
| `Serialize()` / `Deserialize(list)` | Lista plana `{id, name, type, pid, data}`. |

En un comando, usa `ctx:Node(path)` y `ctx:Text(i)`, que ya enseñan el error (skill `iarg-apps`).

## Formato de la FlashMemory (`Scripts/Core/SaveSystem.lua`)
```lua
{ version = BD.SAVE_VERSION,          -- 2
  config  = {...},                    -- OSConfig, solo string/number/bool
  vfs     = VFS:Serialize(),
  highScores = {...},                 -- Tetris (su sitio de siempre)
  scores  = { snake = {...}, ... } }  -- los demás juegos
```
- **Guardar:** `SaveSystem:Save(OSConfig)` reescribe la Flash entera. Devuelve `false` si no se pudo; el motivo, en `SaveSystem:LastError()`. **Enseña ese error**: en un comando lo hace `ctx:Save()`.
- **Cargar:** se acepta cualquier versión que tenga lista de archivos; lo que falte sale de `DEFAULT_CONFIG` (`IARG-OS.lua`).
- **Bloqueo:** si la Flash tiene datos que no se pueden leer, no se escribe nada (`IsLocked()`) hasta que el usuario escriba `format confirm`. No quites esa protección: evita perder sus datos.
- **Récords:** `SaveSystem:AddScore(juego, puntos, extra)` ordena, recorta a 10, guarda y devuelve la posición. `SaveSystem:GetScores(juego)` da la lista. Un juego nuevo no necesita nada más.
- **Preferencias:** añade la clave a `DEFAULT_CONFIG`, aplícala en `applyConfig` y cámbiala con un comando que llame a `ctx:Save()`. Claves actuales: tabla «Claves de OSConfig» de `docs/graph/GRAPH.md`. Solo valores simples: una lista va como texto (así se guardan los `aliases`).
- **Tamaño:** la Flash es de 4, 32 o 256 KB según el módulo; `df` enseña lo ocupado.
- No cambies el significado de un campo guardado sin convertir los datos antiguos: el usuario ya tiene partidas y archivos.

## Archivos con formato
| Archivo | Dónde | Formato |
|---|---|---|
| `ai.cfg` | raíz | Líneas `clave=valor`: `apikey`, `model`, `url`, `system`. **Contiene un secreto**: ni en logs ni en el repo. |
| `__aichat_session__` | raíz | Un mensaje por línea, `rol|contenido`, con `\` como `\\` y el salto como `\n`. |
| `*.wavy` | cualquiera | Clip de RetroMixer: `wavy 2`, `bpm N`, `length N` y una línea por canal, `ch1 lead C4 - E4:3` (nota[:modo], `-` vacío, `ch2!` silenciado). También abre los del formato antiguo (`totalColumns = N`, `grid[c][col] = {`) y los guarda en el nuevo. |
| `*.sh` | cualquiera | Un comando por línea; se ejecuta con `sh`. `~/autorun.sh` se ejecuta al arrancar. |
| `*.txt`, `*.cfg` | cualquiera | Texto libre. |

## Probar
- `python tools/test/run.py` cubre guardado antiguo, Flash ilegible y disco lleno.
- In-game: `mkdir test`, `echo hola > test/a.txt`, `reboot`, `cat test/a.txt`.
- `format confirm` lo borra todo: avisa al usuario antes de proponérselo.

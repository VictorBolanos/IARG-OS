---
name: iarg-vfs
description: IARG-OS virtual file system and persistence - VFS node structure and API, node types, the 80-node limit, SaveSystem and the FlashMemory save format (version, config, vfs, highScores), when to save, versioning/migration, and the text file formats stored in the VFS (ai.cfg, __aichat_session__, RetroMixer .wavy clips, .cfg/.txt). Use when touching files, folders, saving/loading, high scores, OS config or any data that must survive a reboot.
---

# VFS y guardado

## Nodos (`Scripts/Core/VFS.lua`)
```lua
{ id=n, name="notes.txt", type=BD.NT_TXT, parent=<nodo|nil>, children={}, data="texto", posX=0, posY=0 }
```
- Tipos (`BD`): `NT_FOLDER` = `"folder"`, `NT_TXT` = `"txt"`, `NT_CFG` = `"cfg"` (lo crea `touch x.cfg`; TextPad lo edita igual), `NT_APP` = `"app"` (sin uso).
- **`data` es siempre un string** (o `nil` en carpetas). Cualquier dato estructurado se guarda como texto y se parsea a mano.
- La raíz se llama `"root"`; el CLI la enseña como `~`. `posX`/`posY` son restos de un escritorio gráfico: no se guardan.
- Límite: `BD.VFS_MAX_NODES` = 80 nodos, raíz incluida. `CreateFile` devuelve `nil` al llegar.

| API | Qué hace |
|---|---|
| `VFS:Init()` | Vacía el árbol y crea la raíz. |
| `GetRoot()`, `GetById(id)`, `GetChildren(n)` | Acceso. |
| `CreateFile(parent, name, type, data)` / `CreateFolder(parent, name)` | **No comprueban nombres repetidos**: hazlo tú con `FindChild`. |
| `Delete(node)` | Borra recursivamente. |
| `Rename(node, name)` | Solo cambia el nombre. |
| `FindChild(folder, name)` | Busca por nombre exacto en una carpeta. |
| `GetPath(node)` | `"root/docs/a.txt"`. |
| `FindByType(type, start)`, `CountNodes()` | Utilidades. |
| `Serialize()` / `Deserialize(list)` | Lista plana `{id, name, type, pid, data}` (`pid=0` es la raíz). |
| `Move(node, newParent, newName)` | Devuelve `true` o `false, err`. Rechaza mover la raíz, un destino que no es carpeta, meter una carpeta en sí misma o en un descendiente, y un nombre ya usado. |
| `IsHidden(node)` | `true` si el nombre empieza por `__` (`ls` no los enseña). |

No existe `VFS:Open`.

## Formato de la FlashMemory (`Scripts/Core/SaveSystem.lua`)
```lua
{ version = BD.SAVE_VERSION,              -- ahora 2
  config  = { username="user", theme=0 },  -- OSConfig
  vfs     = VFS:Serialize(),
  highScores = {...} }                     -- Tetris, vía SaveSystem
```
- **Arranque** (`initOS`): si `flash.Usage == 0`, VFS vacío; si no, `SaveSystem:Load()`. Si `version` no coincide, **se tira todo** y se empieza de cero.
- **Guardar:** `SaveSystem:Save(OSConfig)` reescribe la Flash entera. Llámalo tras cada cambio que deba sobrevivir (los comandos del CLI ya lo hacen). `config` se filtra a valores simples: la Flash solo admite tablas planas.
- **Récords:** `SaveSystem` guarda una copia en memoria (`_highScores`) que rellena `Load` y que `Save` escribe siempre, así que guardar archivos ya no los borra. `SaveHighScores(t)` actualiza la copia y guarda; `LoadHighScores()` la devuelve.
- **Campos nuevos** (preferencias, datos de otra app): sigue el patrón de `highScores` (copia en memoria que `Save` siempre escribe). **Subir `SAVE_VERSION` borra los datos del usuario**: antes, escribe una migración (`if data.version == 2 then ... end`) y pregunta al usuario.
- **Tamaño:** la Flash es de 4, 32 o 256 KB según el módulo (`flash.Size`, `flash.Usage`). TextPad limita a `BD.TP_MAX_CHARS` = 2000 caracteres por archivo, la sesión de la IA se recorta a 20 mensajes y los clips `.wavy` no tienen límite. Antes de añadir datos grandes, piensa en el peor caso y comprueba el resultado de `Save` (devuelve `false` si falla).

## Archivos con formato
| Archivo | Dónde | Formato |
|---|---|---|
| `ai.cfg` | raíz | Líneas `clave=valor`: `apikey`, `model`, `url`, `system`. Lo lee `AIChat` al abrirse. **Contiene un secreto**: no lo muestres en logs ni lo copies al repo. |
| `__aichat_session__` | raíz | Una línea por mensaje: `rol|contenido`, con `|` escapado como `||` y `\n` como `\\n`. Oculto en `ls`; se guarda en la Flash tras cada respuesta. |
| `*.wavy` | raíz | Clip de RetroMixer: texto tipo Lua (`totalColumns = N`, `bpm = N`, `grid[c][col] = { active=…, note="C4", mode=…, duration=… }`), parseado línea a línea por `parseClip` (no hay `load()` en el juego). |
| `*.txt`, `*.cfg` | cualquiera | Texto libre (TextPad). |

Los archivos de sistema empiezan por `__`: `ls` no los enseña, pero ocupan nodo.

## Probar in-game
- `mkdir test`, `touch test/a.txt`… y luego guardar y volver a sacar el gadget (o reiniciar el CPU) para ver que todo sigue ahí.
- Para empezar de cero, el usuario puede borrar la FlashMemory en el juego, o puedes añadir un comando `format` que llame a `VFS:Init()` y `SaveSystem:Save(OSConfig)` (pidiendo confirmación).

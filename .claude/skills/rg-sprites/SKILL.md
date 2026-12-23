---
name: rg-sprites
description: Create, edit and review pixel-art sprites for the IARG-OS Retro Gadgets gadget using tools/rgsprite.py (text spec <-> PNG, previews, cell occupancy, safe placement into sheets). Includes the catalogue of every sheet in Img/ (cell size, used cells), the font glyph map with the Spanish characters (ñ Ñ ¿ ¡ at bytes 127-130) and the house style. Use whenever an icon, logo, font glyph, game sprite or new sheet is added or changed.
---

# Sprites: herramienta, catálogo y estilo

## Herramienta: `tools/rgsprite.py`
Solo stdlib. Lánzala desde la raíz: `python -I tools/rgsprite.py <cmd> ...`.

| Comando | Uso |
|---|---|
| `info PNG --cell WxH` | Colores y mapa de celdas ocupadas (`#`) y libres (`.`). **Antes de elegir celda.** |
| `preview PNG -o OUT.png --scale N [--cell WxH]` | Ampliación con rejilla. Ábrela con Read para **verla**. |
| `extract PNG --cell WxH --at X,Y [--count N] [--palette P] [-o SPEC]` | Celdas → texto `.spr`. |
| `render SPEC -o OUT.png [--palette P]` | Texto → PNG (frames en fila). |
| `place SHEET SPRITE.png --cell WxH --at X,Y -o OUT.png [--force]` | Pega en la hoja; no pisa celdas ocupadas sin `--force`. |
| `check SPEC [--palette P]` | Valida un `.spr`. |

Formato `.spr`: bloque `palette:` con `clave = #rrggbb` (una letra por color, `.` transparente) y luego `frame: nombre` con una fila de texto por fila de píxeles. Con `--palette tools/palettes/resurrect64.pal` puedes usar sus claves sin bloque `palette:`.

### Proceso
1. `info` de la hoja destino con su celda (tabla de abajo o `grids.json`).
2. `extract` de un vecino como referencia.
3. Escribe el `.spr` en `$TEMP/rgwork/`, `render`, `preview --scale 8` y míralo. Repite hasta que se lea a 1×.
4. `place` sobre una **copia** y `preview` de la hoja entera.
5. Con el OK del usuario, cópiala a su carpeta de `Img/`. `rgsync` la sube (`watch` o `tools\rgsync.cmd push`); el usuario guarda el gadget y lo vuelve a sacar.
   - **Hoja nueva:** apunta antes su celda en `grids.json` (`"miHoja.png": "16x16"`), elige carpeta (`Img/System`, `Img/Games`, `Img/Apps`…) y cárgala en código con `rom.User.SpriteSheets["Img/Carpeta/miHoja.png"]` (sin `/` inicial). El nombre no puede repetir el de otra hoja.
   - El lienzo es siempre de 256×64; un PNG más grande no se sube. Alfa binaria.

## Catálogo (`Img/`)
| Hoja | Celda | Contenido |
|---|---|---|
| `Fonts/fontPrincipal.png` | 5×8 | Fuente de todo el SO, glifos de ~4×7 en gris claro `#dcdcdc` con borde `#3e3546` (se tiñe con el color del tema). Celda = `byte % 32`, `floor(byte / 32)`: filas 1–3 son ASCII 32–126. Extras: **ñ (31,3) = byte 127, Ñ (0,4) = 128, ¿ (1,4) = 129, ¡ (3,4) = 130**. La celda (2,4) tiene otro glifo, sin uso (`DrawText` y `GetSpriteCoords` comparten el mapa). Libre desde la fila 4, col 4. |
| `Fonts/fontLight.png` | 5×8 | La misma fuente sin borde: tema claro y texto oscuro sobre fondo vivo (`plain` en `Utils:DrawText`). Si añades un glifo, hazlo en **las dos**. |
| `System/sprOsLogoSmall.png` | 24×10 | Logo "IARg" (I cian `#8ff8e2`, A roja `#ea4f36`, "Rg" gris `#c7dcd0`), en (0,0). `Topbar` lo pinta con `DrawCustomSprite` a 24×12. |
| `System/sprSystem.png` | 9×9 | (0,0) reloj (se tiñe con `tbclock`), (0,1) carpeta naranja, (1,1) archivo de texto. Pensada para más iconos del sistema (apps, tipos de archivo): siguiente libre (2,1) y la fila 2. |
| `Games/sprChess.png` | 16×16 | Fila 0, cols 0–5: peón, caballo, alfil, torre, reina, rey, en blanco y grises; Chess los tiñe según el bando. Resto libre. |

Hay además una hoja `stickers` en el gadget que no se sincroniza (no acaba en `.png`).

Comprueba la ocupación real con `info`: el usuario puede haber cambiado las hojas en el juego.

## Estilo
- Paleta **Resurrect 64** (`tools/palettes/resurrect64.pal`); los iconos y el logo ya la usan.
- Contorno oscuro `#2e222f` o un tono oscuro del material, sin antialiasing ni semitransparencias. Luz arriba a la izquierda.
- **Lo que se tiñe con el tema** (fuente, reloj, piezas) se pinta en blanco o grises claros, para que el tinte mande. Lo que tiene color propio (carpeta, logo) se pinta con `tint = color.white`.
- Iconos del sistema de 9×9 con 1 px de margen, legibles sobre fondos oscuros y sobre el tema Light.

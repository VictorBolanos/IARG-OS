---
name: iarg-ai
description: How the AI of IARG-OS works and how to extend it - AIClient (ai.cfg settings, OpenAI-compatible chat request), Net (HTTP over Wifi0 with callbacks, cancel and timeout), Json, the AI chat app and its saved session, the ask/do commands that let the AI suggest a CLI command, UTF-8/glyph encoding, error messages, and recipes for other providers, prompts and new network features. Use when changing AIClient.lua, AIChat.lua, Net.lua, Json.lua, the ask/do/weather/wget commands or adding any network/AI feature.
---

# IA y red de IARG-OS

## Capas
| Módulo | Qué hace |
|---|---|
| `Scripts/Core/Net.lua` | `Net:Get(url, cb)`, `Net:Post(url, headers, body, cb)` → handle. `cb(text, err, status, errBody)`: `text` es `nil` si hay `err`. `Net:Cancel(handle)`, `Net:IsBusy()`, `Net:Problem()`, `Net:Escape(texto)` para URLs. Tiempo límite: 40 s. |
| `Scripts/Core/Json.lua` | `Json:Decode(texto)` → valor o `nil, error`. `Json:Quote(s)` → string JSON con comillas. |
| `Scripts/Core/AIClient.lua` | `Config()`, `Chat(system, messages, cb)` → handle, `ToScreen(texto)` (quita markdown y pasa a glifos). |
| `Scripts/Apps/AIChat.lua` | La app de chat (`run ai`). |
| `ask` y `do` en `Scripts/Shell/Commands.lua` | Preguntar desde el CLI y ejecutar lo sugerido. |

`IARG-OS.lua` pasa **todas** las respuestas del Wifi (`eventChannel2`) a `Net:HandleEvent` y llama a `Net:Update(dt)` cada tick. Ninguna app toca `Wifi0` directamente.

## Configuración (`~/ai.cfg`)
```
apikey=gsk_xxx
model=llama-3.3-70b-versatile
url=https://api.groq.com/openai/v1/chat/completions
system=prompt de sistema opcional (solo para el chat)
```
Solo hace falta `apikey`; el resto tiene esos valores por defecto (Groq, `console.groq.com`). Vale cualquier API **compatible con OpenAI**: OpenAI, OpenRouter, Groq o un servidor local si el juego llega a él. Se lee en cada petición, así que los cambios se aplican sin reiniciar.
- La API de Anthropic **no** es compatible tal cual (`x-api-key`, `anthropic-version` y otra respuesta). Haría falta una clave `provider=` y una rama en `AIClient:Chat`; antes, consulta la skill `claude-api`.
- **La key es un secreto y vive en la FlashMemory.** Nunca en el código, en el repo ni en un `log`. Si el usuario publica el gadget con la memoria llena, la key se va con él.

## El chat
- `_history` guarda `{role, content}` en **UTF-8**, hasta `MAX_HISTORY` = 20 mensajes. El texto escrito pasa por `Utils:ToUTF8`; al pintar, `Utils:FixEncoding` o `AIClient:ToScreen`.
- La sesión se guarda en el nodo oculto `__aichat_session__` tras cada respuesta y con Ctrl+L (formato: skill `iarg-vfs`).
- Cerrar la app o Ctrl+C cancela la petición. `_session` descarta respuestas de un chat anterior.
- Si falla, la pregunta vuelve al campo de texto para reenviarla con Enter.
- El prompt de sistema es `system=` de `ai.cfg` o `DEFAULT_SYSTEM`. No se guarda ni se pinta.

## La IA que actúa sobre el sistema (`ask` / `do`)
`ask <pregunta>` manda la lista de comandos en el prompt (`ASK_SYSTEM`). Si la respuesta trae una línea `CMD: …`, la enseña como sugerencia y **solo se ejecuta si el usuario escribe `do`**. Mantén esa confirmación: la respuesta viene de fuera y puede contener un `rm` o un `format`. También acepta tuberías: `cat notas.txt | ask resume esto`.

## Un comando nuevo con red
```lua
Commands:Add("ip", "net", "ip", "Show the public IP address", function(ctx)
    local done = ctx:Defer()
    Net:Get("https://api.ipify.org", function(text, err)
        if err then ctx:Err(err) else ctx:Out(Utils:FixEncoding(text)) end
        done()                     -- siempre, también con error
    end)
end)
```
`weather` y `wget` son ejemplos completos. En una app, guarda el handle y cancélalo en `OnClose`.

## Probar
- `python tools/test/run.py` cubre red y chat con respuestas simuladas, no con la red real.
- In-game: `edit ~/ai.cfg`, escribe `apikey=...`, Ctrl+S, Esc. Luego `ask how do I copy a file` y `run ai`.
- Errores esperados: `No API key…`, `HTTP 401: invalid API key`, `HTTP 429: rate limit…`, `network permission denied by the player`, `no answer after 40 seconds`.

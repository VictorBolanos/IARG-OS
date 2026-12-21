---
name: iarg-ai
description: How the IARG-OS AI chat works and how to extend it - Wifi0 WebCustomRequest and WifiWebResponseEvent flow, ai.cfg (apikey/model/url), OpenAI-compatible request body built by hand, hand-written JSON string reader, UTF-8/glyph encoding, system prompt, 20-message session history saved to flash, error codes, and recipes for system prompts, history limits, other providers (Groq, OpenAI, OpenRouter, local) and letting the AI act on the OS (commands, files). Use when changing AIChat.lua or adding any network/AI feature.
---

# IA del sistema (`Scripts/Apps/AIChat.lua`)

## Flujo
1. `run ai` → `AIChat:Init(video, font, theme, wifi, onClose)`. Lee `ai.cfg` de la raíz del VFS y restaura la sesión (`__aichat_session__`).
2. Enter → `sendMessage(texto)`: añade `{role="user"}` a `_history`, guarda la sesión y lanza
   `_pending = wifi:WebCustomRequest(_url, "POST", {Authorization="Bearer "..key}, "application/json", buildBody())`.
3. `IARG-OS.lua` recibe `WifiWebResponseEvent` en `eventChannel2` y siempre llama a `AIChat:HandleWifiEvent(event)`.
4. Comprueba `RequestHandle == _pending`, `IsError` y `ResponseCode` (401 key mala, 429 límite) → `parseBody(event.Text)` → añade `{role="assistant"}` y lo pinta.

Si cierras la app con una petición en marcha, la respuesta se guarda igual en la sesión; pero si vuelves a abrirla antes de que llegue, `Init` reinicia `_pending` y se descarta.

## Configuración (`ai.cfg`)
```
apikey=gsk_xxx
model=llama-3.3-70b-versatile
url=https://api.groq.com/openai/v1/chat/completions
system=prompt de sistema opcional
```
Por defecto: Groq (gratis, `console.groq.com`) y `llama-3.3-70b-versatile`. Vale cualquier API **compatible con OpenAI** (`/v1/chat/completions` con `Authorization: Bearer`): OpenAI, OpenRouter, Groq, o un servidor local (LM Studio, Ollama con su endpoint OpenAI) si el juego llega a él.
- La API de Anthropic **no** es compatible tal cual (usa `x-api-key`, `anthropic-version` y otro formato de respuesta). Para soportarla, añade una clave `provider=` en `ai.cfg` y ramas en `buildBody`, en las cabeceras y en `parseBody`. Antes, consulta la skill `claude-api` para los modelos y el formato actuales.
- **La key vive en la FlashMemory del gadget.** Nunca la pongas en el código ni en el repo, ni la imprimas con `log`.

## Petición y respuesta (JSON a mano)
- No hay librería JSON. `jsonStr(s)` escapa `\`, `"`, `\n`, `\r` y `\t`; `buildBody()` monta `{"model":…,"messages":[system, …historial],"max_tokens":1024}`. El historial se recorta a `MAX_HISTORY` = 20 mensajes (`trimHistory`).
- `readJsonString` lee un string JSON carácter a carácter (`\\`, `\"`, `\n`… y `\uXXXX` → UTF-8 con `utf8char`). `jsonField(body, key, from)` lo usa: `parseBody` busca `"content"` después de `"choices"` y, si no lo hay, el `"message"` del error. `apiError` saca el mensaje de un cuerpo no-200.
- **Codificación:** el historial va en UTF-8. El texto del usuario pasa por `Utils:ToUTF8` (glifos 127–130 de ñ Ñ ¿ ¡ → UTF-8) y, para pintar, `Utils:FixEncoding` hace UTF-8 → glifos (tildes → letra sin tilde, lo desconocido → `?`). Luego `stripMarkdown` quita `**`, `*`, `` ` ``, `#` y viñetas, porque la pantalla solo pinta texto plano.

## Recetas
- **Prompt de sistema:** ya existe. `_system` sale de `system=` en `ai.cfg` (con `\n` como salto) o de `DEFAULT_SYSTEM` (breve, texto plano, idioma del usuario). Va en el body, no en `_history`: ni se guarda ni se pinta. La pantalla tiene 84 columnas y unas 18 líneas de chat.
- **Persistencia:** `saveSession(true)` llama a `SaveSystem:Save(OSConfig)`, tras cada respuesta y con Ctrl+L. Al enviar se usa `saveSession(false)` (solo actualiza el nodo).
- **IA que actúa sobre el SO:** para que la IA cree archivos o ejecute comandos, define en el prompt de sistema un formato de acción (por ejemplo, una línea `@cmd mkdir notas`), detéctalo en la respuesta y ejecútalo con `CLI:_execute(...)`. Pide confirmación al usuario antes de cualquier `rm` y muestra lo que se ejecutó.
- **Otras apps con red:** la misma estructura (guardar el handle, comparar `RequestHandle`, comprobar `IsError` y `ResponseCode`), y registra la app en `eventChannel2` de `IARG-OS.lua`.

## Probar in-game
1. `touch ai.cfg`, `run textpad ai.cfg`, escribe `apikey=...`, guarda (Ctrl+S) y sal.
2. `run ai`: debe salir `model: ...` y `Ready.`. Escribe algo y Enter: sale `Waiting...` y luego la respuesta.
3. Sin permiso de red sale `Network permission denied.`; con la key mala, `HTTP 401`.

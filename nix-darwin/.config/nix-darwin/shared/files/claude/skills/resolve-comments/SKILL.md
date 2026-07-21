---
name: resolve-comments
description: Resuelve los comentarios dejados por el usuario en una sesión de Hunk. Usa esta skill cuando el usuario diga cosas como "resuelve los comentarios", "aplica los cambios del review", "arregla lo que marqué", "atiende los comments", "resuelve lo que dejé en hunk", o cualquier variación. Requiere que la skill hunk-review esté cargada — si no lo está, ejecuta `hunk skill path` para localizarla y cárgala antes de continuar.
---

# Resolve Comments

Lee los comentarios de revisión de una sesión de Hunk y actúa sobre cada uno. Presupone que ya tienes cargada la skill `hunk-review` y sabes usar `hunk session *`. Si no la tienes, ejecuta `hunk skill path`, lee el SKILL.md que te devuelva, y luego vuelve aquí.

## Flujo

1. **Listar comentarios**: `hunk session comment list --repo . --type user --json`
2. **Obtener contexto**: `hunk session review --repo . --json` para la estructura general. Pide `--include-patch` solo para los ficheros que necesites leer.
3. **Procesar cada comentario** según su tipo (ver abajo).
4. **Responder**: tras actuar sobre un comentario, añade un comentario de agente en la misma línea explicando brevemente qué se hizo. Nunca borres el comentario original — la trazabilidad es clave.
5. **Recargar**: `hunk session reload --repo . -- diff` para que el usuario vea el estado actualizado.
6. **Resumir**: cuántos resueltos, qué ficheros tocados, qué queda pendiente y por qué.

## Tipos de comentario

Cada comentario del usuario cae en una de estas categorías. Identifícala antes de actuar.

### Instrucción directa

El comentario pide un cambio concreto: "renombrar a X", "eliminar este console.log", "mover esto arriba", "añadir validación de null".

→ Aplica el cambio en el fichero fuente. Responde con un comentario de agente breve indicando qué se hizo (ej: `✅ Renombrado a formatCurrency`). No borres el comentario original.

### Pregunta

El comentario es una duda: "¿esto es necesario?", "¿por qué se hace así?", "¿debería cambiar esto?", "¿qué pasa si el input es null?".

→ **No implementes nada.** Responde la pregunta con un comentario de agente que aporte contexto, y deja el comentario original del usuario intacto para que lo revise. Usa `comment add --author agent` en la misma línea para que aparezca junto a la pregunta.

### Señalamiento de problema

El comentario marca un problema sin dar solución explícita: "esto puede dar race condition", "aquí falta manejo de errores", "esto es un code smell".

→ Propón una solución concreta con un comentario de agente. Si la solución es obvia y de bajo riesgo (eliminar código muerto, añadir un early return), aplícala y responde indicando qué se hizo. Si requiere decisión de diseño, solo comenta tu propuesta y deja que el usuario decida.

## Patrón de respuesta

Nunca borres comentarios del usuario (`comment rm`). Siempre responde con `comment add --author agent` en la misma línea del comentario original. Así el usuario ve su nota y la resolución juntas en Hunk.

```bash
# El usuario dejó "Renombrar a formatCurrency" en src/utils.ts:42
# Tras aplicar el cambio:
hunk session comment add --repo . --file src/utils.ts --new-line 42 --author agent --summary "✅ Renombrado a formatCurrency"
```

Mantén las respuestas breves — una línea. Usa estos prefijos como guía:

- `✅ ...` para cambios aplicados (ej: `✅ console.log eliminado`)
- `💬 ...` para respuestas a preguntas (ej: `💬 Sí, es necesario porque X valida el input antes del dispatch`)
- `💡 ...` para propuestas sin implementar (ej: `💡 Sugiero envolver en try/catch — ¿procedo?`)

## Cuándo pedir confirmación

No preguntes para cambios mecánicos (typos, imports sin usar, console.logs, renombrados explícitos). Pregunta cuando:

- El cambio toca lógica de negocio.
- El comentario admite varias interpretaciones.
- El refactor afecta a ficheros fuera del diff.
- No tienes claro si es instrucción o reflexión en voz alta.

En estos casos, navega hasta el comentario para que el usuario lo vea en contexto y pregunta cómo proceder.

## Líneas desplazadas

Si ya has editado un fichero y las líneas se han movido respecto al diff original, busca por contenido circundante en lugar de confiar ciegamente en el número de línea del comentario.

## Formato del resumen final

Sé conciso. Ejemplo:

> Resueltos 4 de 6 comentarios.
> - `src/utils.ts`: renombrado `fmt` → `formatCurrency`, eliminado console.log.
> - `src/App.tsx`: añadido early return para null check.
> Pendientes 2:
> - `README.md:7`: respondida tu pregunta sobre la versión mínima (revisa el comentario).
> - `src/api.ts:45`: necesito tu decisión sobre el manejo del retry.

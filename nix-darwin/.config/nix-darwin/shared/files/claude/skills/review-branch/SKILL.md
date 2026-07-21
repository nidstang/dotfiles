---
name: review-branch
description: Revisa los cambios de la rama actual contra su rama origen usando Hunk dentro de herdr. Abre un pane vertical con la sesión de Hunk y deja comentarios de revisión centrados en seguridad (XSS), escalabilidad, arquitectura y decisiones de diseño. Usa esta skill cuando el usuario diga cosas como "revisa la rama", "review branch", "revisa los cambios", "hazme un code review", "revisa lo que llevo", o cualquier variación. Requiere herdr (HERDR_ENV=1) y las skills hunk-review y herdr cargadas — si no lo están, localízalas antes de continuar.
---

# Review Branch

Revisa todos los commits de la rama actual contra la rama origen, abriendo Hunk en un pane vertical de herdr para que el usuario vea los comentarios en tiempo real.

Presupone que tienes cargadas las skills `hunk-review` y `herdr`. Si no las tienes:
- Hunk: ejecuta `hunk skill path`, lee el SKILL.md que devuelva.
- Herdr: comprueba que `HERDR_ENV=1` está en el entorno y que conoces los comandos de `herdr pane`.

## Flujo

### 1. Determinar la rama base

El remote siempre es `origin`. La rama base será `develop` o `master` dependiendo de dónde se creó la rama. Para detectarlo, compara los merge-base: el más reciente (descendiente del otro) es la base real.

```bash
MB_DEVELOP=$(git merge-base origin/develop HEAD 2>/dev/null)
MB_MASTER=$(git merge-base origin/master HEAD 2>/dev/null)

if [ -n "$MB_DEVELOP" ] && [ -n "$MB_MASTER" ]; then
  # Si el merge-base de develop es descendiente del de master,
  # la rama salió de develop
  if git merge-base --is-ancestor "$MB_MASTER" "$MB_DEVELOP" 2>/dev/null; then
    BASE="origin/develop"
    MERGE_BASE="$MB_DEVELOP"
  else
    BASE="origin/master"
    MERGE_BASE="$MB_MASTER"
  fi
elif [ -n "$MB_DEVELOP" ]; then
  BASE="origin/develop"
  MERGE_BASE="$MB_DEVELOP"
elif [ -n "$MB_MASTER" ]; then
  BASE="origin/master"
  MERGE_BASE="$MB_MASTER"
fi
```

Si el usuario proporciona la rama base explícitamente (ej: "revisa la rama contra develop"), úsala directamente sin detectar. Si la detección falla (ningún merge-base encontrado), pregunta: "¿Contra qué rama quieres comparar, develop o master?"

Antes de empezar, confirma brevemente al usuario: "Revisando `<rama>` contra `<BASE>` (<N> commits)." para que pueda corregir si la detección no es la esperada.

### 2. Abrir Hunk en un pane vertical de herdr

```bash
# Identificar tu pane actual
MY_PANE=$(herdr pane list | python3 -c 'import sys,json; panes=json.load(sys.stdin)["result"]["panes"]; print(next(p["pane_id"] for p in panes if p.get("focused")))')

# Abrir pane vertical a la derecha sin mover el foco
NEW_PANE=$(herdr pane split "$MY_PANE" --direction right --no-focus | python3 -c 'import sys,json; print(json.load(sys.stdin)["result"]["pane"]["pane_id"])')

# Lanzar hunk con el diff completo de la rama
herdr pane run "$NEW_PANE" "hunk diff ${MERGE_BASE}..HEAD"
```

### 3. Esperar a que la sesión de Hunk se registre

```bash
# Dar tiempo a que hunk arranque y se registre en el daemon
herdr wait output "$NEW_PANE" --match "hunk" --timeout 10000 2>/dev/null || sleep 2

# Verificar que la sesión existe
hunk session list
```

Si `hunk session list` no devuelve sesiones tras unos segundos, puede que el daemon de hunk no esté accesible. Reintenta o informa al usuario.

### 4. Revisar el código

```bash
# Obtener estructura del review
hunk session review --repo . --json
```

Pide `--include-patch` fichero a fichero, no de golpe. Lee cada fichero con cambios relevantes y analiza según los criterios de revisión (ver abajo).

### 5. Dejar comentarios

Usa `comment apply` con un batch JSON por stdin para dejar todos los comentarios de una vez. Esto es más eficiente que múltiples `comment add`.

```bash
printf '%s\n' '{"comments":[
  {"filePath":"src/api/handler.ts","newLine":45,"summary":"⚠️ XSS: este valor de usuario se inyecta sin sanitizar en el DOM via innerHTML","rationale":"Usar DOMPurify.sanitize() o textContent en lugar de innerHTML"},
  {"filePath":"src/db/queries.ts","newLine":112,"summary":"📐 Escala: esta query hace N+1 — va a degradar con volumen","rationale":"Considerar un JOIN o batch query"}
]}' | hunk session comment apply --repo . --stdin --focus
```

### 6. Informar al usuario

Tras dejar los comentarios, avisa al usuario de que puede revisarlos en el pane de Hunk. Presenta un resumen breve en el chat:

- Cuántos comentarios dejaste.
- Distribución por categoría (seguridad, escala, arquitectura, decisiones).
- Los hallazgos más críticos destacados.
- Indica que puede navegar entre comentarios con las teclas de Hunk o que tú puedes hacerlo con `navigate --next-comment`.

## Criterios de revisión

Céntrate exclusivamente en estos cuatro ejes. No comentes estilo, formato, naming trivial ni cosas que un linter ya cubre.

### 🔒 Seguridad (prioridad alta)

Busca activamente estos patrones:

- **XSS**: `innerHTML`, `dangerouslySetInnerHTML`, `document.write`, `eval()`, interpolación de datos de usuario en templates sin escape, `v-html` en Vue, `[innerHTML]` en Angular. Comprueba si se sanitiza con DOMPurify o equivalente.
- **Inyección**: concatenación de strings en queries SQL, comandos shell, URLs. Busca template literals con variables de usuario sin validar.
- **Secretos**: tokens, API keys, contraseñas en código, `.env` commiteados.
- **CSRF/auth**: endpoints sin protección, tokens en query params, cookies sin flags `HttpOnly`/`Secure`/`SameSite`.
- **Dependencias**: imports de paquetes nuevos sin verificar, `postinstall` scripts, CDN sin SRI.

### 📐 Escalabilidad

- Queries N+1, falta de paginación, carga de colecciones enteras en memoria.
- Operaciones O(n²) o peor sobre datos que pueden crecer.
- Falta de índices implícita (nuevos campos de filtrado/ordenación sin migración de índice).
- Cache invalidation incorrecta o ausente.
- Llamadas síncronas a servicios externos en hot paths.

### 🏗️ Arquitectura

- Acoplamiento entre capas (UI accediendo directamente a DB, lógica de negocio en componentes de presentación).
- Violaciones del patrón establecido en el proyecto (si puedes inferirlo del código circundante).
- Duplicación de responsabilidades entre módulos.
- Abstracciones prematuras o insuficientes.
- Efectos secundarios ocultos (mutaciones globales, singletons con estado).

### 🧭 Decisiones

- Alternativas no consideradas donde la elección tiene trade-offs significativos.
- Deuda técnica introducida conscientemente sin documentar (falta de TODO/FIXME con contexto).
- Cambios que complican futuros cambios previsibles.
- Inconsistencias con decisiones anteriores del proyecto.

## Formato de los comentarios

Cada comentario debe ser accionable y autocontenido. El usuario va a leerlos en Hunk sin más contexto.

Estructura: `[emoji categoría] Título breve del hallazgo`

El `--rationale` complementa con el porqué y una sugerencia concreta de solución.

Prefijos:
- `🔒` seguridad
- `📐` escala
- `🏗️` arquitectura
- `🧭` decisión

Severidad en el título cuando sea crítico: `🔒 CRÍTICO: ...` para cosas que deben arreglarse antes de mergear.

**Ejemplo bueno:**
```
--summary "🔒 CRÍTICO: XSS — datos de usuario en dangerouslySetInnerHTML sin sanitizar"
--rationale "propertyDescription viene de la API sin sanitizar. Usar DOMPurify.sanitize(propertyDescription) antes de pasarlo al componente. Ver Text component como referencia."
```

**Ejemplo malo:**
```
--summary "Esto podría ser un problema de seguridad"
```

## Qué NO comentar

- Formato de código, estilo, indentación (eso es trabajo del linter/prettier).
- Naming de variables salvo que cause confusión real.
- Cosas que ya están cubiertas por TypeScript o ESLint.
- Complejidad ciclomática o métricas abstractas sin impacto concreto.
- "Esto se podría hacer mejor" sin explicar cómo y por qué importa.

## Notas

- Si la rama tiene muchos ficheros cambiados (>20), prioriza los que tengan lógica de negocio, API, o manejo de datos de usuario. Ficheros de config, tests, y assets estáticos se revisan al final o se omiten.
- Si encuentras un patrón problemático que se repite en varios ficheros, deja un solo comentario detallado en la primera ocurrencia y menciona los demás ficheros afectados en el rationale. No spamees el mismo comentario 10 veces.
- Cuando no encuentres nada relevante que comentar, dilo — un review vacío es un buen resultado.

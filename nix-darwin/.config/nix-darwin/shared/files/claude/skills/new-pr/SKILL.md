---
name: new-pr
description: >
  Crea un Pull Request en Bitbucket desde la rama actual usando TWG CLI,
  generando automáticamente una descripción útil para revisores a partir del
  contexto de la sesión del agente. Usa esta skill cuando el usuario diga
  "crea un PR", "abre PR", "new PR", "sube PR", "pull request", o cualquier
  variante que implique crear un pull request con descripción generada.
  También se activa con "/new-pr". No usar para PRs que ya existen ni para
  revisión de PRs ajenos.
---

# new-pr — Crear Pull Request con descripción generada

Skill para crear un PR en Bitbucket usando TWG CLI. Genera una descripción
concisa y orientada a revisores a partir del trabajo realizado en la sesión.

## Requisitos previos

- TWG CLI instalado y autenticado (`twg` disponible en PATH)
- Estar dentro de un repositorio git con una rama de trabajo (no `master`/`main`)
- El agente debe tener contexto de la sesión sobre qué se ha implementado

## Flujo de ejecución

### 1. Recopilar información del entorno

```bash
# Rama actual
git branch --show-current

# Repositorio y proyecto (para TWG)
git remote get-url origin
```

Validaciones antes de continuar:
- La rama NO puede ser `master`, `main`, ni `develop`. Si lo es, abortar con
  mensaje claro: _"Estás en la rama principal. Cámbiate a tu rama de trabajo."_
- Debe haber al menos un commit por delante de la rama base.

### 2. Determinar la rama destino

Por defecto usar `master`. Si el usuario indica otra rama destino, usar esa.

### 3. Descubrir el comando TWG para crear PRs

Ejecutar:

```bash
twg help describe "bitbucket pullrequest create"
```

Esto devuelve el contrato JSON con los argumentos exactos. Leer la respuesta
y adaptar la llamada. Si el comando no se encuentra con esa ruta, probar:

```bash
twg help describe "bitbucket pr create"
```

Y si tampoco:

```bash
twg help describe "bitbucket"
```

para navegar el namespace hasta encontrar el subcomando de creación de PRs.

### 4. Generar la descripción del PR

La descripción se construye en **Markdown** con esta estructura exacta:

```markdown
Ticket: <url del ticket de jira>

## Qué se ha hecho

<Resumen breve de los cambios implementados. 2-4 frases máximo.
Lista corta de puntos clave si hay varios cambios, sin repetir el título.>

## Por qué se ha hecho

<Motivación del cambio. Referencia al ticket de Jira si existe.
1-2 frases, sin justificaciones extensas.>

## Cómo se puede probar

<Pasos concretos para que el revisor pueda verificar los cambios.
Incluir comandos, URLs, o escenarios específicos.>

---

📋 [Plan original en Claude](URL_DE_LA_CONVERSACION)
```

#### Reglas para la descripción

- **Ir al grano.** Nada de introducciones, contexto histórico ni párrafos
  explicativos. Los revisores quieren saber qué, por qué y cómo probar.
- **No volcar el plan completo.** La descripción NO es un copy-paste del plan
  de implementación. Es un resumen ejecutivo para quien va a revisar el código.
- **Lenguaje técnico directo.** Sin rodeos ni formalidades innecesarias.
  Escribir como se habla en una revisión de código entre compañeros.
- **Bullet points solo si hay varios cambios.** Si es un solo cambio, una
  frase basta. No inflar con listas artificiales.
- **Sección de testing concreta.** No vale "probar que funciona". Dar pasos
  reales: qué ejecutar, qué URL abrir, qué comprobar visualmente.
- **La URL de Claude es obligatoria.** Es el enlace para que el revisor pueda
  alimentar el contexto de su agente con el plan original.

#### Obtener la URL de la conversación

El agente debe preguntar al usuario la URL de la conversación de Claude si no
la tiene. Formato esperado: `https://claude.ai/chat/<id>`.

Si el usuario no la proporciona, dejar el placeholder `[URL_PENDIENTE]` y
avisar de que la añada manualmente antes de pedir revisión.

### 5. Generar el título del PR

Formato: `[TICKET-ID] Descripción corta del cambio`

- Si hay un ticket de Jira asociado (visible en la rama o mencionado en la
  sesión), incluirlo como prefijo entre corchetes.
- Si no hay ticket, omitir el prefijo.
- El título debe ser descriptivo en una línea (~60-80 caracteres).

### 6. Crear el PR con TWG

Usar el comando descubierto en el paso 3 con los argumentos necesarios:
título, descripción, rama origen, rama destino, y repositorio.

Tras la creación, mostrar al usuario:
- URL del PR creado
- Título y rama destino
- Confirmación de que la descripción se ha aplicado correctamente

### 7. Post-creación (opcional)

Si el usuario lo pide, el agente puede:
- Añadir reviewers al PR
- Vincular el PR a un ticket de Jira
- Ejecutar `twg help describe "bitbucket pullrequest update"` para modificarlo

## Ejemplo de descripción generada

```markdown
## Qué se ha hecho

Añadido lazy loading de DOMPurify en el componente `Text` de
`@idealista/components`. La dependencia se importa dinámicamente solo cuando
el componente recibe HTML, evitando el coste en bundles que no lo usan.

## Por qué se ha hecho

[DARE-412] Auditoría XSS del componente Text. DOMPurify necesita estar
disponible como dependencia regular (no peer) pero sin penalizar el bundle
de consumidores que solo usan texto plano.

## Cómo se puede probar

1. `pnpm build` en `@idealista/components` — verificar que compila sin errores
2. En Storybook (`pnpm storybook`), abrir la story `Text/WithHTML`
3. Inspeccionar Network tab: el chunk de DOMPurify solo carga en esa story
4. Probar con input `<img onerror=alert(1)>` — debe sanitizarse

---

📋 [Plan original en Claude](https://claude.ai/chat/abc123-ejemplo)
```

## Errores comunes

- **TWG no autenticado**: si `twg` falla con error de auth, indicar al usuario
  que ejecute `twg auth login`.
- **Rama sin push**: si la rama local no está pusheada, hacer `git push -u
  origin <rama>` antes de crear el PR.
- **Conflictos con destino**: TWG puede rechazar si hay conflictos. Informar
  al usuario y sugerir rebase/merge.

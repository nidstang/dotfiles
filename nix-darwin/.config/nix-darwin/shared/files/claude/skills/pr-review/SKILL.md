---
name: pr-review
description: Revisa un Pull Request de GitHub o Bitbucket buscando complejidad, bugs y problemas de escala, y deja los comentarios en una sesión de tuicr abierta en un pane de Rex a la derecha. Resuelve también las dudas concretas que el usuario pase. Usar con "/pr-review <ID> [dudas]", o cuando el usuario diga "revisa el PR 123", "haz review del PR" o similar.
---

# PR review con tuicr en Rex

Haz una review de los cambios de esta rama, mirando **complejidad, bugs y problemas de escala**. Deja los comentarios en una sesión de tuicr abierta en un pane de Rex a la derecha. Además, resuelve durante la review las dudas que el usuario haya pasado.

## Argumentos

`/pr-review <ID> [dudas…]`
- `ID`: número del PR en el repo actual (GitHub o Bitbucket, según el remote `origin`).
- Lo que venga detrás de `Dudas:` (o todo lo que siga al ID) son preguntas del usuario que tienes que responder durante la review. Puede venir vacío.

Si no hay ID, pídelo.

## 1. Pon el worktree en la rama del PR

Estás en un worktree aislado (`.claude/worktrees/pr-<ID>`). Mira `git remote get-url origin` para saber la forja y sitúate en la cabeza del PR:

**GitHub** (`github.com`):
```bash
gh pr view <ID> --json title,body,headRefName,baseRefName,author,url
gh pr checkout <ID> --detach        # funciona también con PRs de forks
git fetch origin <baseRefName>
MERGE_BASE=$(git merge-base origin/<baseRefName> HEAD)
```

**Bitbucket** (`bitbucket.org`):
```bash
twg bb prs get <ID> -o json --output-summary none   # sourceBranch / destinationBranch, título, descripción
git fetch origin <sourceBranch> <destinationBranch>
git checkout --detach origin/<sourceBranch>
MERGE_BASE=$(git merge-base origin/<destinationBranch> HEAD)
```

Si los nombres de campo del JSON no coinciden, inspecciónalo y adáptate. Confirma en una línea: «Revisando PR #<ID> `<source>` → `<destination>` (<N> commits)».

Lee el título y la descripción del PR: dan la intención del cambio y ayudan a detectar desviaciones.

## 2. Abre tuicr en un pane de Rex a la derecha

```bash
rex split -b "$REX_BLOCK" --split right --focus=false --cwd "$PWD" \
  --label "tuicr PR-<ID>" -- tuicr -r "$MERGE_BASE..HEAD"
```

Espera unos segundos y busca la sesión activa:

```bash
tuicr review list --repo "$PWD"
```

Quédate con el `slug` de la sesión con `"active": true` de este checkout. Si no aparece tras ~10 s, reinténtalo; si sigue sin aparecer, avisa al usuario. Si `REX_BLOCK` no está definido (no estás en Rex), pide al usuario que abra `tuicr -r "$MERGE_BASE..HEAD"` él mismo.

## 3. Revisa

Recorre el diff `git diff $MERGE_BASE..HEAD` fichero a fichero. Lee el código que rodea a cada cambio cuando haga falta para entenderlo (llamadores, tipos, tests). Céntrate en:

- **🐛 Bugs**: lógica incorrecta, casos límite (null/vacío/0/negativos), errores no manejados, condiciones de carrera, estados inconsistentes, regresiones en llamadores, contratos rotos.
- **🧩 Complejidad**: código más enrevesado de lo necesario, abstracciones que no se ganan su sitio, duplicación, funciones que hacen demasiado, acoplamiento que dificulta cambios previsibles. Propón la alternativa simple.
- **📐 Escala**: N+1, falta de paginación, colecciones enteras en memoria, O(n²) sobre datos que crecen, llamadas síncronas en hot paths, caché ausente o mal invalidada, índices que faltan.

No comentes estilo, formato ni naming trivial, ni lo que ya cubren linter o tipos. Un patrón repetido: un solo comentario en la primera aparición mencionando el resto de ficheros.

## 4. Resuelve las dudas del usuario

Cada duda que te hayan pasado se responde **investigando el código**, no de memoria. Deja la respuesta como comentario en tuicr en el punto del diff más relevante (`--type note`), o como comentario de review (sin `--target-file`) si no tiene un sitio concreto.

## 5. Deja los comentarios en tuicr

Este flujo autoriza a añadir comentarios del agente directamente. Uno por hallazgo:

```bash
tuicr review add --repo "$PWD" --session <slug> \
  --target-file <path> --line <n> [--end-line <m>] --side new \
  --type issue --username "Claude" \
  "🐛 Título breve del hallazgo. Por qué importa y sugerencia concreta."
```

- Prefijo por categoría: `🐛` bug, `🧩` complejidad, `📐` escala, `❓` respuesta a una duda.
- `CRÍTICO:` tras el emoji si debe arreglarse antes de mergear.
- `--type issue` para problemas, `suggestion` para mejoras opcionales, `note` para respuestas a dudas.
- `--side old` solo para líneas eliminadas.
- Cada comentario autocontenido: el usuario lo lee en tuicr sin más contexto.

Termina con un comentario de review (sin `--target-file`) que resuma el veredicto.

## 6. Resume en el chat

Breve: nº de comentarios por categoría, los hallazgos críticos, y la respuesta corta a cada duda. Si no encuentras nada relevante, dilo: una review vacía es un buen resultado.

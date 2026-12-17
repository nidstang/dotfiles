local function trim(value)
  return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function path_basename(path)
  return path:match("([^/]+)$") or path
end

local rex_cli = "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"

rex.action{
  name = "project_sessionizer",
  title = "Open Project Session…",
  description = "Choose a directory, then switch to its Rex session or create it.",
  category = "Session",
  keywords = "project session workspace fzf tmux sessionizer",
  run = function(ctx, args)
    local home = os.getenv("HOME")
    local roots = {
      home,
      home .. "/workspace",
      home .. "/workspace/idealista/idealista-website",
    }

    local seen = {}
    local items = {}
    for _, root in ipairs(roots) do
      local result, err = rex.exec({
        "find", root, "-mindepth", "1", "-maxdepth", "1", "-type", "d",
      }, { timeout = 10 })
      if result == nil then error(err, 0) end
      if result.ok then
        for path in result.stdout:gmatch("[^\r\n]+") do
          path = trim(path)
          if path ~= "" and not seen[path] then
            seen[path] = true
            table.insert(items, {
              id = path,
              title = path_basename(path),
              subtitle = path:gsub("^" .. home, "~"),
              icon = "folder",
            })
          end
        end
      end
    end

    table.sort(items, function(a, b)
      return a.title:lower() < b.title:lower()
    end)

    local selected = rex.ui.pick{
      title = "Open project session",
      placeholder = "Filter projects",
      items = items,
    }
    if selected == nil then return end

    local label = path_basename(selected):gsub("%.", "_")
    local sessions, list_err = rex.exec({ rex_cli, "ls", "--json" }, { timeout = 10 })
    if sessions == nil then error(list_err, 0) end
    if not sessions.ok then error(sessions.stderr, 0) end

    local decoded = rex.json.decode(sessions.stdout)
    local session_id = nil
    for _, session in ipairs(decoded.sessions or {}) do
      if session.label == label then
        session_id = session.session_id
        break
      end
    end

    if session_id == nil then
      local created, create_err = rex.exec({
        rex_cli, "new", label, "--cwd", selected, "--json",
      }, { timeout = 10 })
      if created == nil then error(create_err, 0) end
      if not created.ok then error(created.stderr, 0) end
      session_id = rex.json.decode(created.stdout).session_id
    end

    rex.client.queue("session.select", { session_id = session_id })
  end,
}

rex.action{
  name = "toggle_session_terminal",
  title = "Toggle Session Terminal",
  description = "Show or hide a persistent floating terminal in the current session.",
  category = "Pane",
  keywords = "terminal floating persistent scratchpad session toggle",
  run = function(ctx, args)
    if ctx.session_id == nil then
      error("Rex did not provide the selected session", 0)
    end

    local view, view_err = rex.session.view{ session_id = ctx.session_id }
    if view == nil then error(view_err, 0) end

    local active_window_id = view.active_window_id
    local terminal_layer = nil
    for _, window in ipairs(view.windows or {}) do
      if window.window_id == active_window_id then
        for _, layer in ipairs(window.layers or {}) do
          if layer.kind == "floating" then
            for _, block in ipairs(layer.blocks or {}) do
              if block.label == "Session Terminal" then
                terminal_layer = layer
                break
              end
            end
          end
          if terminal_layer ~= nil then break end
        end
        break
      end
    end

    if terminal_layer == nil then
      local created, create_err = rex.session.new_layer{
        session_id = ctx.session_id,
        window_id = active_window_id,
        bounds = { 0.1, 0.1, 0.8, 0.8 },
        focus = true,
        layout = rex.layout.block{
          flavor = "com.superlogical.terminal.shell",
          label = "Session Terminal",
        },
      }
      if created == nil then error(create_err, 0) end
      return
    end

    local state = terminal_layer.state == "minimized" and "normal" or "minimized"
    local _, state_err = rex.session.set_layer_state{
      session_id = ctx.session_id,
      layer_id = terminal_layer.layer_id,
      state = state,
      focus = state == "normal",
    }
    if state_err ~= nil then error(state_err, 0) end
  end,
}

rex.action{
  name = "session_finder",
  title = "Find Active Session…",
  description = "Fuzzy-find active Rex sessions with a preview of their focused pane.",
  category = "Session",
  keywords = "session fuzzy finder preview switch fzf",
  run = function(ctx, args)
    local script = [=[
set -eu
REX="$1"
CLIENT="$2"

sessions="$("$REX" ls --json)"
selected="$({
  printf '%s' "$sessions" |
    jq -r '.sessions[] | [.session_id, .label] | @tsv'
} | fzf \
  --delimiter=$'\t' \
  --with-nth=2 \
  --prompt='Sessions > ' \
  --height=100% \
  --layout=reverse \
  --border=rounded \
  --preview-window='right,65%,wrap' \
  --preview='sid={1}; inspect="$("'"$REX"'" session inspect "$sid" --json)"; active="$(printf "%s" "$inspect" | jq -r .active_window_id)"; bid="$(printf "%s" "$inspect" | jq -r --arg active "$active" '\''first(.windows[] | select(.window_id == $active) | .focused_block_id) // empty'\'')"; if [ -n "$bid" ]; then "'"$REX"'" capture -s "$sid" -b "$bid" --trim --unwrap 2>/dev/null | tail -n 120; else printf "Session without an active terminal\n"; fi' \
  --preview-label=' Focused pane ' || true)"

[ -n "$selected" ] || exit 0
sid="${selected%%$'\t'*}"
"$REX" -C "$CLIENT" do session.select session_id="$sid"
]=]

    local layer, layer_err = rex.session.new_layer{
      bounds = { 0.08, 0.08, 0.84, 0.84 },
      focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell",
        label = "Session Finder",
        options = {
          command = { "/bin/bash", "-c", script, "session-finder", rex_cli, ctx.client_id },
          exit = { on_completion = true, quick_exit_threshold_ms = 0 },
        },
      },
    }
    if layer == nil then error(layer_err, 0) end
  end,
}

-- Run through a login shell so twg/git/jq get the user's PATH.
local function login_sh(script, timeout, ...)
  local result, err = rex.exec({ "/bin/zsh", "-lc", script, "rex-action", ... }, { timeout = timeout or 10 })
  if result == nil then error(err, 0) end
  return result
end

local function rex_cli_ok(argv)
  local cmd = { rex_cli }
  for _, a in ipairs(argv) do table.insert(cmd, a) end
  local result, err = rex.exec(cmd, { timeout = 10 })
  if result == nil then error(err, 0) end
  if not result.ok then error(result.stderr, 0) end
  return result
end

-- Main repo root of the block you launched from (also from inside a worktree).
local function origin_repo(ctx)
  if ctx.session_id == nil then
    error("Rex did not provide the selected session", 0)
  end
  local view, view_err = rex.session.view{ session_id = ctx.session_id }
  if view == nil then error(view_err, 0) end
  local origin_block = nil
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == view.active_window_id then
      origin_block = window.focused_block_id
    end
  end

  local origin_cwd = os.getenv("HOME")
  if origin_block ~= nil and origin_block ~= "" then
    local proc = rex.exec({ rex_cli, "block", "call", "-s", ctx.session_id, "--block", origin_block, "process" }, { timeout = 10 })
    if proc ~= nil and proc.ok then
      local decoded = rex.json.decode(proc.stdout) or {}
      local cwd = (decoded.foreground and decoded.foreground.cwd) or (decoded.child and decoded.child.cwd)
      if cwd ~= nil and cwd ~= "" then origin_cwd = cwd end
    end
  end

  local git = login_sh('git -C "$1" rev-parse --path-format=absolute --git-common-dir', 10, origin_cwd)
  if not git.ok then
    error(origin_cwd .. " no es un repo git: lanza la acción desde un pane dentro del repo.", 0)
  end
  return (trim(git.stdout):gsub("/[^/]+$", ""))
end

-- Focus the first window whose label starts with prefix. Returns true if found.
local function focus_window_with_prefix(session_id, prefix)
  local ls = rex_cli_ok({ "window", "ls", "-s", session_id, "--json" })
  for _, window in ipairs((rex.json.decode(ls.stdout) or {}).windows or {}) do
    if (window.label or ""):sub(1, #prefix) == prefix then
      rex_cli_ok({ "window", "focus", "-s", session_id, window.window_id })
      return true
    end
  end
  return false
end

local function open_window(session_id, label, cwd, command)
  local argv = { "window", "new", "-s", session_id, label, "--cwd", cwd, "--shell", "/bin/zsh", "--interactive", "--" }
  for _, a in ipairs(command) do table.insert(argv, a) end
  rex_cli_ok(argv)
end

rex.action{
  name = "jira_task",
  title = "Open Jira Task…",
  description = "Pick a Jira ticket and open or focus its window with a Claude session bound to it.",
  category = "Session",
  keywords = "jira ticket task claude worktree issue",
  run = function(ctx, args)
    local repo = origin_repo(ctx)

    local jql = os.getenv("REX_JIRA_JQL") or "assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC"
    local query = login_sh('twg jira workitem query --jql "$1" --limit 50 -o json --output-summary none', 60, jql)
    local items, summaries = {}, {}
    if query.ok then
      local decoded = rex.json.decode(query.stdout) or {}
      for _, issue in ipairs((decoded.data or {}).issues or {}) do
        summaries[issue.key] = issue.summary or ""
        table.insert(items, {
          id = issue.key,
          title = issue.key .. "  " .. (issue.summary or ""),
          subtitle = issue.issueType and issue.issueType.name or nil,
          detail = issue.status and issue.status.name or nil,
          icon = "tag",
        })
      end
    end

    local selected = rex.ui.pick{
      title = "Jira · " .. path_basename(repo),
      placeholder = "Filtra o escribe una KEY (p.ej. PLATFORM-123)",
      confirm = "Abrir",
      allow_other = true,
      items = items,
    }
    if selected == nil then return end

    local key
    if type(selected) == "table" then
      key = (selected.text or ""):upper():match("[A-Z][A-Z0-9]+%-%d+")
    else
      key = selected
    end
    if key == nil then return end

    if focus_window_with_prefix(ctx.session_id, key) then return end

    local label = key
    local summary = summaries[key]
    if summary ~= nil and summary ~= "" then
      label = key .. " · " .. summary:sub(1, 40)
    end
    open_window(ctx.session_id, label, repo, { os.getenv("HOME") .. "/.local/bin/claude-task", key })
  end,
}

-- "github" or "bitbucket", from the repo's origin remote.
local function repo_forge(repo)
  local r = login_sh('git -C "$1" remote get-url origin', 10, repo)
  local url = r.ok and trim(r.stdout) or ""
  if url:find("github.com", 1, true) then return "github" end
  if url:find("bitbucket.org", 1, true) then return "bitbucket" end
  error("origin de " .. repo .. " no es GitHub ni Bitbucket: " .. url, 0)
end

local function checks_label(failed, pending, total)
  if failed > 0 then return "✗ checks" end
  if pending > 0 then return "… checks" end
  if total > 0 then return "✓ checks" end
  return nil
end

local function pr_item(id, title, author, source, dest, draft, checks)
  local parts = { author or "?", (source or "?") .. " → " .. (dest or "?") }
  if draft then table.insert(parts, "draft")
  elseif checks ~= nil then table.insert(parts, checks) end
  return {
    id = id,
    title = title ~= nil and title ~= "" and title or ("#" .. id),
    subtitle = table.concat(parts, " · "),
    icon = "branch",
  }
end

-- Open PRs awaiting your review in repo, as pick items.
local function prs_to_review(repo, forge)
  local items = {}
  if forge == "github" then
    local r = login_sh(
      'cd "$1" && gh pr list --search "review-requested:@me" --state open --limit 50 ' ..
      '--json number,title,author,headRefName,baseRefName,isDraft,statusCheckRollup', 60, repo)
    if not r.ok then error("gh pr list: " .. trim(r.stderr .. r.stdout):sub(1, 300), 0) end
    for _, pr in ipairs(rex.json.decode(r.stdout) or {}) do
      local failed, pending, total = 0, 0, 0
      for _, c in ipairs(pr.statusCheckRollup or {}) do
        total = total + 1
        local result = c.conclusion or c.state or ""
        if result == "FAILURE" or result == "ERROR" or result == "TIMED_OUT" or result == "CANCELLED" or result == "ACTION_REQUIRED" then
          failed = failed + 1
        elseif (c.status ~= nil and c.status ~= "COMPLETED") or result == "PENDING" or result == "EXPECTED" then
          pending = pending + 1
        end
      end
      local author = pr.author or {}
      local name = (author.name ~= nil and author.name ~= "") and author.name or author.login
      table.insert(items, pr_item(tostring(pr.number), pr.title, name,
        pr.headRefName, pr.baseRefName, pr.isDraft, checks_label(failed, pending, total)))
    end
  else
    local r = login_sh(
      'cd "$1" && twg bb inbox --scope repo --role reviewer --state OPEN -n 50 -o json --output-summary none',
      60, repo)
    if not r.ok then error("twg bb inbox: " .. trim(r.stderr .. r.stdout):sub(1, 300), 0) end
    for _, pr in ipairs((rex.json.decode(r.stdout) or {}).items or {}) do
      local c = pr.summary and pr.summary.checks or {}
      table.insert(items, pr_item(tostring(pr.id), pr.title, (pr.author or {}).displayName,
        pr.sourceBranch, pr.destinationBranch, pr.draft,
        checks_label(c.failed or 0, c.inProgress or 0, c.total or 0)))
    end
  end
  return items
end

rex.action{
  name = "pr_review",
  title = "Review Pull Request…",
  description = "Pick a PR awaiting your review in this repo (GitHub or Bitbucket) and open a window where Claude reviews it with tuicr.",
  category = "Session",
  keywords = "pr pull request review github bitbucket claude tuicr worktree",
  run = function(ctx, args)
    local repo = origin_repo(ctx)
    local items = prs_to_review(repo, repo_forge(repo))
    local titles = {}
    for _, item in ipairs(items) do titles[item.id] = item.title end

    local selected = rex.ui.pick{
      title = "PRs por revisar · " .. path_basename(repo),
      placeholder = "Filtra o escribe un número de PR",
      confirm = "Revisar",
      allow_other = true,
      items = items,
    }
    if selected == nil then return end

    local id
    if type(selected) == "table" then
      id = (selected.text or ""):match("%d+")
    else
      id = selected
    end
    if id == nil then return end

    if focus_window_with_prefix(ctx.session_id, "PR-" .. id) then return end

    local questions = rex.ui.input{
      title = "Dudas a resolver en la review de #" .. id,
      placeholder = "Opcional: qué quieres que mire o te explique",
      confirm = "Empezar review",
    }
    if questions == nil then return end
    if type(questions) == "table" then questions = questions.text or "" end

    local label = "PR-" .. id
    local title = titles[id]
    if title ~= nil and title ~= "" then
      label = label .. " · " .. title:sub(1, 40)
    end
    open_window(ctx.session_id, label, repo,
      { os.getenv("HOME") .. "/.local/bin/claude-pr-review", id, trim(questions) })
  end,
}

rex.action{
  name = "pr_decision",
  title = "Approve / Request Changes on PR…",
  description = "From a PR-<id> window opened by pr_review, approve the PR or request changes (GitHub or Bitbucket).",
  category = "Session",
  keywords = "pr pull request approve request changes github bitbucket review",
  run = function(ctx, args)
    if ctx.session_id == nil then
      error("Rex did not provide the selected session", 0)
    end
    local view, view_err = rex.session.view{ session_id = ctx.session_id }
    if view == nil then error(view_err, 0) end

    local ls = rex_cli_ok({ "window", "ls", "-s", ctx.session_id, "--json" })
    local label = ""
    for _, window in ipairs((rex.json.decode(ls.stdout) or {}).windows or {}) do
      if window.window_id == view.active_window_id then label = window.label or "" end
    end
    local id = label:match("^PR%-(%d+)")
    if id == nil then
      error("Esta ventana no es de un PR (abre una con ctrl+a g).", 0)
    end
    local repo = origin_repo(ctx)
    local forge = repo_forge(repo)

    local items = {
      { id = "approve", title = "Aprobar", icon = "star" },
      { id = "request-changes", title = "Pedir cambios",
        subtitle = forge == "github" and "Con un comentario (obligatorio en GitHub)" or "Con un comentario opcional", icon = "tag" },
      { id = "comment", title = "Comentar", subtitle = "Comentario general en el PR", icon = "document" },
    }
    -- GitHub has no way to withdraw your own review.
    if forge == "bitbucket" then
      table.insert(items, { id = "unapprove", title = "Quitar aprobación", icon = "clock" })
      table.insert(items, { id = "remove-request-changes", title = "Quitar petición de cambios", icon = "clock" })
    end

    local choice = rex.ui.pick{ title = label, confirm = "Aplicar", items = items }
    if choice == nil then return end

    local function run(tool, ...)
      local r = login_sh('cd "$1" && shift && "$@"', 60, repo, tool, ...)
      if not r.ok then
        error(tool .. " " .. table.concat({ ... }, " "):sub(1, 80) .. ": " .. trim(r.stderr .. "\n" .. r.stdout):sub(1, 300), 0)
      end
    end

    local text = ""
    if choice == "request-changes" or choice == "comment" then
      local answer = rex.ui.input{
        title = (choice == "comment" and "Comentario en " or "Cambios que pides en ") .. "#" .. id,
        placeholder = (choice == "comment" or forge == "github") and "Texto del comentario" or "Opcional: qué hay que cambiar",
        confirm = choice == "comment" and "Comentar" or "Pedir cambios",
      }
      if answer == nil then return end
      if type(answer) == "table" then answer = answer.text or "" end
      text = trim(answer)
      if text == "" and (choice == "comment" or forge == "github") then
        error("Hace falta un comentario.", 0)
      end
    end

    if forge == "github" then
      local flag = ({ approve = "--approve", ["request-changes"] = "--request-changes", comment = "--comment" })[choice]
      if text ~= "" then run("gh", "pr", "review", id, flag, "--body", text)
      else run("gh", "pr", "review", id, flag) end
      return
    end

    if text ~= "" then run("twg", "bb", "prs", "comment", "create", "--pull-request", id, "--text", text) end
    if choice ~= "comment" then run("twg", "bb", "prs", choice, id) end
  end,
}

rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+a>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")

rex.mode("resize", { exclusive = true })
rex.bind("resize/enter", "client.mode.exit")
rex.bind("resize/escape", "client.mode.exit")

rex.mode("move", { exclusive = true })
rex.bind("move/enter", "client.mode.exit")
rex.bind("move/escape", "client.mode.exit")
rex.bind("move/h", "pane.move.left")
rex.bind("move/j", "pane.move.down")
rex.bind("move/k", "pane.move.up")
rex.bind("move/l", "pane.move.right")

rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("repeat/k", "pane.focus", { direction = "up" })
rex.bind("repeat/j", "pane.focus", { direction = "down" })
rex.bind("repeat/h", "pane.focus", { direction = "left" })
rex.bind("repeat/l", "pane.focus", { direction = "right" })
rex.bind("ctrl+a>shift+.", "pane.resize", { amount = 10, direction = "right" })
rex.bind("repeat/shift+.", "pane.resize", { amount = 10, direction = "right" })
rex.bind("ctrl+a>shift+,", "pane.resize", { amount = 10, direction = "left" })
rex.bind("repeat/shift+,", "pane.resize", { amount = 10, direction = "left" })
rex.bind("ctrl+a>b", "client.sidebar.toggle")
rex.bind("repeat/b", "client.sidebar.toggle")
rex.bind("ctrl+a>o", "toggle_session_terminal")
rex.bind("repeat/o", "toggle_session_terminal")
rex.bind("ctrl+a>y", "pane.resize", { amount = 100, direction = "left" })
rex.bind("repeat/y", "pane.resize", { amount = 100, direction = "left" })
rex.bind("ctrl+a>shift+y", "pane.resize", { amount = 100, direction = "right" })
rex.bind("repeat/shift+y", "pane.resize", { amount = 100, direction = "right" })
rex.bind("repeat/v", "pane.split", { direction = "right" })

rex.bind("ctrl+a>f", "project_sessionizer")
rex.bind("repeat/f", "project_sessionizer")
rex.bind("ctrl+a>s", "session_finder")
rex.bind("repeat/s", "session_finder")
rex.bind("ctrl+a>t", "jira_task")
rex.bind("repeat/t", "jira_task")
rex.bind("ctrl+a>g", "pr_review")
rex.bind("ctrl+a>shift+g", "pr_decision")

rex.bind("ctrl+a>c", "client.tab.new")
rex.bind("ctrl+a>p", "client.tab.previous")
rex.bind("ctrl+a>n", "client.tab.next")
rex.bind("ctrl+a>1", "client.tab.goto", { index = 1 })
rex.bind("ctrl+a>2", "client.tab.goto", { index = 2 })
rex.bind("ctrl+a>3", "client.tab.goto", { index = 3 })
rex.bind("ctrl+a>4", "client.tab.goto", { index = 4 })
rex.bind("ctrl+a>5", "client.tab.goto", { index = 5 })
rex.bind("ctrl+a>6", "client.tab.goto", { index = 6 })
rex.bind("ctrl+a>7", "client.tab.goto", { index = 7 })
rex.bind("ctrl+a>8", "client.tab.goto", { index = 8 })
rex.bind("ctrl+a>9", "client.tab.goto", { index = 9 })
rex.bind("ctrl+a>shift+7", "client.tab.close")
rex.bind("ctrl+a>x", "pane.close")
rex.bind("ctrl+a>z", "pane.zoom")
rex.bind("ctrl+a>r", "client.tab.rename")
rex.bind("ctrl+a>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+a>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+a>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+a>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+a>shift+h", "session.previous")
rex.bind("ctrl+a>shift+l", "session.next")
rex.bind("ctrl+a>v", "pane.split", { direction = "right" })
rex.bind("ctrl+a>shift+'", "pane.split", { direction = "down" })
rex.bind("ctrl+a>alt+r", "client.mode.enter", { name = "resize" })
rex.bind("ctrl+a>m", "client.mode.enter", { name = "move" })
rex.bind("resize/left", "pane.resize", { direction = "left" })
rex.bind("resize/down", "pane.resize", { direction = "down" })
rex.bind("resize/up", "pane.resize", { direction = "up" })
rex.bind("resize/right", "pane.resize", { direction = "right" })

rex.bind("ctrl+-", "pane.send_key", { key = "ctrl+shift+-" })
rex.bind("ctrl+2", "pane.send_key", { key = "ctrl+space" })
rex.bind("ctrl+3", "pane.send_key", { key = "esc" })
rex.bind("ctrl+4", "pane.send_key", { key = "ctrl+\\" })
rex.bind("ctrl+5", "pane.send_key", { key = "ctrl+]" })
rex.bind("ctrl+6", "pane.send_key", { key = "ctrl+shift+6" })
rex.bind("ctrl+7", "pane.send_key", { key = "ctrl+shift+-" })
rex.bind("ctrl+8", "pane.send_key", { key = "backspace" })

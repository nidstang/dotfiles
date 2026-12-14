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
      for _, layer in ipairs(window.layers or {}) do
        if layer.kind == "floating" then
          for _, block in ipairs(layer.blocks or {}) do
            if block.label == "Session Terminal" then
              terminal_layer = layer
              active_window_id = window.window_id
              break
            end
          end
        end
        if terminal_layer ~= nil then break end
      end
      if terminal_layer ~= nil then break end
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

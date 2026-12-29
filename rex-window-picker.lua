local M = {}

local pane_script = [[
local function pane_cwd(sid, block)
  local proc = rex.block.call("com.superlogical.terminal", "process", {
    session_id = sid, block_id = block,
  })
  return proc and ((proc.foreground or {}).cwd or (proc.child or {}).cwd)
end

local function in_worktree(cwd)
  local repo = cwd and cwd ~= "" and rex.exec({ "git", "rev-parse", "--show-toplevel" },
    { cwd = cwd, timeout = 2 })
  return repo and repo.ok
end
]]

-- The overlay outlives the action. Share this fixed Lua chunk with rex do
-- on the session host, passing IDs as data in both cases.
local select_script = pane_script .. [[
local selection = ... or rex.args
local sid, id = selection.sid, selection.wid
if selection.create then
  local label = selection.label or os.getenv("REX_PICKER_LABEL")
  if label == "" then label = nil end
  local layout = { block = { flavor = "com.superlogical.terminal.shell" } }
  if selection.create == "session" then
    local session = assert(rex.call("session.create", {
      label = label, initial_windows = { { layout = layout } },
    }))
    sid, id = session.session_id, session.initial_windows[1].window_id
  else
    if sid ~= rex.session_id then
      assert(rex.call("session.attach", { session_id = sid }))
    end
    local window = assert(rex.call("session.new_window", {
      session_id = sid, window_label = label, layout = layout, focus = false,
    }))
    id = window.window_id
  end
end
local target = assert(rex.call("session.attach", { session_id = sid }))
for _, window in ipairs(target.view.windows or {}) do
  if window.window_id == id then
    local args = { session_id = sid, window_id = id }
    if selection.close then
      assert(rex.call("session.close_window", args))
      return
    end
    if selection.pane then
      local focused = window.focused_block_id
      if focused == rex.block_id then focused = selection.source end
      assert(selection.pane ~= "-", "Select a terminal pane in a Git worktree.")
      assert(focused == selection.pane, "The focused pane changed. Open Switch window again.")
      assert(in_worktree(pane_cwd(sid, selection.pane)), "Select a terminal pane in a Git worktree.")
    end
    if target.client_id == selection.local_client then
      rex.client.queue("session.select", args)
    else
      -- The same app has a different client ID on each Rex server.
      assert(rex.call("client.perform", {
        client_id = selection.client or target.client_id,
        session_id = sid,
        block_id = window.focused_block_id,
        action = "session.select",
        args = args,
      }))
    end
    return
  end
end
error("This tab was closed or moved. Open Switch window again.")
]]
local select_window = assert((loadstring or load)(select_script, "Switch window"))

-- One fzf preview process owns both frames. Moving to another row cancels it.
local git_preview = pane_script .. [[
local cwd = pane_cwd(rex.session_id, rex.block_id)
if rex.args.probe then
  print(in_worktree(cwd) and "change-preview-window(~4)" or "change-preview-window(~0)")
  return
end
local screen = io.read("*a")
if not cwd or cwd == "" then io.write(screen); return end
local status = rex.exec({ "git", "--no-optional-locks", "status", "--porcelain=v2", "--branch" },
  { cwd = cwd, timeout = 3 })
if not status or not status.ok then io.write(screen); return end

local branch = status.stdout:match("# branch%.head ([^\n]+)")
local ahead, behind = status.stdout:match("# branch%.ab %+(%d+) %-(%d+)")
local staged, modified, new, conflicts = 0, 0, 0, 0
for line in status.stdout:gmatch("[^\n]+") do
  local kind = line:sub(1, 1)
  if kind == "1" or kind == "2" then
    if line:sub(3, 3) ~= "." then staged = staged + 1 end
    if line:sub(4, 4) ~= "." then modified = modified + 1 end
  elseif kind == "?" then new = new + 1
  elseif kind == "u" then conflicts = conflicts + 1 end
end
local changes = {}
local function count(n, label)
  if n > 0 then changes[#changes + 1] = n .. " " .. label end
end
count(staged, "staged")
count(modified, "modified")
count(new, "new")
count(conflicts, "conflicts")
local git = "Git  " .. branch .. (ahead and ("  ↑" .. ahead .. " ↓" .. behind) or "")
local summary = #changes == 0 and "Clean" or table.concat(changes, " · ")
local function display(pr, review)
  io.write(git, "\n", summary, "\n", pr, "\n", review or "", "\n", screen)
  io.flush()
end
if branch == "(detached)" or status.stdout:find("# branch.oid (initial)", 1, true) then
  display("PR   —")
  return
end
display("PR   Loading…")
rex.sleep(0.2)
local result = rex.exec({ "gh", "pr", "view", "--json",
  "number,headRefName,state,isDraft,reviewDecision,reviewRequests" }, {
  cwd = cwd, timeout = 5, env = { GH_PROMPT_DISABLED = "1", GH_NO_UPDATE_NOTIFIER = "1", LC_ALL = "C" },
})
local pr = result and result.ok and rex.json.decode(result.stdout)
-- fzf clears the previous frame on CSI 2 J, keeping the same captured output.
io.write("\027[2J")
if not pr or pr.headRefName ~= branch then
  local missing = result and (result.stderr or ""):find("no pull requests found", 1, true)
  display(missing and "PR   None" or "PR   Unavailable")
  return
end
local state = pr.state == "OPEN" and pr.isDraft and "DRAFT" or pr.state
local decisions = { APPROVED = "Approved", CHANGES_REQUESTED = "Changes requested",
  REVIEW_REQUIRED = "Review required" }
local reviewers = {}
for _, request in ipairs(pr.reviewRequests or {}) do
  reviewers[#reviewers + 1] = request.login and ("@" .. request.login) or request.name
end
local review = decisions[pr.reviewDecision] or ""
if #reviewers > 0 then
  review = (review == "" and "Requested" or review .. " · Requested") .. " " .. table.concat(reviewers, ", ")
end
display("PR   #" .. pr.number .. " " .. state, review:gsub("%c", " "))
]]

local overlay = [[
unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE
origin=$1 client=$2 select_script=$3 vim=$4 preview=$5
list_script=$6 source_pane=$7 worktree_action=$9
export REX_PICKER_GIT="$8"
rows=$(rex --autostart=false do -s "$origin" -b "$REX_BLOCK" -e "$list_script" \
  source="$source_pane") || { sleep 2; exit 1; }
pick() {
  actions='Enter switch'
  if [ "$preview" = true ]; then
    actions="$actions  Ctrl-P preview  Ctrl-U/D scroll"
    command='[ {3} != - ] && rex --autostart=false capture -s {1} -b {3} --trim | tail -n 500'
    toggle=toggle-preview
    if [ -n "$REX_PICKER_GIT" ]; then
      command="$command"' | rex --autostart=false do -s {1} -b {3} -e "$REX_PICKER_GIT"'
      # A static ~4 would pin four old scrollback lines outside a worktree.
      toggle='toggle-preview+trigger(focus)'
      set -- "$@" --bind 'focus:bg-cancel+bg-transform:if [ {3} != - ] && [ -n "$FZF_PREVIEW_LINES" ]; then
        rex --autostart=false do -s {1} -b {3} -e "$REX_PICKER_GIT" probe=true
      fi'
    fi
    set -- "$@" --preview "$command" \
      --preview-window right,50%,follow,wrap,noinfo,border-rounded --preview-label ' Preview ' \
      --bind "ctrl-d:preview-half-page-down,ctrl-u:preview-half-page-up,ctrl-p:$toggle"
  fi
  hints=" Ctrl-J/K ↓↑  Esc close  $actions "
  row_keys=ctrl-t
  if [ "$vim" = true ]; then
    hints=" j/k ↓↑  / search  Esc close  $actions "
    keys=j,k,/,d
    row_keys="$row_keys d"
    header=' d close tab'
    if [ -n "$worktree_action" ]; then
      keys="$keys,n"
      row_keys="$row_keys n"
      header="$header  n +worktree"
    fi
    set -- "$@" --no-input --header "$header" \
      --bind "j:down,k:up,/:show-input+hide-header+unbind($keys)+change-border-label( Ctrl-J/K ↓↑  Esc back  $actions )" \
      --bind "esc:change-border-label($hints)+transform:if [ \"\$FZF_INPUT_STATE\" = enabled ]; then
        echo 'hide-input+show-header+rebind($keys)'
      else echo abort; fi"
  fi
  for key in $row_keys; do
    set -- "$@" --bind "$key:transform:"'if [ "$FZF_MATCH_COUNT" -gt 0 ]; then echo "print($FZF_KEY)+accept"; fi'
  done
  fzf --ansi --layout reverse --delimiter '\t' --with-nth 4.. \
    --bind 'ctrl-s:print(ctrl-s)+accept' --footer ' Ctrl-T +tab  Ctrl-S +session' \
    --highlight-line --pointer '▸' --gutter ' ' --list-border rounded --list-label ' Windows ' \
    --border bottom --border-label "$hints" --border-label-pos 0:bottom \
    --color 'dark,bg+:#81d9c8,fg+:#10151d:bold,pointer:#10151d,hl:#81d9c8,hl+:#254b70:underline' \
    --color 'border:#546a80,label:#81d9c8,prompt:#81d9c8' \
    --with-shell '/bin/sh -c' --bind 'ctrl-j:down,ctrl-k:up' "$@"
}
choice=$(printf '%s\n' "$rows" | pick) || {
  case $? in 1) ;; 130) exit 0;; *) sleep 2; exit 1;; esac
}
printf '%s\n' "$choice" | {
  read -r first wid pane title
  kind=
  case "$first" in
    ctrl-t|n|d) read -r sid wid pane title || exit 1 ;;
  esac
  case "$first" in
    ctrl-t) kind=tab ;;
    ctrl-s) kind=session; sid=$origin ;;
    n) set -- sid="$sid" wid="$wid" pane="$pane" source="$source_pane" ;;
    d)
      confirm=$(fzf --layout reverse --no-input --no-info --header "Close this tab and all panes?
$title
y close  n/Esc cancel" --bind 'y:print(yes)+accept,n:abort,enter:abort' </dev/null)
      [ "$confirm" = yes ] || exit 0
      set -- sid="$sid" wid="$wid" close=true ;;
    '') exit 0 ;;
    *) set -- sid="$first" wid="$wid" ;;
  esac
  if [ -n "$kind" ]; then
    label=$(fzf --layout reverse --prompt "New $kind > " --no-info \
      --header 'Enter create  Esc cancel  Leave blank for a default name' \
      --bind 'enter:print-query' </dev/null) || {
      case $? in 130) exit 0;; *) sleep 2; exit 1;; esac
    }
    # rex do infers types for key=value arguments. Keep numeric names as text.
    export REX_PICKER_LABEL="$label"
    set -- sid="$sid" create="$kind"
  fi
  rex --autostart=false do -s "$origin" -b "$REX_BLOCK" -e "$select_script" \
    client="$client" "$@" || { sleep 2; exit 1; }
  if [ "$first" = n ]; then
    rex --autostart=false do -s "$sid" -b "$pane" "$worktree_action" || { sleep 2; exit 1; }
  fi
}
]]

local list_script = [[
local terminal = "com.superlogical.terminal"
local picker_label = "Rex window picker"

local function window_title(session_id, window)
  if not window.focused_block_id or window.label ~= "Window " .. window.window_id:sub(-8) then
    return window.label
  end
  local pane = { session_id = session_id, block_id = window.focused_block_id }
  local title = rex.block.call(terminal, "title", pane)
  if title and title.title and title.title ~= "" then return title.title end

  local process = rex.block.call(terminal, "process", pane)
  local program = process and (process.foreground or process.child)
  if not program or not program.name then return window.label end
  local folder = (program.cwd or ""):match("([^/]+)/?$")
  return folder and (program.name .. " · " .. folder) or program.name
end

local badges = {
  blocked = { rank = 5, mark = "!", color = 215, label = "Needs you" },
  error = { rank = 4, mark = "×", color = 203, label = "Error" },
  working = { rank = 3, mark = "◉", color = 75, label = "Working" },
  done = { rank = 2, mark = "✓", color = 78, label = "Done" },
}
local unavailable = { rank = 1, mark = "?", color = 245, label = "Unavailable" }

local function window_activity(session_id, window)
  local badge, preview = nil, "-"
  for _, layer in ipairs(window.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      if block.creator_name == terminal and block.label ~= picker_label then
        if block.block_id == window.focused_block_id then preview = block.block_id end
        local status = rex.block.call(terminal, "program_status", {
          session_id = session_id, block_id = block.block_id,
        })
        if not status and not badge then badge = unavailable end
        for _, record in ipairs(status and status.records or {}) do
          local candidate = badges[record.state]
          if candidate and (not badge or candidate.rank > badge.rank) then badge = candidate end
        end
      end
    end
  end
  return badge, preview
end

local opts = ... or rex.args
local items, sessions = {}, {}
local list = assert(rex.call("session.list"))
for _, session in ipairs(list.sessions or {}) do
  local sid = session.session_id
  local target = assert(rex.call("session.attach", { session_id = sid }))
  for index, window in ipairs(target.view.windows or {}) do
    -- The overlay has taken focus since the shortcut was pressed.
    if opts.source and window.focused_block_id == rex.block_id then
      window.focused_block_id = opts.source
    end
    local title = string.format("%s / %d. %s", session.label, index, window_title(sid, window))
    local badge, preview = window_activity(sid, window)
    if opts.source then
      local mark = badge and string.format("\027[1;38;5;232;48;5;%dm%s\027[0m", badge.color, badge.mark) or " "
      io.write(sid, "\t", window.window_id, "\t", preview, "\t",
        mark, " ", (title:gsub("%c", " ")), "\n")
    else
      items[#items + 1] = { id = window.window_id, title = title,
        detail = badge and (badge.mark .. " " .. badge.label) }
      sessions[window.window_id] = sid
    end
  end
end
if not opts.source then return items, sessions end
]]
local list_windows = assert((loadstring or load)(list_script, "List windows"))

local function open_overlay(ctx, opts)
  local target = assert(rex.call("session.attach", { session_id = ctx.session_id }))
  local origin
  for _, window in ipairs(target.view.windows or {}) do
    if ctx.block_id and window.focused_block_id == ctx.block_id then
      origin = window.window_id
      break
    end
  end
  assert(origin and target.client_id, "Window picker requires a focused Rex pane")
  local command = { "/bin/sh", "-c", overlay, "rex-window-picker", ctx.session_id,
    target.client_id, select_script, tostring(opts.vim_mode), tostring(opts.preview), list_script, ctx.block_id,
    opts.preview and opts.git_preview and git_preview or "", opts.worktree_action or "" }
  assert(rex.call("session.new_layer", {
    session_id = ctx.session_id, window_id = origin,
    bounds = { 0.05, 0.05, 0.9, 0.9 }, focus = true,
    layout = { block = {
      flavor = "com.superlogical.terminal.shell", label = "Rex window picker", options = { command = command },
    } },
  }))
end

local function answer(value, reason, detail)
  if not value and reason ~= "cancelled" then error(detail or reason) end
  return value
end

local function pick_window(ctx, opts)
  assert(ctx.client_id, "Window picker requires a Rex client")
  if opts.picker == "fzf" then return open_overlay(ctx, opts) end

  local items, sessions = list_windows({})
  if #items + 2 <= 2000 then
    items[#items + 1] = { id = "tab", title = "New tab in current session", icon = "plus" }
    items[#items + 1] = { id = "session", title = "New session", icon = "plus" }
  end
  local id = answer(rex.ui.pick{
    title = "Switch window",
    placeholder = "Search sessions and tabs",
    items = items,
  })
  if not id then return end

  if id == "tab" or id == "session" then
    local label = answer(rex.ui.input{
      title = "New " .. id, placeholder = "Leave blank for a default name", confirm = "Create",
    })
    if not label then return end
    return select_window({ sid = ctx.session_id, create = id, label = label, local_client = ctx.client_id })
  end
  select_window({ sid = assert(sessions[id]), wid = id, local_client = ctx.client_id })
end

function M.setup(opts)
  opts = opts or {}
  rex.action{ name = "rex_window_picker", title = "Switch window",
    run = function(ctx) return pick_window(ctx, opts) end }
  rex.bind("ctrl+a>w", "rex_window_picker")
end

return M

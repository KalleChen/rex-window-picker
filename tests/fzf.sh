#!/bin/sh
# Run against a disposable Rex server. Never connect to the user's sessions.
set -eu
unset REX_BLOCK REX_CLIENT
dir=$(mktemp -d /tmp/rex-picker.XXXXXXXX)
export REX_SERVER="unix://$dir/server.sock"
export PICKER_TEST_DIR="$dir"
cat > "$dir/init.lua" <<'LUA'
rex.action{
  name = "test_scratch", title = "Test scratch worktree",
  run = function(ctx)
    local proc = assert(rex.block.call("com.superlogical.terminal", "process", {block_id = ctx.block_id}))
    local cwd = (proc.foreground or {}).cwd or proc.child.cwd
    local dir = assert(os.getenv("PICKER_TEST_DIR"))
    local root = cwd:gsub("^/private/tmp/", "/tmp/")
    assert(root == dir .. "/second" or root == dir .. "/first ' checkout", cwd)
    local name = root == dir .. "/second" and "scratch-test" or "scratch-origin"
    return assert(rex.session.new_layer{
      bounds = {0.15, 0.1, 0.7, 0.8}, focus = true,
      layout = rex.layout.block{flavor = "com.superlogical.terminal.shell", options = {
        cwd = cwd, command = {"git", "worktree", "add", "-b", name, dir .. "/" .. name},
      }},
    })
  end,
}
LUA
rex server run --log-level error --listen "$REX_SERVER" --restore=false --state-dir "$dir" --config "$dir/init.lua" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true; rm -rf "$dir"' EXIT
while [ ! -S "$dir/server.sock" ]; do kill -0 "$pid"; sleep .05; done

repo="$dir/first ' checkout"
git init -q -b feature "$repo"
git -C "$repo" -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm base --allow-empty
git -C "$repo" worktree add -q -b second "$dir/second"
git -C "$repo" branch --set-upstream-to=second >/dev/null
echo staged > "$repo/file"
git -C "$repo" add file
echo modified >> "$repo/file"
touch "$repo/new"
cat > "$dir/gh" <<'SH'
#!/bin/sh
set -eu
case "$(git branch --show-current)" in
  feature)
    touch "$(dirname "$0")/requested"
    sleep .5
    echo '{"number":42,"headRefName":"feature","state":"OPEN","reviewDecision":"REVIEW_REQUIRED","reviewRequests":[{"login":"alex"}]}' ;;
  second)
    echo '{"number":99,"headRefName":"second","state":"MERGED","reviewDecision":"APPROVED","reviewRequests":[]}' ;;
  missing) echo 'no pull requests found for branch "missing"' >&2; exit 1 ;;
  offline) echo 'error connecting to api.github.com' >&2; exit 1 ;;
  draft) echo '{"number":43,"headRefName":"draft","state":"OPEN","isDraft":true,"reviewRequests":[{"name":"Team"}]}' ;;
  closed) echo '{"number":44,"headRefName":"closed","state":"CLOSED","reviewDecision":"CHANGES_REQUESTED"}' ;;
esac
SH
chmod +x "$dir/gh"
sid=$(rex --autostart=false new Alpha --window First --cwd "$repo" --shell=none -- sh -c '
  printf "\033]7501;state=working\007"
  echo FIRST_PANE 1234567890123456789012345678901234567890 WRAP_END; sleep 60')
rex --autostart=false new Beta --window 'jk $(echo UNSAFE)' --cwd "$dir/second" --shell=none -- sh -c '
  printf "\033]7501;state=blocked:kind=question\007"
  seq 1 100; echo LAST_LINE; sleep 60'
rex --autostart=false do -s "$sid" -b shell - <<'LUA'
package.path = os.getenv("PWD") .. "/?.lua"
local run, picker
local dir = assert(os.getenv("PICKER_TEST_DIR"))
local call = rex.call
rex.action = function(spec) run = spec.run end
rex.bind = function() end
rex.call = function(method, args)
  if method ~= "session.new_layer" then return call(method, args) end
  -- Rex drops REX_SERVER when starting a terminal on a non-default socket.
  local command = args.layout.block.options.command
  table.insert(command, 1, "PATH=" .. dir .. ":" .. os.getenv("PATH"))
  table.insert(command, 1, "REX_CONFIG=" .. dir .. "/init.lua")
  table.insert(command, 1, "PICKER_TEST_DIR=" .. dir)
  table.insert(command, 1, "REX_SERVER=" .. assert(os.getenv("REX_SERVER")))
  table.insert(command, 1, "env")
  local layer = assert(call(method, args))
  picker = layer.block_ids[1]
  return layer
end
require("rex-window-picker").setup({picker = "fzf", preview = true, vim_mode = true})
local function open()
  local remote_call, block_call = rex.call, rex.block.call
  local requests = 0
  rex.call = function(method, args)
    requests = requests + 1
    return remote_call(method, args)
  end
  rex.block.call = function() error("Pane queries must run on the session host") end
  run({session_id = rex.session_id, block_id = rex.block_id, client_id = "macbook"})
  rex.call, rex.block.call = remote_call, block_call
  assert(requests <= 2, "Opening fzf should only need the origin session and overlay")
end
local function wait_closed()
  for _ = 1, 60 do
    rex.sleep(0.05)
    if rex.session.view{}.windows[1].focused_block_id == rex.block_id then return end
  end
  error("Picker did not close")
end
local function check(keys, text, absent, format)
  local pane = {session_id = rex.session_id, block_id = picker}
  local terminal = "com.superlogical.terminal"
  if keys then
    pane.data = keys
    assert(rex.block.call(terminal, "write", pane))
    pane.data = nil
  end
  if not text then return end
  pane.format = format or "text"
  for _ = 1, 40 do
    rex.sleep(0.05)
    local screen = assert(rex.block.call(terminal, "format", pane)).content
    if screen:find(text, 1, true) and not (absent and screen:find(absent, 1, true)) then return end
  end
  pane.format = "text"
  error("Expected " .. text .. " after " .. tostring(keys) .. "\n" ..
    assert(rex.block.call(terminal, "format", pane)).content, 2)
end

open()
check(nil, "FIRST_PANE", "Git  feature")
check(nil, "WRAP_END")
check(nil, " Windows ")
check(nil, "Ctrl-T +tab  Ctrl-S +session")
check(nil, " Preview ")
check(nil, "d close tab", "n +worktree")
check(nil, "▸ ◉ Alpha / 1. First")
check(nil, "! Beta / 1. jk")
check(nil, "\027[48;5;75m◉", nil, "vt")
check(nil, "\027[48;2;129;217;200m Alpha / 1. First  ", nil, "vt")
check(nil, "\027[48;5;215m!", nil, "vt")
check(nil, "j/k ↓↑  / search  Esc close  Enter switch  Ctrl-P preview  Ctrl-U/D scroll")
check("j", "LAST_LINE")
check(nil, "jk $(echo UNSAFE)", "/101")
check("\021", "75 ", "LAST_LINE")
check("\004", "LAST_LINE")
check("\016", "Alpha", "LAST_LINE")
check("\016", "LAST_LINE")
check("k", "FIRST_PANE")
check("/jk", "LAST_LINE", "First")
check(nil, "> jk")
check(nil, "Ctrl-J/K ↓↑  Esc back", "/ search")
check("\027", "LAST_LINE", "> jk")
check(nil, "j/k ↓↑  / search", "Esc back")
check("\027")
wait_closed()

assert(not rex.exec({"test", "-e", dir .. "/requested"}).ok, "PR lookup must be opt-in")
require("rex-window-picker").setup({picker = "fzf", preview = true, git_preview = true, vim_mode = true})
open()
for _ = 1, 40 do
  if rex.exec({"test", "-e", dir .. "/requested"}).ok then break end
  rex.sleep(.05)
end
assert(rex.exec({"test", "-e", dir .. "/requested"}).ok, "Expected a pending PR lookup")
check(nil, "PR   Loading")
check(nil, "FIRST_PANE")
check(nil, "Git  feature")
check(nil, "↑0 ↓0")
check(nil, "1 staged · 1 modified · 1 new")
check("j", "Git  second")
check(nil, "#99 MERGED")
check(nil, "Clean")
check(nil, "Approved")
rex.sleep(.6)
check(nil, "LAST_LINE", "#42")
check("\021", "#99 MERGED", "LAST_LINE")
check("\004", "LAST_LINE")
check("k", "#42 OPEN")
check(nil, "Review required")
check(nil, "@alex")
local function on_branch(branch, expected)
  assert(rex.exec({"git", "-C", dir .. "/second", "branch", "-m", branch}).ok)
  check("j", expected)
  check(nil, "LAST_LINE", "#42")
  check("k", "FIRST_PANE")
end
on_branch("missing", "PR   None")
on_branch("offline", "PR   Unavailable")
on_branch("draft", "#43 DRAFT")
on_branch("closed", "#44 CLOSED")
check("\027")
wait_closed()

require("rex-window-picker").setup({picker = "fzf", preview = true, vim_mode = true})
open()
check(nil, "FIRST_PANE")
check("/", "> ")
check("\010", "LAST_LINE")
check("\011", "FIRST_PANE")
check("jk", "LAST_LINE")
check("\r")
local event = assert(rex.wait("client_perform_requested", nil, 3))
assert(event.action == "session.select")
local view = assert(call("session.attach", {session_id = event.args.session_id})).view
assert(view.label == "Beta" and event.args.window_id == view.windows[1].window_id)
assert(event.block_id == view.windows[1].focused_block_id)
assert(call("client.reply", {call_id = event.call_id, result = {}}))
wait_closed()

open()
check(nil, "FIRST_PANE")
check("j", "LAST_LINE")
check("\020", "New tab >")
check("Build $(echo UNSAFE)\r")
local tab = assert(rex.wait("client_perform_requested", nil, 3))
assert(tab.action == "session.select" and tab.args.session_id == event.args.session_id,
  "Ctrl-T should create in highlighted Beta")
assert(#rex.session.view{}.windows == 1, "Alpha should be unchanged")
local beta = assert(call("session.attach", {session_id = event.args.session_id})).view
assert(#beta.windows == 2)
local created = beta.windows[2]
assert(created.label == "Build $(echo UNSAFE)" and created.window_id == tab.args.window_id)
assert(created.focused_block_id == tab.block_id)
assert(call("client.reply", {call_id = tab.call_id, result = {}}))
wait_closed()

-- Plain fzf accepts text immediately. A moved window must not be selected.
require("rex-window-picker").setup({picker = "fzf"})
open()
check(nil, "First")
check("Beta", "Beta", "First")
check("\020", "New tab >")
check("cancel\027")
wait_closed()
assert(#call("session.attach", {session_id = event.args.session_id}).view.windows == 2)
assert(#rex.session.view{}.windows == 1)

open()
check(nil, "First")
check("\019", "New session >")
check("cancel\027")
wait_closed()
assert(#call("session.list").sessions == 2)

open()
check(nil, "First")
check("zzzzzz", "0/", "First")
check("\020")
check("x", "> zzzzzzx", "New tab >")
check("\019", "New session >")
check("0012\r")
local session = assert(rex.wait("client_perform_requested", nil, 3))
assert(session.action == "session.select")
local new_view = assert(call("session.attach", {session_id = session.args.session_id})).view
assert(new_view.label == "0012" and #new_view.windows == 1)
assert(new_view.windows[1].window_id == session.args.window_id)
assert(new_view.windows[1].focused_block_id == session.block_id)
assert(call("client.reply", {call_id = session.call_id, result = {}}))
wait_closed()

assert(call("session.new_window", {
  session_id = session.args.session_id, window_label = "Outside", focus = false,
  layout = {block = {flavor = "com.superlogical.terminal.shell", options = {
    cwd = dir, command = {"sh", "-c", "echo TOP_MARKER; seq 1 100; echo OUTSIDE_GIT; sleep 30"},
  }}},
}))
require("rex-window-picker").setup({picker = "fzf", preview = true, git_preview = true})
open()
check("Outside", "OUTSIDE_GIT", "TOP_MARKER")
check(nil, "OUTSIDE_GIT", "PR   ")
check("\023", "Git  feature")
check("\016", "First", "FIRST_PANE")
check("Outside", "Outside", "First")
rex.sleep(.4)
check(nil, "Outside", "OUTSIDE_GIT")
check("\016", "OUTSIDE_GIT", "TOP_MARKER")
check("\023jk", "#44 CLOSED")
check(nil, "LAST_LINE")
check("\027")
wait_closed()

require("rex-window-picker").setup({picker = "fzf", vim_mode = true, worktree_action = "test_scratch"})
open()
check(nil, "n +worktree")
check("/nd", "> nd", "d close tab")
check("\027", "n +worktree", "> nd")
check("dn", "n +worktree", "Close this tab")
check("\027")
wait_closed()

local function scratch(expected_window, name)
  check("n")
  local go = assert(rex.wait("client_perform_requested", nil, 3))
  assert(go.action == "session.select" and go.args.window_id == expected_window)
  assert(call("client.reply", {call_id = go.call_id, result = {}}))
  wait_closed()
  for _ = 1, 40 do
    local result = rex.exec({"git", "-C", dir .. "/" .. name, "branch", "--show-current"})
    if result.ok and result.stdout == name .. "\n" then return end
    rex.sleep(.05)
  end
  error("Missing worktree " .. name)
end
open()
check(nil, "n +worktree")
check("/jk", "> jk", "First")
check("\027", "n +worktree")
scratch(event.args.window_id, "scratch-test")
open()
check(nil, "n +worktree")
scratch(rex.session.view{}.windows[1].window_id, "scratch-origin")

open()
check(nil, "First")
check("/Outside", "> Outside")
check("\027", "n +worktree")
check("n", "Select a terminal pane in a Git worktree")
wait_closed()

local function confirm_close()
  open()
  check(nil, "First")
  check("/Build", "> Build")
  check("\027", "d close tab")
  check("d", "Close this tab and all panes?")
  check(nil, "Beta / 2. Build $(echo UNSAFE)")
end
confirm_close()
check("\027")
wait_closed()
assert(#call("session.attach", {session_id = tab.args.session_id}).view.windows == 2)
confirm_close()
check("y")
wait_closed()
beta = call("session.attach", {session_id = tab.args.session_id}).view
assert(#beta.windows == 1 and beta.windows[1].window_id == event.args.window_id)
assert(#rex.session.view{}.windows == 1)
assert(rex.exec({"test", "-e", dir .. "/scratch-test/.git"}).ok)

-- The tab is moved after the prompt opens. Never close it in its new session.
open()
check(nil, "First")
check("/Outside", "> Outside")
check("\027", "d close tab")
check("d", "Close this tab")
local outside = call("session.attach", {session_id = session.args.session_id}).view.windows[2]
assert(call("session.transfer_window", {
  session_id = session.args.session_id, window_id = outside.window_id, to_session_id = tab.args.session_id,
}))
check("y", "closed or moved")
wait_closed()
assert(call("session.attach", {session_id = tab.args.session_id}).view.windows[2].window_id == outside.window_id)

require("rex-window-picker").setup({picker = "fzf"})
open()
check(nil, "First", "FIRST_PANE")
check(nil, "Ctrl-J/K ↓↑  Esc close  Enter switch", "Ctrl-P")
check("jk", "Beta", "First")
assert(call("session.transfer_window", {
  session_id = event.args.session_id, window_id = event.args.window_id, to_session_id = rex.session_id,
}))
check("\r", "closed or moved")
print("Rex fzf keyboard and client targeting tests passed")
LUA

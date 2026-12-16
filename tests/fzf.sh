#!/bin/sh
# Run against a disposable Rex server. Never connect to the user's sessions.
set -eu
unset REX_BLOCK REX_CLIENT
dir=$(mktemp -d /tmp/rex-picker.XXXXXXXX)
export REX_SERVER="unix://$dir/server.sock"
rex server run --log-level error --listen "$REX_SERVER" --restore=false --state-dir "$dir" --config "$dir/init.lua" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" || true; rm -rf "$dir"' EXIT
while [ ! -S "$dir/server.sock" ]; do kill -0 "$pid"; sleep .05; done

sid=$(rex --autostart=false new Alpha --window First --shell=none -- sh -c 'echo FIRST_PANE; sleep 60')
rex --autostart=false new Beta --window 'jk $(echo UNSAFE)' --shell=none -- sh -c 'seq 1 100; echo LAST_LINE; sleep 60'
rex --autostart=false do -s "$sid" -b shell - <<'LUA'
package.path = os.getenv("PWD") .. "/?.lua"
local run, picker
local call = rex.call
rex.action = function(spec) run = spec.run end
rex.bind = function() end
rex.call = function(method, args)
  if method ~= "session.new_layer" then return call(method, args) end
  -- Rex drops REX_SERVER when starting a terminal on a non-default socket.
  local command = args.layout.block.options.command
  table.insert(command, 1, "REX_SERVER=" .. assert(os.getenv("REX_SERVER")))
  table.insert(command, 1, "env")
  local layer = assert(call(method, args))
  picker = layer.block_ids[1]
  return layer
end
require("rex-window-picker").setup({picker = "fzf", preview = true, vim_mode = true})
local function open()
  run({session_id = rex.session_id, block_id = rex.block_id, client_id = "macbook"})
end
local function wait_closed()
  for _ = 1, 40 do
    rex.sleep(0.05)
    if rex.session.view{}.windows[1].focused_block_id == rex.block_id then return end
  end
  error("Picker did not close")
end
local function check(keys, text, absent)
  local pane = {session_id = rex.session_id, block_id = picker}
  local terminal = "com.superlogical.terminal"
  if keys then
    pane.data = keys
    assert(rex.block.call(terminal, "write", pane))
    pane.data = nil
  end
  if not text then return end
  pane.format = "text"
  for _ = 1, 40 do
    rex.sleep(0.05)
    local screen = assert(rex.block.call(terminal, "format", pane)).content
    if screen:find(text, 1, true) and not (absent and screen:find(absent, 1, true)) then return end
  end
  error("Expected " .. text .. " after " .. tostring(keys))
end

open()
check(nil, "FIRST_PANE")
check("j", "LAST_LINE")
check(nil, "jk $(echo UNSAFE)")
check("\021", "70 ", "LAST_LINE")
check("\004", "LAST_LINE")
check("\016", "Alpha", "LAST_LINE")
check("\016", "LAST_LINE")
check("k", "FIRST_PANE")
check("/jk", "LAST_LINE", "First")
check(nil, "> jk")
check("\027", "LAST_LINE", "> jk")
check("\027")
wait_closed()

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

-- Plain fzf accepts text immediately. A moved window must not be selected.
require("rex-window-picker").setup({picker = "fzf"})
open()
check(nil, "First", "FIRST_PANE")
check("jk", "Beta", "First")
assert(call("session.transfer_window", {
  session_id = event.args.session_id, window_id = event.args.window_id, to_session_id = rex.session_id,
}))
check("\r", "closed or moved")
print("Rex fzf keyboard and client targeting tests passed")
LUA

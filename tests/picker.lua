local actions, bindings = {}, {}
local choice, request, close_on_pick, queued
local connection = "mini-connection"
local generated = { window_id = "window:12345678", label = "Window 12345678", focused_block_id = "b1" }
local windows = {
  s1 = { generated, { window_id = "w2", label = "Logs" } },
  s2 = { { window_id = "w3", label = "Logs", focused_block_id = "b3" } },
}
local terminal_title = "Review checkout"

rex = {
  action = function(spec) actions[spec.name] = spec.run end,
  bind = function(key, name) bindings[key] = name end,
  call = function(method, args)
    if method == "session.list" then
      return { sessions = {
        { session_id = "s1", label = "Alpha" },
        { session_id = "s2", label = "Beta" },
      } }
    end
    if method == "session.attach" then
      return { client_id = connection, view = { windows = windows[args.session_id] } }
    end
    if method == "client.perform" then
      assert(not request and args.action == "session.select")
      assert(args.client_id == "mini-connection")
      assert(args.session_id == "s2" and args.block_id == "b3")
      request = args.args
      return { performed_by = args.client_id }
    end
    error("unexpected Rex method: " .. method)
  end,
  block = {
    call = function(creator, method, args)
      assert(creator == "com.superlogical.terminal")
      assert(args.session_id == "s1" and args.block_id == "b1")
      if method == "title" then return { title = terminal_title } end
      assert(method == "process")
      return { foreground = { name = "zsh", cwd = "/work/store" } }
    end,
  },
  ui = {
    pick = function(prompt)
      local items = prompt.items
      assert(#items == 3)
      local title = terminal_title ~= "" and terminal_title or "zsh · store"
      assert(items[1].title == "Alpha / 1. " .. title)
      assert(items[2].title == "Alpha / 2. Logs")
      assert(items[3].title == "Beta / 1. Logs")
      if not choice then return nil, "cancelled" end
      if close_on_pick then windows.s1 = {} end
      return items[choice].id
    end,
  },
  client = {
    queue = function(action, args)
      assert(not request, "unexpected second jump")
      assert(action == "session.select")
      request, queued = args, true
    end,
  },
}

require("rex-window-picker").setup()
local run = assert(actions[bindings["ctrl+a>w"]])
run({ client_id = "a" })
assert(not request, "cancel must not switch windows")

choice = 3
run({ client_id = "macbook-connection", server = "mini", session_id = "s1", block_id = "b1" })
assert(not queued, "a remote app must resolve the tab on the picker server")
assert(request.session_id == "s2" and request.window_id == "w3")

terminal_title, choice, request = "", 1, nil
connection = "cli"
run({ client_id = "cli" })
assert(queued, "the CLI forwards queued actions to its -C client")
assert(request.session_id == "s1" and request.window_id == generated.window_id)

connection, request, queued = "local-app", nil, nil
run({ client_id = "local-app" })
assert(queued and request.window_id == generated.window_id)

close_on_pick, request = true, nil
local ok, message = pcall(run, { client_id = "a" })
assert(not ok and message:find("closed or moved") and not request)
assert(not pcall(run, {}))
assert(not request, "a missing client must never fall back to focus")
print("Window picker tests passed")

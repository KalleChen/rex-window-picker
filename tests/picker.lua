local actions, bindings = {}, {}
local choice, request, close_on_pick, queued
local connection = "mini-connection"
local generated = { window_id = "window:12345678", label = "Window 12345678", focused_block_id = "b1" }
local windows = {
  s1 = { generated, { window_id = "w2", label = "Logs" } },
  s2 = { { window_id = "w3", label = "Logs", focused_block_id = "b3" } },
}
local terminal_title = "Review checkout"
local name, created
local terminal = "com.superlogical.terminal"
generated.layers = {
  { blocks = { { block_id = "b1", creator_name = terminal }, { creator_name = "editor" } } },
  { blocks = { { block_id = "other", creator_name = terminal },
    { label = "Rex window picker", creator_name = terminal } } },
}
local reports = { b1 = { { state = "working" }, { state = "done" } }, other = {} }
local expected = "◉ Working"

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
    if method == "session.create" then
      assert(not created and args.initial_windows[1].layout.block.flavor == "com.superlogical.terminal.shell")
      created = args
      windows.s3 = { { window_id = "w4" } }
      return { session_id = "s3", initial_windows = windows.s3 }
    end
    if method == "session.new_window" then
      assert(not created and args.session_id == "s1" and args.focus == false)
      created = args
      windows.s1[3] = { window_id = "w5" }
      return windows.s1[3]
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
      if method == "program_status" then
        assert(args.session_id == "s1" and args.block_id)
        if not reports[args.block_id] then return nil, "block not found" end
        return { records = reports[args.block_id] }
      end
      assert(args.session_id == "s1" and args.block_id == "b1")
      if method == "title" then return { title = terminal_title } end
      assert(method == "process")
      return { foreground = { name = "zsh", cwd = "/work/store" } }
    end,
  },
  ui = {
    pick = function(prompt)
      local items = prompt.items
      assert(#items == 5)
      local title = terminal_title ~= "" and terminal_title or "zsh · store"
      assert(items[1].title == "Alpha / 1. " .. title)
      assert(items[1].detail == expected, tostring(items[1].detail))
      assert(not items[2].detail and not items[3].detail)
      assert(items[2].title == "Alpha / 2. Logs")
      assert(items[3].title == "Beta / 1. Logs")
      assert(items[4].title == "New tab in current session")
      assert(items[5].title == "New session")
      if not choice then return nil, "cancelled" end
      if close_on_pick then windows.s1 = {} end
      return items[choice].id
    end,
    input = function(prompt)
      assert(prompt.title == (choice == 4 and "New tab" or "New session"))
      if not name then return nil, "cancelled" end
      return name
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

reports.other, expected = { { state = "error" } }, "× Error"
run({ client_id = "a" })
reports.other[2], expected = { state = "blocked", kind = "question" }, "! Needs you"
run({ client_id = "a" })
reports.b1, reports.other, expected = { { state = "done" } }, {}, "✓ Done"
run({ client_id = "a" })
reports.b1, expected = { { state = "idle" }, { state = "future" } }, nil
run({ client_id = "a" })
reports.other, expected = nil, "? Unavailable"
run({ client_id = "a" })
reports.other, expected = {}, nil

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

local ctx = { client_id = connection, session_id = "s1", block_id = "b1" }
choice, request = 5, nil
run(ctx)
assert(not created and not request, "cancelling the name must have no side effects")
name = "新專案"
run(ctx)
assert(created.label == name and request.session_id == "s3" and request.window_id == "w4")

choice, name, created, request = 4, "", nil, nil
run(ctx)
assert(created.window_label == nil and request.session_id == "s1" and request.window_id == "w5")
windows.s1[3], choice = nil, 1

close_on_pick, request = true, nil
local ok, message = pcall(run, { client_id = "a" })
assert(not ok and message:find("closed or moved") and not request)
assert(not pcall(run, {}))
assert(not request, "a missing client must never fall back to focus")
print("Window picker tests passed")

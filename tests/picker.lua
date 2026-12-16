local actions, bindings = {}, {}
local choice, request

local function tab(id, ordinal)
  return { window_id = id, ordinal = ordinal, label = "Logs", kind = "window" }
end

local first, second, third = tab("w1", 1), tab("w2", 1), tab("w3", 2)
local matches = {
  s1 = {
    { form = "label", target = first },
    { form = "ordinal", target = first },
    { form = "id", target = first },
  },
  s2 = {
    { form = "ordinal", target = second },
    { form = "ordinal", target = third },
  },
}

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
    assert(method == "target.complete" and args.prefix == "")
    assert(#args.kinds == 1 and args.kinds[1] == "window")
    return { completions = matches[args.scope.session] }
  end,
  ui = {
    pick = function(prompt)
      local items = prompt.items
      assert(#items == 3)
      assert(items[1].title == "Alpha / 1. Logs")
      assert(items[2].title == "Beta / 1. Logs")
      assert(items[3].title == "Beta / 2. Logs")
      if not choice then return nil, "cancelled" end
      return items[choice].id
    end,
  },
  client = {
    perform = function(args)
      assert(not request, "unexpected second jump")
      request = args
      return { performed_by = args.client_id }
    end,
  },
}

require("rex-window-picker").setup()
local run = assert(actions[bindings["ctrl+a>w"]])
run({ client_id = "a" })
assert(not request, "cancel must not switch windows")

choice = 3
run({ client_id = "b" })
assert(request.client_id == "b" and request.action == "session.select")
assert(request.args.session_id == "s2" and request.args.window_id == "w3")

request = nil
assert(not pcall(run, {}))
assert(not request, "a missing client must never fall back to focus")
print("Window picker tests passed")

local M = {}

local function window_title(session_id, window)
  if window.label ~= "Window " .. window.window_id:sub(-8) then return window.label end
  local pane = { session_id = session_id, block_id = window.focused_block_id }
  local terminal = "com.superlogical.terminal"
  local title = rex.block.call(terminal, "title", pane)
  if title and title.title and title.title ~= "" then return title.title end

  local process = rex.block.call(terminal, "process", pane)
  local program = process and (process.foreground or process.child)
  if not program or not program.name then return window.label end
  local folder = (program.cwd or ""):match("([^/]+)/?$")
  return folder and (program.name .. " · " .. folder) or program.name
end

local function pick_window(ctx)
  assert(ctx.client_id, "Window picker requires a Rex client")
  local items, sessions = {}, {}
  local list = assert(rex.call("session.list"))

  for _, session in ipairs(list.sessions or {}) do
    local sid = session.session_id
    -- The action needs an attached session to read its terminal titles.
    local view = assert(rex.call("session.attach", { session_id = sid })).view
    for index, window in ipairs(view.windows or {}) do
      items[#items + 1] = {
        id = window.window_id,
        title = string.format("%s / %d. %s", session.label, index, window_title(sid, window)),
      }
      sessions[window.window_id] = sid
    end
  end

  local id, reason, detail = rex.ui.pick{
    title = "Switch window",
    placeholder = "Search sessions and tabs",
    items = items,
  }
  if not id then
    if reason == "cancelled" then return end
    error(detail or reason)
  end

  local sid = sessions[id]
  local view = assert(rex.call("session.view", { session_id = sid }))
  for _, window in ipairs(view.windows or {}) do
    if window.window_id == id then
      local args = { session_id = sid, window_id = id }
      local caller = assert(rex.call("client.inspect", { client_id = ctx.client_id })).client
      if caller.info.kind == "cli" then
        -- Only the CLI knows which app its -C argument selected.
        rex.client.queue("session.select", args)
      else
        -- Route through the connection on this server, not the app's local host.
        assert(rex.call("client.perform", {
          client_id = ctx.client_id,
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
end

function M.setup()
  rex.action{ name = "rex_window_picker", title = "Switch window", run = pick_window }
  rex.bind("ctrl+a>w", "rex_window_picker")
end

return M

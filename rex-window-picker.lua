local M = {}

local function pick_window(ctx)
  local client_id = assert(ctx.client_id, "Window picker requires a Rex client")
  local items, sessions = {}, {}
  local list = assert(rex.call("session.list"))

  for _, session in ipairs(list.sessions or {}) do
    local result = assert(rex.call("target.complete", {
      kinds = { "window" },
      scope = { session = session.session_id },
      prefix = "",
    }))
    for _, match in ipairs(result.completions or {}) do
      -- Only ordinals give one entry per tab in tab order, even for duplicate labels.
      if match.form == "ordinal" then
        local window = match.target
        items[#items + 1] = {
          id = window.window_id,
          title = string.format("%s / %d. %s", session.label, window.ordinal, window.label),
        }
        sessions[window.window_id] = session.session_id
      end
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

  assert(rex.client.perform{
    client_id = client_id,
    action = "session.select",
    args = { session_id = sessions[id], window_id = id },
  })
end

function M.setup()
  rex.action{ name = "rex_window_picker", title = "Switch window", run = pick_window }
  rex.bind("ctrl+a>w", "rex_window_picker")
end

return M

# Rex Window Picker

Press **Ctrl+A**, then **W** to search every session on the current Rex server.
The native command palette shows one row per window (tab), even when a tab
contains several panes. No external tools are required.

## Install

1. Copy [`rex-window-picker.lua`](rex-window-picker.lua) next to your
   [Rex configuration file](https://www.superlogical.com/rex/docs/customize/config),
   usually `~/.config/rex/init.lua`.
2. Add this line to `init.lua`.

   ```lua
   require("rex-window-picker").setup()
   ```

3. Run `rex config check`. If it passes, run `rex config reload`.

## Switch windows

Use `ctrl+a>w` or choose **Switch window** in the command palette.
Type a session name or tab title to filter the list. The number is the tab's
position in its session, so you can tell identical titles apart.

```text
Work / 1. Logs
Work / 2. Logs
Study / 1. Logs
```

Press **Enter** to switch or **Esc** to cancel. The picker sends
`session.select` with the selected session and window IDs only to the client
that opened it.

Rex can show the [native prompt](https://www.superlogical.com/rex/docs/customize/custom-ui)
on other connected clients. The first answer wins. Rex limits each prompt
to 2,000 items.

## Test

Run `lua tests/picker.lua` from the repository root. The test uses a fake Rex
API and leaves your sessions untouched.

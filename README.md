# Rex Window Picker

Press **Ctrl+A**, then **w** to search tabs across all sessions on the current
Rex server. Each tab appears once, even if it has several panes.

![Rex window picker showing tabs from the Storefront, API, and Docs sessions](docs/window-picker.png)

## Install

Clone the plugin into your Rex configuration directory. These commands use
the default path on macOS and Linux.

```sh
git clone https://github.com/KalleChen/rex-window-picker.git "$HOME/.config/rex/picker"
```

Add this line to `~/.config/rex/init.lua`. Create the file if needed.

```lua
require("picker.rex-window-picker").setup()
```

Check the configuration and reload Rex.

```sh
rex config check && rex config reload
```

If you already copied `rex-window-picker.lua` next to `init.lua`, keep
`require("rex-window-picker").setup()` for that layout. Load the plugin only once.

## Switch windows

Press **Ctrl+A**, release it, then press **w**. You can also choose **Switch window**
in the command palette. Type a session name or tab title, then press **Enter**
to switch or **Esc** to cancel.

For example, searching for `Logs` matches both `Storefront / 3. Logs` and
`API / 2. Logs`. The number is the tab's position within its session.

Rex can show the [native picker](https://www.superlogical.com/rex/docs/customize/custom-ui)
on multiple connected devices. The first response wins. Only the device that
opened the picker receives the switch command. Rex limits the list to 2,000 items.

## Update

```sh
git -C "$HOME/.config/rex/picker" pull --ff-only
rex config check && rex config reload
```

## Test

Run `lua tests/picker.lua` from the repository root. The tests use a fake Rex
API and leave your sessions untouched.

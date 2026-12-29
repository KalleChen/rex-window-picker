# Rex Window Picker

Press **Ctrl+A**, then **w** to search tabs across all sessions on the current
Rex server. You can also create a tab or session and switch to it.
Each tab appears once, even if it has several panes.

Rex's [native picker](#native-picker) is the default. Enable the
[optional fzf overlay](#optional-fzf-overlay) for Vim keys and pane previews.

![The fzf picker moves through Storefront tabs with j and k, searches for logs, previews the API log, and opens it.](docs/fzf-picker.gif)

*The GIF shows actual Rex terminal output from sample sessions. Storefront
and API both have a Logs tab. Press **/**, type **logs**, then use **Ctrl+K**
to preview the API tab and **Enter** to open it.*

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

## Tab activity

Both pickers check all terminal panes when you open the list. If a tab has
several [program reports](https://www.superlogical.com/rex/docs/build/program-status),
the first matching status in this table wins. The preview still shows the focused pane.

| fzf marker | Native picker | Meaning |
| --- | --- | --- |
| Orange `!` | Needs you | A program needs approval, an answer, or a login. |
| Red `×` | Error | A program failed. |
| Blue `◉` | Working | A program is running. |
| Green `✓` | Done | A program reported completion. |
| Gray `?` | Unavailable | Rex couldn't read a pane's status. |

Idle tabs and tabs without reports have no marker. **Done** can remain visible
after you visit a tab. The picker can't read the Rex app's unread flag.
Reopen the picker to refresh the list.

## Create a tab or session

Open the picker with **Ctrl+A**, then **w**.

| Action | Native picker | fzf |
| --- | --- | --- |
| Add a shell tab | Choose **New tab in current session** | Highlight a tab in the destination session and press **Ctrl+T** |
| Start a session with one shell tab | Search for **New session** and press **Enter** | **Ctrl+S** |

Type a name or leave it blank for Rex to choose one. Press **Enter** to
create and switch, or **Esc** to cancel.

For example, open fzf in `Storefront`, highlight `API / 2. Logs`, and press
**Ctrl+T** to add a tab to `API`. If no rows match, **Ctrl+T** keeps the
search open. **Ctrl+S** still works.

If the switch fails, reopen the picker and look for the new tab before
creating another one.

## Native picker

![Rex window picker showing tabs from the Storefront, API, and Docs sessions](docs/window-picker.png)

Press **Ctrl+A**, release it, then press **w**. You can also choose **Switch window**
in the command palette. Type a session name or tab title, then press **Enter**
to switch or **Esc** to cancel.

For example, searching for `Logs` matches both `Storefront / 3. Logs` and
`API / 2. Logs`. The number is the tab's position within its session.

Rex can show the [native picker](https://www.superlogical.com/rex/docs/customize/custom-ui)
on multiple connected devices. The first response wins. Only the device that
opened the picker receives the switch command. Rex limits the list to 2,000 items.
With 1,999 or 2,000 tabs, the picker hides both creation options to keep every tab visible.

## Optional fzf overlay

`setup()` uses the native picker and needs no external tools. To use a floating
terminal instead, replace the setup line with this call.

```lua
require("picker.rex-window-picker").setup({
  picker = "fzf",
  preview = true,
  vim_mode = true,
})
```

Run the config check and reload commands above. Open the picker with **Ctrl+A**
then **w** or **Switch window** in the palette. Both `preview` and `vim_mode`
default to `false`. With just `picker = "fzf"`, type to search and press
**Esc** to close.

The highlighted row shows which tab **Enter** will open. The shortcut bar
at the bottom changes when you switch between navigation and search.

| Key | Action |
| --- | --- |
| **j** / **k** | Move down / up in Vim navigation mode, the starting mode with `vim_mode = true`. |
| **n** | Run the configured worktree action for the highlighted tab in Vim navigation mode. |
| **d** | Close the highlighted tab in Vim navigation mode. Press **y** to confirm or **n** or **Esc** to cancel. |
| **/** | Start fuzzy search from navigation. Type **j**, **k**, **n**, and **d** as ordinary letters. |
| **Ctrl+J** / **Ctrl+K** | Move down / up in either mode. |
| **Esc** | Leave Vim search and keep the filter. Press again to close. |
| **Enter** | Switch to the highlighted window. |
| **Ctrl+T** | Create a tab in the highlighted row's session. |
| **Ctrl+S** | Create a session. |
| **Ctrl+U** / **Ctrl+D** | Scroll the preview up / down half a page. |
| **Ctrl+P** | Hide or show the preview when `preview = true`. |

### Worktrees and closing tabs

To use **n**, set `worktree_action` to the name of a Rex action already
configured on the session host. For example, if **Ctrl+A**, **n** runs
`worktree_scratch`, add `worktree_action = "worktree_scratch",` to the fzf
setup above. The picker doesn't define that action. It checks that the
focused terminal is in a Git worktree, switches to the highlighted tab,
and runs the action on that pane. The action chooses the branch and layout.
This works with the preview turned off.

For example, type **/** and `api`, then press **Esc** to keep the results
and return to navigation. Highlight the source tab and press **n**.

**d** closes the entire Rex tab, including all its panes and running
processes. Check the session and tab name before pressing **y**. The picker
leaves Git worktrees and branches on disk.

### Git and pull request status

Add `git_preview = true` to the fzf setup above and reload Rex. This option
defaults to `false` and requires `preview = true`. Install Git on the session
host. For GitHub pull requests, sign in to `gh` on that host.

Highlight a tab to see the focused terminal's worktree above its scrollback.
For example, a branch two commits ahead of its upstream might show

```text
Git  fix/order-sync  ↑2 ↓0
2 staged · 3 modified · 1 new
PR   #42 OPEN
Review required · Requested @alex
```

The arrows use local tracking data. The picker never fetches. A file with
both staged and unstaged changes counts in both groups. Git can group new
files under an untracked directory. Outside a worktree, you see only the
terminal preview.

Pause on a row to let `gh pr view` look up the current branch. The Git summary
and terminal appear first. The PR line shows `OPEN`, `DRAFT`, `MERGED`, or
`CLOSED`. The review line shows GitHub's decision and any pending requests
for people or teams. Move away and back to refresh.

- `PR   None` means GitHub found no PR for the branch.
- `PR   Unavailable` means the lookup failed, timed out, or returned another branch.
- `PR   —` means HEAD is detached or the branch has no commits.

### Requirements and limits

- Tested with Rex 1.0.1 and [fzf](https://github.com/junegunn/fzf) 0.73.1.
  The session host needs `/bin/sh` and a login shell that can find `tail`,
  `rex` and `fzf`. For a MacBook connected to a Mac mini, install fzf on the
  mini. The host's `rex` CLI must connect to the server running the session.
  The overlay ignores `FZF_DEFAULT_OPTS` and `FZF_DEFAULT_OPTS_FILE`.
- The overlay runs in the current window. Other clients viewing it can see
  the list and preview. The switch goes to the app that opened it through
  Rex Remote Control. Allow Remote Control in that app. A short-lived
  `rex do` client can disconnect before the selection arrives.
- The overlay builds the list on the session host. This avoids a network
  round trip for each pane when you open the picker from another device.
- The preview shows each window's focused pane. For the current window,
  it shows the pane you opened the picker from.
  Highlighting a row reads that terminal's scrollback with `rex capture` and
  pipes the last 500 lines to fzf. The plugin writes no capture files.
  Large histories can be slow. Non-terminal panes and picker panes have no
  preview. Reopen to refresh pane targets or a closed or moved window.

## Update

```sh
git -C "$HOME/.config/rex/picker" pull --ff-only
rex config check && rex config reload
```

## Test

Run `lua tests/picker.lua` from the repository root. The tests use a fake Rex
API and leave your sessions untouched.

Run `sh tests/fzf.sh` for the keyboard, preview, creation, client routing and stale
selection tests. It uses temporary Git worktrees and a fake `gh` for PR states.
It starts a temporary Rex server on a private Unix socket
with session restoration disabled and stops it on exit.

# murmur.nvim

Calmer notifications for Neovim, with a notification centre.

murmur replaces `vim.notify`. Notifications are small and merged, and their level decides how loud they are. Every one is kept in a centre you open when you want it. A burst of messages costs one line, not the right third of your screen.

- **Four layouts.** `stack` shows one line each at the top right, three at most, then `+N more`. `rail` uses one line above the statusline. `ledger` keeps one card per source. `island` is a pill in the middle of the tabline row that grows to fit the message.
- **Motions that suit a terminal.** Toasts `slide`, `grow` or `wipe` (the text is revealed left to right), or just appear (`none`). Floats move by whole cells and never fade, because a fade has nothing to fade into on a transparent background.
- **Rules.** Repeats within 60 s merge into one entry with a ×N count. Errors stay until dismissed, warnings for 5 s, info for 3 s, and debug lines go only to the centre. While you type in insert mode, everything except errors waits until you leave insert. Focus mode sends everything except errors straight to the centre.
- **LSP progress.** Each task is one line that fills and turns into ✓. Tasks that finish within 400 ms never show.
- **Four centres.** `drawer` is a list on the right with details and actions inline. `inbox` is a Telescope picker where you can type `src:pdfview` or `lvl:warn`. `log` is a 60-second activity strip over a timestamped table. `glance` is one line per source since you last looked.
- **Actions.** A sender can attach `{ label, fn }`, and <kbd>Enter</kbd> runs it from the centre (for example, jump to the error).
- **History** is kept across restarts.
- **noice.nvim.** murmur ships a view backend, so noice can send its messages to it.

Requires Neovim 0.10+. Telescope is optional and used for the inbox.

## Setup

```lua
{
  "Lunaaaalj/murmur.nvim",
  lazy = false,
  priority = 900, -- replace vim.notify before other plugins start talking
  opts = { layout = "island", motion = "wipe", centre = "drawer" },
  keys = {
    { "<leader>sn", function() require("murmur").toggle() end, desc = "Notification centre" },
    { "<leader>sN", function() require("murmur").open("inbox") end, desc = "Search notifications" },
    { "<leader>sd", function() require("murmur").dismiss() end, desc = "Dismiss notifications" },
    { "<leader>uN", function() require("murmur").set_focus() end, desc = "Focus mode" },
  },
}
```

### With noice.nvim

Keep noice for the cmdline and the popupmenu, and send everything else to murmur:

```lua
require("noice").setup({
  notify = { enabled = false }, -- murmur owns vim.notify
  messages = { view = "murmur", view_error = "murmur", view_warn = "murmur" },
  lsp = { progress = { enabled = false }, message = { view = "murmur" } },
  views = { murmur = { backend = "murmur" } },
})
```

## Sending notifications

Any `vim.notify` works. These options are understood:

```lua
vim.notify("stylua: (21:3) unexpected token 'end'", vim.log.levels.ERROR, {
  title = "conform",                     -- the source; inferred from the calling module when absent
  detail = { "stylua exited 2", "…" },  -- extra lines, shown in the centre
  action = { label = "jump to init.lua:21", fn = function() vim.cmd("edit +21 init.lua") end },
  timeout = false,                       -- ms, or false to stay; default by level
  replace = previous_record,             -- nvim-notify style: update in place
  kind = "success",                      -- a ✓ instead of ●
})
```

`require("murmur").progress(id, { src, title, message, percentage, done })` drives a progress line yourself.

## Options

```lua
{
  layout = "stack",       -- stack | rail | ledger | island
  motion = "slide",       -- slide | grow | wipe | none
  centre = "drawer",      -- drawer | inbox | log | glance
  levels = {              -- ttl in ms; false = until dismissed; 0 = centre only
    error = { ttl = false }, warn = { ttl = 5000 }, info = { ttl = 3000 },
    success = { ttl = 2500 }, debug = { ttl = 0 },
  },
  icons = { error = "✕", warn = "▲", info = "●", success = "✓", debug = "·" },
  dedupe = 60000,         -- ms; false to show every repeat
  hold_insert = true,
  stack = { max = 3, width = 60 },
  rail = { max_width = 80 },
  ledger = { width = 42, max_cards = 4, lines = 2 },
  island = { row = 0, max_width = 64, caps = { "\u{e0b6}", "\u{e0b4}" } }, -- { "", "" } without a Nerd Font
  drawer = { width = 52 },
  log = { height = 10, window = 60 },
  glance = { width = 58, max_sources = 7 },
  progress = { enabled = true, delay = 400, ignore = {} },
  history = { max = 200, persist = true },
  fps = 60,
  durations = { enter = 240, move = 180, leave = 200, char = 7, max_reveal = 420, flash = 160 },
  zindex = 60,
}
```

## Commands and API

`:Murmur` toggles the default centre. The subcommands are `drawer`, `inbox`, `log`, `glance`, `dismiss`, `focus [on|off]`, `clear`, `layout {name}`, `motion {name}` and `demo`. `:Murmur demo` plays a scripted run of every kind of message.

| Function | What it does |
| --- | --- |
| `notify(msg, level, opts)` | What `vim.notify` becomes |
| `open(mode)` / `close()` / `toggle(mode)` | The centre |
| `dismiss()` | Clear the toasts |
| `set_focus(on?)` | Turn focus mode on or off; toggles without an argument |
| `mute(src, on?)` | Mute a source for this session |
| `status()` | `"◆ 3 new"`, `"⏸ 2"`, `"focus"`, for a statusline. `User MurmurChanged` fires when it changes |
| `history()` | The entries |

Centre keys: `j`/`k` move, `<CR>` runs the action, `y` yanks, `m` mutes the source, `d` deletes, `f` cycles the level filter, `g` groups by time or source (drawer only), `x` clears (marks read in the glance), `I`/`D`/`L` switch to the inbox, drawer or log, and `q` closes. In the inbox: `<CR>` runs the action, `<C-y>` yanks, `<M-m>` mutes and `<M-d>` deletes.

## Highlights

Every group is a `default` link, so your colorscheme or config wins. Surfaces: `MurmurNormal`, `MurmurErrorNormal`, `MurmurIsland`, `MurmurIslandError`, `MurmurIslandEdge` (behind the caps), `MurmurCentre` and `MurmurSel`. Text: `MurmurError`, `MurmurWarn`, `MurmurInfo`, `MurmurSuccess`, `MurmurDebug`, `MurmurSource`, `MurmurMuted`, `MurmurFaint`, `MurmurAccent`, `MurmurTitle`, `MurmurUnread`, `MurmurChip`, `MurmurChipOn`, `MurmurKey` and `MurmurFlash`. `MurmurIslandCap` is derived from `MurmurIsland`'s background, and `require("murmur.hl").derive()` re-derives it after you set the island colours.

## Tests

`make test` runs the headless suite with throwaway XDG directories.

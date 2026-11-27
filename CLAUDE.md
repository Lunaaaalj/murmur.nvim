# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

murmur.nvim is a Neovim (≥ 0.10) notification plugin in pure Lua. It replaces `vim.notify`, routes messages by level, shows them in one of four toast layouts with cell-based motions, and keeps them in a notification centre (four views). It also ships a noice.nvim view backend. The design came from an interactive mockup (https://claude.ai/artifact/JTgLK2yNDCue5r218dMjF1). Its author's config uses island + wipe + drawer.

## Commands

- `make test` runs the headless suite (`nvim --headless --clean -c "luafile tests/run.lua"`) with throwaway XDG dirs. It exits non-zero on failure and has no dependencies. It sets a 120×40 grid with `showtabline=2` and `laststatus=3`, and the layout tests assert rows and columns against that.
- `tests/run.lua` uses a tiny `test(name, fn, opts_override)` / `eq` / `ok` harness. Each test resets the state, closes floats, clears the store and re-runs `config.setup()` with `motion = "none"` unless overridden. `floats()` lists the open floats with their config and text.
- Anything driven by the uv timers (motion, expiry, InsertLeave release) needs `vim.wait(…)`.

## Architecture

- `init.lua`: the core. `notify()` resolves the level and the source (`source_of` walks the stack to the first frame outside murmur, Neovim's runtime and noice, and turns `…/lua/<mod>/…` into `<mod>`, or `lua/plugins/<x>.lua` into `<x>`). It merges updates (`replace`/`id`) and repeats (`store.dupe`), then `route()`s. Routing order: quiet (ttl 0, muted, focus) → an open centre → held while in insert mode → already visible (move to the top and flash) → `show()`. `S.vis` is newest first. Expiry is one one-shot uv timer re-armed to the next `expire`. `progress(id, o)` keeps one entry per task.
- `store.lua`: `entries` (newest first by insertion; `sorted()` orders by `t`) and `activity` (one record per call, repeats included, for the log strip). `last_look` drives "new since you looked". JSON persistence is in `stdpath("state")/murmur/history.json`; actions keep only their label.
- `layouts.lua`: `stack`/`rail`/`ledger`/`island` turn `S.vis` into boxes `{ key, rect (cells), lines (segments), winhl, edge, entry, retype }`. A box keeps its key across updates, so the float is reused. The island's key is constant (`"island"`), which is why it morphs instead of exiting and re-entering. `area()` gives the usable rows (below the tabline, above the statusline/cmdline).
- `render.lua`: the float engine. `sync(boxes, motion, instant)` creates, moves and removes floats. Rects are tweened in cells (outQuad) on one uv timer that runs only while something moves. **Floats can't be partly off screen**, so `apply()` clips the rect to the editor and scrolls the view (`leftcol`/`topline`) by what was cut. Sliding in from the right is a window that widens showing the box's left part. The wipe reveals by painting `cut_line(line, rev)`. Records with `custom = true` (the centres) are not painted here. `centre = true` records are skipped by `sync`.
- `text.lua`: display-width helpers and `paint(buf, ns, lines)`. A segment is `{ text, hl, bg = group }`, and `bg` is painted under the text at a lower priority (the island's inner background).
- `centre/init.lua`: the shared panel machinery. drawer, log and glance are entered floats driven by `render` (key `"centre"`, starting one cell in so the window exists from the first frame). Opening one stamps `S.cut`, marks everything read and clears the toasts. `WinLeave` closes it. A 1 s timer refreshes the times and the strip. Actions: `run`, `yank`, `mute`, `delete`, `clear`, and `say()` for footer feedback, which is never a notification because that would land in the centre itself. `centre/{drawer,log,glance}.lua` each export `rect(A)`, `render(C, buf, W) -> owners, starts`, `edge` and `place_cursor`. `centre/inbox.lua` is a Telescope picker with a `vim.ui.select` fallback.
- `progress.lua`: the `LspProgress` autocmd with a show-delay per token.
- `hl.lua`: `default` links. `derive()` sets the island caps' fg from the island bg, scheduled after `ColorScheme`.
- `lua/noice/view/backend/murmur.lua`: noice requires `noice.view.backend.<name>`, so this file is found on the runtimepath. `show()` sends each message with `id = "noice:" .. m.id`, so noice's updates replace the entry in place.
- `plugin/murmur.lua`: only `:Murmur`.

## Conventions

- Floats are `noautocmd`, `winblend = 0` and `style = "minimal"`. Toasts are `focusable = false` with filetype `murmur_toast`, and the centres have filetype `murmur`.
- Never call `vim.notify` from inside murmur for UI feedback: it would route back into the history. Use `C.say()` or `nvim_echo`.
- No idle wake-ups. Timers run only while something animates, a toast is counting down, or a centre is open.
- Update `README.md` and `doc/murmur.txt` together when options, keys or commands change.

-- Options. `setup(opts)` deep-merges over `defaults`; lists replace.
local M = {}

M.defaults = {
  -- Where toasts appear:
  --   "stack"  one line each, top right, at most `stack.max`, the rest fold into "+N more"
  --   "rail"   one line above the statusline, newest only
  --   "ledger" a right-hand column with one card per source
  --   "island" a pill in the middle of the tabline row that grows to fit
  layout = "stack",
  -- How toasts come and go: "slide" | "grow" | "wipe" | "none"
  motion = "slide",
  -- What :Murmur / open() shows: "drawer" | "inbox" | "log" | "glance"
  centre = "drawer",

  -- ttl in ms; false = stays until dismissed; 0 = never a toast, centre only
  levels = {
    error = { ttl = false },
    warn = { ttl = 5000 },
    info = { ttl = 3000 },
    success = { ttl = 2500 },
    debug = { ttl = 0 },
  },
  icons = { error = "✕", warn = "▲", info = "●", success = "✓", debug = "·" },

  -- the same source + message within this many ms becomes one entry with ×N (false: off)
  dedupe = 60000,
  -- while in insert mode, everything except errors waits until InsertLeave
  hold_insert = true,
  -- spacing between toasts released at once (InsertLeave)
  release_gap = 110,

  stack = { max = 3, width = 60 },
  rail = { max_width = 80 },
  ledger = { width = 42, max_cards = 4, lines = 2 },
  -- row 0 is the tabline; caps are drawn in the fg of MurmurIsland's bg (Nerd Font
  -- half circles by default; { "", "" } for square ends)
  island = { row = 0, max_width = 64, caps = { "\u{e0b6}", "\u{e0b4}" } },

  drawer = { width = 52 },
  log = { height = 10, window = 60 },
  glance = { width = 58, max_sources = 7 },

  -- LSP $/progress as one line per task (needs Neovim 0.10's LspProgress)
  progress = {
    enabled = true,
    delay = 400, -- tasks that finish sooner never show
    ignore = {}, -- Lua patterns matched against "<client> <title>"
  },

  history = {
    max = 200,
    persist = true, -- stdpath("state")/murmur/history.json, written on exit
  },

  fps = 60,
  durations = { enter = 240, move = 180, leave = 200, char = 7, max_reveal = 420, flash = 160 },
  zindex = 60,
}

M.options = vim.deepcopy(M.defaults)

local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" and type(dst[k]) == "table" and not vim.islist(v) then
      merge(dst[k], v)
    else
      dst[k] = v
    end
  end
  return dst
end

function M.setup(opts)
  M.options = merge(vim.deepcopy(M.defaults), opts or {})
  return M.options
end

M.LAYOUTS = { "stack", "rail", "ledger", "island" }
M.MOTIONS = { "slide", "grow", "wipe", "none" }
M.CENTRES = { "drawer", "inbox", "log", "glance" }

return M

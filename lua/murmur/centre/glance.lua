-- Glance: a popover above the statusline (bottom right). One line per source
-- since you last looked: worst level, counts per level, latest message.
-- <CR> opens the inbox narrowed to that source; x marks everything read.
local api = vim.api
local store = require("murmur.store")
local layouts = require("murmur.layouts")
local T = require("murmur.text")

local G = { edge = "bottom", cursorline = true }
local RANK = { debug = 0, info = 1, success = 1, warn = 2, error = 3 }
local ORDER = { "error", "warn", "info", "success", "debug" }

local function cfg() return require("murmur.config").options end

function G.rows()
  local cut = require("murmur").state.cut
  local by, order = {}, {}
  for _, e in ipairs(store.sorted()) do
    if e.t > cut then
      if not by[e.src] then by[e.src] = {} order[#order + 1] = e.src end
      table.insert(by[e.src], e)
    end
  end
  local out = {}
  for i = 1, math.min(#order, cfg().glance.max_sources) do out[i] = { order[i], by[order[i]] } end
  return out
end

function G.rect(A)
  local W = math.min(cfg().glance.width, A.cols - 2)
  local h = math.min(A.bottom - A.top + 1, 2 + math.max(1, #G.rows()))
  return { x = A.cols - W - 1, y = A.bottom - h + 1, w = W, h = h }
end

function G.render(C, buf, W)
  local S = require("murmur").state
  local icons = cfg().icons
  local lines, owners = {}, {}
  local meta = S.cut > 0 and ("last look " .. T.clock(S.cut)) or "since startup"
  lines[1] = { { " Since you looked", "MurmurTitle" }, { string.rep(" ", math.max(1, W - 18 - T.w(meta))) }, { meta, "MurmurMuted" } }
  local rows = G.rows()
  if #rows == 0 then
    lines[2] = { { "  All caught up.", "MurmurMuted" } }
  end
  for _, r in ipairs(rows) do
    local src, ns = r[1], r[2]
    local worst, c = ns[1], {}
    for _, e in ipairs(ns) do
      if RANK[e.level] > RANK[worst.level] then worst = e end
      c[e.level] = (c[e.level] or 0) + e.count
    end
    local line = { { " " }, layouts.icon(worst), { " " }, { T.pad(src, 11), "MurmurTitle" } }
    for _, l in ipairs(ORDER) do
      if c[l] then line[#line + 1] = { icons[l] .. c[l] .. " ", layouts.LVL[l] } end
    end
    line[#line + 1] = { " " .. T.first_line(ns[1].msg), "MurmurMuted" }
    lines[#lines + 1] = T.fit_line(line, W - 1)
    owners[#lines] = src
  end
  lines[#lines + 1] = { { " " .. (C.note or "⏎ open in inbox · x mark read · q close"), C.note and "MurmurAccent" or "MurmurKey" } }
  T.paint(buf, C.ns, lines)
  return owners, {}
end

function G.place_cursor(C, win)
  local line = api.nvim_win_get_cursor(win)[1]
  if C.owners[line] then return end
  pcall(api.nvim_win_set_cursor, win, { 2, 0 })
end

return G

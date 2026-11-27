-- Toast layouts. Each takes the visible entries (newest first) and returns
-- boxes for render.sync(): { key, rect = {x,y,w,h} (cells), lines, winhl,
-- edge, entry, retype }. Boxes keep their key across updates, so a repeat or a
-- progress step moves/repaints the same float instead of opening another.
local T = require("murmur.text")
local M = {}

local LVL = { error = "MurmurError", warn = "MurmurWarn", info = "MurmurInfo", success = "MurmurSuccess", debug = "MurmurDebug" }
M.LVL = LVL

local function cfg() return require("murmur.config").options end

-- Rows the toasts may use: below the tabline, above the statusline/cmdline.
function M.area()
  local tabline = vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)
  local top = tabline and 1 or 0
  local bottom = vim.o.lines - vim.o.cmdheight - (vim.o.laststatus > 0 and 1 or 0) - 1
  return { cols = vim.o.columns, top = top, bottom = math.max(top, bottom), tabline = tabline }
end

function M.icon(e) return { cfg().icons[e.level] or "●", LVL[e.level] or "MurmurInfo" } end

function M.bar(p, w)
  local f = math.floor(p * w + 0.5)
  return {
    { string.rep("━", f), "MurmurAccent" },
    { string.rep("─", w - f), "MurmurFaint" },
    { (" %3d%%"):format(math.floor(p * 100 + 0.5)), "MurmurMuted" },
  }
end

-- Right-hand extras: a progress bar or a ×N count.
local function tail(e, barw)
  if e.progress then
    local t = { { " " } }
    vim.list_extend(t, M.bar(e.progress, barw or 8))
    return t
  end
  if e.count > 1 then return { { " ×" .. e.count, "MurmurAccent" } } end
  return {}
end

local function surface(e) return e.level == "error" and "Normal:MurmurErrorNormal" or "Normal:MurmurNormal" end

-- icon  source   message ................ ×N
function M.toast_line(e, w)
  local left = { M.icon(e), { " " }, { T.pad(e.src, 8), "MurmurSource" } }
  local right = tail(e)
  local mw = math.max(1, w - T.len(left) - T.len(right))
  local line = vim.list_extend(left, { { T.pad(T.fit(T.first_line(e.msg), mw), mw) } })
  return vim.list_extend(line, right)
end

local function padded(line) -- one cell of padding each side
  local out = { { " " } }
  vim.list_extend(out, line)
  out[#out + 1] = { " " }
  return out
end

function M.stack(vis, A)
  local o = cfg().stack
  local W = math.min(o.width, A.cols - 2)
  local x, boxes = A.cols - W - 1, {}
  for i = 1, math.min(o.max, #vis) do
    local e = vis[i]
    if A.top + i - 1 > A.bottom then break end
    boxes[#boxes + 1] = {
      key = "n" .. e.id, entry = e, edge = "right", winhl = surface(e),
      rect = { x = x, y = A.top + i - 1, w = W, h = 1 }, lines = { padded(M.toast_line(e, W - 2)) },
    }
  end
  local more = #vis - o.max
  if more > 0 and A.top + o.max <= A.bottom then
    local l = padded({ { "╰─ ", "MurmurFaint" }, { "+" .. more .. " more", "MurmurAccent" } })
    local w = T.len(l)
    boxes[#boxes + 1] = {
      key = "more", edge = "right", winhl = "Normal:MurmurSliver",
      rect = { x = A.cols - w - 1, y = A.top + o.max, w = w, h = 1 }, lines = { l },
    }
  end
  return boxes
end

function M.rail(vis, A)
  local e
  for _, x in ipairs(vis) do if x.level == "error" then e = x break end end
  if not e then for _, x in ipairs(vis) do if not x.progress then e = x break end end end
  if not e then return {} end
  local line = { M.icon(e), { " " }, { e.src, "MurmurSource" }, { "  " }, { T.first_line(e.msg) } }
  if e.count > 1 then line[#line + 1] = { " ×" .. e.count, "MurmurAccent" } end
  local w = math.min(T.len(line) + 2, cfg().rail.max_width, A.cols - 4)
  return { {
    key = "n" .. e.id, entry = e, edge = "right", winhl = surface(e),
    rect = { x = A.cols - w - 1, y = A.bottom, w = w, h = 1 }, lines = { padded(T.fit_line(line, w - 2)) },
  } }
end

function M.ledger(vis, A)
  local o = cfg().ledger
  local W = math.min(o.width, A.cols - 2)
  local x, iw, boxes, y = A.cols - W - 1, W - 2, {}, A.top
  local srcs, seen = {}, {}
  for _, e in ipairs(vis) do
    if not seen[e.src] then seen[e.src] = true srcs[#srcs + 1] = e.src end
  end
  for i = 1, math.min(o.max_cards, #srcs) do
    local src, items, total, err = srcs[i], {}, 0, false
    for _, e in ipairs(vis) do
      if e.src == src then
        total = total + e.count
        if #items < o.lines then items[#items + 1] = e end
        err = err or e.level == "error"
      end
    end
    local tl = total > 1 and (" " .. total) or ""
    local name = T.fit(src:upper(), iw - 2)
    local rows = { padded({
      { name, "MurmurTitle" }, { " " .. string.rep("─", math.max(0, iw - T.w(name) - 1 - #tl)), "MurmurFaint" }, { tl, "MurmurMuted" },
    }) }
    for _, e in ipairs(items) do
      local right = tail(e)
      local mw = math.max(1, iw - 2 - T.len(right))
      local line = { M.icon(e), { " " }, { T.pad(T.fit(T.first_line(e.msg), mw), mw) } }
      rows[#rows + 1] = padded(vim.list_extend(line, right))
    end
    if y + #rows - 1 > A.bottom then break end
    boxes[#boxes + 1] = {
      key = "src:" .. src, entry = items[1], edge = "right", winhl = err and "Normal:MurmurErrorNormal" or "Normal:MurmurNormal",
      rect = { x = x, y = y, w = W, h = #rows }, lines = rows,
    }
    y = y + #rows + 1
  end
  return boxes
end

function M.island(vis, A)
  local e
  for _, x in ipairs(vis) do if x.level == "error" then e = x break end end
  e = e or vis[1]
  if not e then return {} end
  local o = cfg().island
  local caps = o.caps or { "", "" }
  local bg = e.level == "error" and "MurmurIslandError" or "MurmurIsland"
  local cap = bg .. "Cap"
  local extra = #vis > 1 and { { "  +" .. (#vis - 1), "MurmurAccent", bg = bg } } or {}
  local right = tail(e)
  for _, s in ipairs(right) do s.bg = bg end
  local max = math.min(o.max_width, A.cols - 8)
  local fixed = T.w(caps[1]) + T.w(caps[2]) + 4 + T.len(extra) + T.len(right) + 2
  local msg = T.fit(T.first_line(e.msg), math.max(4, max - fixed))
  local ic = M.icon(e)
  local line = { { caps[1], cap }, { "  ", nil, bg = bg }, { ic[1], ic[2], bg = bg }, { " ", nil, bg = bg }, { msg, nil, bg = bg } }
  vim.list_extend(line, right)
  vim.list_extend(line, extra)
  vim.list_extend(line, { { "  ", nil, bg = bg }, { caps[2], cap } })
  local w = T.len(line)
  local edge = (caps[1] ~= "" or caps[2] ~= "") and "Normal:MurmurIslandEdge" or ("Normal:" .. bg)
  return { {
    key = "island", entry = e, retype = e.id, edge = "top", winhl = edge, flash_hl = edge,
    rect = { x = math.floor((A.cols - w) / 2), y = o.row, w = w, h = 1 }, lines = { line },
  } }
end

return M

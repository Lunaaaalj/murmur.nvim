-- Log: a bottom panel. An activity strip for the last `log.window` seconds
-- (one cell per second: height = messages, colour = worst level; repeats
-- count even when they merged) over a timestamped table, newest first.
local api = vim.api
local store = require("murmur.store")
local layouts = require("murmur.layouts")
local T = require("murmur.text")

local L = { edge = "bottom", cursorline = true }
local RANK = { debug = 0, info = 1, success = 1, warn = 2, error = 3 }
local HEAD = 3 -- header, strip, axis

local function cfg() return require("murmur.config").options end

function L.rect(A)
  local h = math.min(cfg().log.height, A.bottom - A.top + 1)
  return { x = 0, y = A.bottom - h + 1, w = A.cols, h = h }
end

function L.render(C, buf, W)
  local list = C.list()
  local sel = C.selected(list)
  C.sel = sel and sel.id or nil
  local lines, owners = {}, {}
  local meta = ("%d events · %d entries"):format(#store.activity, #store.entries)
  local title = " Notification log"
  local chip = C.filter == "all" and "" or ("  [" .. C.filter .. "]")
  lines[1] = { { title, "MurmurTitle" }, { chip, "MurmurAccent" }, { string.rep(" ", math.max(1, W - 1 - T.w(title) - T.w(chip) - T.w(meta))) }, { meta, "MurmurMuted" } }

  local span = cfg().log.window * 1000
  local bins = math.max(10, math.min(cfg().log.window, W - 14))
  local now, cnt, worst = T.now(), {}, {}
  for i = 1, bins do cnt[i] = 0 end
  for _, a in ipairs(store.activity) do
    local b = bins - math.floor((now - a.t) / (span / bins))
    if b >= 1 and b <= bins then
      cnt[b] = cnt[b] + 1
      if not worst[b] or RANK[a.level] > RANK[worst[b]] then worst[b] = a.level end
    end
  end
  local max = 1
  for i = 1, bins do max = math.max(max, cnt[i]) end
  local BL = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }
  local strip = { { " last " .. cfg().log.window .. " s ", "MurmurMuted" } }
  local pad = T.len(strip)
  for i = 1, bins do
    if cnt[i] > 0 then
      strip[#strip + 1] = { BL[math.max(1, math.floor(cnt[i] / max * 8 + 0.5))], layouts.LVL[worst[i]] }
    else
      strip[#strip + 1] = { "·", "MurmurFaint" }
    end
  end
  lines[2] = strip
  local l = "-" .. cfg().log.window .. "s"
  lines[3] = { { string.rep(" ", pad) .. l .. string.rep(" ", math.max(1, bins - T.w(l) - 3)) .. "now", "MurmurFaint" } }

  for _, e in ipairs(list) do
    local row = {
      { " " .. T.clock(e.t, true) .. "  ", "MurmurFaint" }, layouts.icon(e), { "  " },
      { T.pad(e.src, 12), "MurmurSource" }, { T.first_line(e.msg) },
    }
    if e.count > 1 then row[#row + 1] = { " ×" .. e.count, "MurmurAccent" } end
    if e.progress then row[#row + 1] = { " " } vim.list_extend(row, layouts.bar(e.progress, 8)) end
    if e == sel and e.action then row[#row + 1] = { "   ⏎ " .. e.action.label, "MurmurKey" } end
    lines[#lines + 1] = T.fit_line(row, W - 1)
    owners[#lines] = e.id
  end
  if #list == 0 then lines[#lines + 1] = { { "  Nothing logged yet.", "MurmurMuted" } } end
  if C.note then lines[1] = { { title, "MurmurTitle" }, { "  " .. C.note, "MurmurAccent" } } end
  T.paint(buf, C.ns, lines)
  return owners, {}
end

function L.place_cursor(C, win)
  local line = api.nvim_win_get_cursor(win)[1]
  if C.owners[line] == C.sel and C.sel then return end
  for l, id in pairs(C.owners) do
    if id == C.sel then return pcall(api.nvim_win_set_cursor, win, { l, 0 }) end
  end
  pcall(api.nvim_win_set_cursor, win, { math.min(HEAD + 1, api.nvim_buf_line_count(api.nvim_win_get_buf(win))), 0 })
end

return L

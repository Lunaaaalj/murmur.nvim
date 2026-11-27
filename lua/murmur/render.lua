-- The float engine. A layout describes boxes as rectangles in editor cells;
-- `sync()` reconciles them with floating windows (create / move / remove),
-- tweening rectangles and the wipe reveal on one uv timer that only runs
-- while something moves.
--
-- Floats can't sit partly off screen (Neovim pushes them back in), so a box is
-- clipped to the editor here: the window covers the visible part and its view
-- is scrolled (`leftcol`/`topline`) by what was cut off. Sliding in from the
-- right edge is a window that widens while showing the box's left part.
local api, uv = vim.api, vim.uv or vim.loop
local T = require("murmur.text")
local M = {}

M.ns = api.nvim_create_namespace("murmur")
M.recs = {} ---@type table<string, table>
local recs = M.recs
local timer, running

local function cfg() return require("murmur.config").options end
local function now() return uv.hrtime() / 1e6 end
local function ease(p) return 1 - (1 - p) * (1 - p) end -- outQuad
local function copy(r) return { x = r.x, y = r.y, w = r.w, h = r.h } end
local function round(v) return math.floor(v + 0.5) end

local function close_win(rec)
  if rec.win and api.nvim_win_is_valid(rec.win) then pcall(api.nvim_win_close, rec.win, true) end
  rec.win, rec.cfg, rec.view = nil, nil, nil
end

function M.remove(rec)
  close_win(rec)
  if rec.buf and api.nvim_buf_is_valid(rec.buf) and not rec.keep_buf then
    pcall(api.nvim_buf_delete, rec.buf, { force = true })
  end
  if recs[rec.key] == rec then recs[rec.key] = nil end
  if rec.on_remove then rec.on_remove() end
end

local function paint(rec)
  if rec.custom then return end
  local rev = rec.rev and round(rec.rev) or -1
  if rec.painted == rec.lines and rec.painted_rev == rev then return end
  rec.painted, rec.painted_rev = rec.lines, rev
  local lines = rec.lines
  if rec.rev then
    lines = {}
    for i, l in ipairs(rec.lines) do lines[i] = T.cut_line(l, rev) end
  end
  T.paint(rec.buf, M.ns, lines)
end

local function winhl(rec)
  return rec.flash and (rec.flash_hl or "Normal:MurmurFlash") or rec.winhl
end

function M.apply(rec)
  if not api.nvim_buf_is_valid(rec.buf) then return M.remove(rec) end
  paint(rec)
  local c = rec.cur
  local x, y, w, h = round(c.x), round(c.y), round(c.w), round(c.h)
  local x0, y0 = math.max(0, x), math.max(0, y)
  local x1, y1 = math.min(vim.o.columns, x + w), math.min(vim.o.lines, y + h)
  if x1 - x0 < 1 or y1 - y0 < 1 then return close_win(rec) end
  local conf = { relative = "editor", row = y0, col = x0, width = x1 - x0, height = y1 - y0 }
  if rec.win and api.nvim_win_is_valid(rec.win) then
    local o = rec.cfg
    if not o or o.row ~= conf.row or o.col ~= conf.col or o.width ~= conf.width or o.height ~= conf.height then
      api.nvim_win_set_config(rec.win, conf)
    end
  else
    local full = vim.tbl_extend("force", conf, {
      style = "minimal", focusable = rec.focusable or false, zindex = rec.zindex or cfg().zindex,
      noautocmd = true, border = "none",
    })
    local ok, win = pcall(api.nvim_open_win, rec.buf, rec.enter or false, full)
    if not ok then return end
    rec.win, rec.enter, rec.whl = win, false, nil
    local wo = vim.wo[win]
    wo.winblend = 0 -- a blended float tints the colours (and kitty placeholders)
    wo.wrap = false
    wo.cursorline = rec.cursorline or false
    wo.sidescrolloff = 0
    wo.scrolloff = 0
    if rec.on_win then rec.on_win(win) end
  end
  rec.cfg = conf
  local hl = winhl(rec)
  if rec.whl ~= hl then
    vim.wo[rec.win].winhighlight = hl
    rec.whl = hl
  end
  if not rec.custom then
    local lc, tl = x0 - x, y0 - y + 1
    if not rec.view or rec.view[1] ~= lc or rec.view[2] ~= tl then
      rec.view = { lc, tl }
      api.nvim_win_call(rec.win, function() vim.fn.winrestview({ leftcol = lc, topline = tl, col = 0, lnum = tl }) end)
    end
  end
end

local function tick()
  local t, active = now(), false
  local list = {}
  for _, r in pairs(recs) do list[#list + 1] = r end
  for _, r in ipairs(list) do
    local moved = false
    if r.to then
      local p = math.min(1, (t - r.t0) / r.dur)
      local e = ease(p)
      for _, k in ipairs({ "x", "y", "w", "h" }) do r.cur[k] = r.from[k] + (r.to[k] - r.from[k]) * e end
      moved = true
      if p >= 1 then
        r.cur, r.to = copy(r.to), nil
        local d = r.done
        r.done = nil
        if d then d() end
      else
        active = true
      end
    end
    if r.rt then
      local p = math.min(1, (t - r.r0) / r.rdur)
      r.rev = r.rf + (r.rt - r.rf) * p
      moved = true
      if p >= 1 then
        local d = r.rdone
        r.rt, r.rdone = nil, nil
        if r.rev > 0 then r.rev = nil end
        if d then d() end
      else
        active = true
      end
    end
    if moved and recs[r.key] == r then M.apply(r) end
  end
  if not active and timer then
    timer:stop()
    running = false
  end
end

local function kick()
  if running then return end
  running = true
  timer = timer or uv.new_timer()
  local iv = math.max(8, math.floor(1000 / cfg().fps))
  timer:start(iv, iv, vim.schedule_wrap(tick))
end

function M.animating() return running == true end

function M.tween(rec, to, dur, done)
  if dur <= 0 then
    rec.cur, rec.to, rec.done = copy(to), nil, nil
    M.apply(rec)
    if done then done() end
    return
  end
  rec.from, rec.to, rec.t0, rec.dur, rec.done = copy(rec.cur), copy(to), now(), dur, done
  kick()
end

function M.reveal(rec, from, to, done)
  local d = cfg().durations
  local dur = math.min(d.max_reveal, math.abs(to - from) * d.char)
  if dur <= 0 then
    rec.rev, rec.rt = to > 0 and nil or 0, nil
    M.apply(rec)
    if done then done() end
    return
  end
  rec.rf, rec.rt, rec.rev, rec.r0, rec.rdur, rec.rdone = from, to, from, now(), dur, done
  M.apply(rec)
  kick()
end

-- Where a box starts (and ends) for a motion, given which edge it lives on.
function M.off_rect(t, edge, motion)
  if motion == "slide" then
    if edge == "top" then return vim.tbl_extend("force", t, { y = -t.h }) end
    if edge == "bottom" then return vim.tbl_extend("force", t, { y = vim.o.lines }) end
    return vim.tbl_extend("force", t, { x = vim.o.columns })
  elseif motion == "grow" then
    if edge == "top" or edge == "center" then return vim.tbl_extend("force", t, { x = t.x + math.floor(t.w / 2), w = 0 }) end
    if edge == "bottom" then return vim.tbl_extend("force", t, { y = t.y + t.h, h = 0 }) end
    return vim.tbl_extend("force", t, { x = t.x + t.w, w = 0 })
  end
  return copy(t)
end

local function new_buf()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].filetype = "murmur_toast"
  return buf
end

local function flash(rec)
  local d = cfg().durations.flash
  rec.flash = true
  M.apply(rec)
  vim.defer_fn(function()
    rec.flash = false
    if recs[rec.key] == rec and rec.win then M.apply(rec) end
  end, d)
end

function M.leave(rec, motion)
  rec.leaving = true
  local function fin() if rec.leaving then M.remove(rec) end end
  local d = cfg().durations
  if motion == "none" or not rec.win then return fin() end
  if motion == "wipe" then
    local from = rec.rev
    if not from then
      from = 0
      for _, l in ipairs(rec.lines) do from = math.max(from, T.len(l)) end
    end
    return M.reveal(rec, from, 0, fin)
  end
  M.tween(rec, M.off_rect(rec.cur, rec.edge, motion), d.leave, fin)
end

-- boxes: { key, rect = {x,y,w,h}, lines, winhl, edge, entry?, retype? }
function M.sync(boxes, motion, instant)
  local d = cfg().durations
  local keep = {}
  for _, b in ipairs(boxes) do keep[b.key] = true end
  local gone = {}
  for _, r in pairs(recs) do
    if not r.centre and not keep[r.key] and not r.leaving then gone[#gone + 1] = r end
  end
  for _, r in ipairs(gone) do M.leave(r, instant and "none" or motion) end
  for _, b in ipairs(boxes) do
    local r = recs[b.key]
    if r and r.leaving then
      r.leaving, r.done, r.rdone, r.rt, r.rev = false, nil, nil, nil, nil
    end
    if not r then
      r = {
        key = b.key, buf = new_buf(), lines = b.lines, winhl = b.winhl, edge = b.edge,
        retype = b.retype, bump = b.entry and b.entry.bump or 0, flash_hl = b.flash_hl,
      }
      recs[b.key] = r
      local m = instant and "none" or motion
      if m == "wipe" then
        r.cur = copy(b.rect)
        r.rev = 0
        local w = 0
        for _, l in ipairs(b.lines) do w = math.max(w, T.len(l)) end
        M.reveal(r, 0, w)
      else
        r.cur = M.off_rect(b.rect, b.edge, m)
        M.apply(r)
        M.tween(r, b.rect, m == "none" and 0 or d.enter)
      end
    else
      r.lines, r.winhl, r.edge, r.flash_hl = b.lines, b.winhl, b.edge, b.flash_hl
      if b.retype ~= nil and b.retype ~= r.retype then
        r.retype = b.retype
        if motion == "wipe" and not instant then
          local w = 0
          for _, l in ipairs(b.lines) do w = math.max(w, T.len(l)) end
          r.rev = 0
          M.reveal(r, 0, w)
        end
      end
      local target, c = b.rect, r.to or r.cur
      if target.x ~= c.x or target.y ~= c.y or target.w ~= c.w or target.h ~= c.h then
        M.tween(r, target, (instant or motion == "none") and 0 or d.move)
      else
        M.apply(r)
      end
      if b.entry and (b.entry.bump or 0) > r.bump then
        r.bump = b.entry.bump
        flash(r)
      end
    end
  end
end

-- Close everything that isn't a centre, without animation.
function M.clear()
  local list = {}
  for _, r in pairs(recs) do if not r.centre then list[#list + 1] = r end end
  for _, r in ipairs(list) do M.remove(r) end
end

return M

-- The notification centre. Four views of the same history:
--   drawer  right-hand list, "new since you looked" / earlier, details inline
--   inbox   Telescope picker: prompt (src: / lvl: work), list, detail preview
--   log     bottom panel: 60 s activity strip over a timestamped table
--   glance  popover above the statusline: one line per source since you looked
-- drawer/log/glance are floats driven by the same renderer as the toasts
-- (they slide/grow in), entered, and closed when you leave them.
local api, uv = vim.api, vim.uv or vim.loop
local store = require("murmur.store")
local render = require("murmur.render")
local layouts = require("murmur.layouts")
local T = require("murmur.text")

local C = {
  mode = nil, -- open panel's mode
  rec = nil, -- its render record
  sel = nil, -- selected entry id
  filter = "all", -- all | error | warn | info
  group = "time", -- time | source (drawer)
  owners = {}, -- buffer line -> entry id (or source for glance)
  starts = {},
  note = nil, -- a transient line in the panel footer ("yanked …")
}
C.ns = api.nvim_create_namespace("murmur_centre")

local function cfg() return require("murmur.config").options end
local function core() return require("murmur") end
local VIEWS = { drawer = true, log = true, glance = true }

-- List ---------------------------------------------------------------------

function C.passes(e)
  local f = C.filter
  if f == "all" then return true end
  if f == "info" then return e.level ~= "error" and e.level ~= "warn" end
  return e.level == f
end

function C.list()
  local list = store.sorted(C.passes)
  if C.mode == "drawer" and C.group == "source" then
    local order, by = {}, {}
    for _, e in ipairs(list) do
      if not by[e.src] then by[e.src] = {} order[#order + 1] = e.src end
      table.insert(by[e.src], e)
    end
    list = {}
    for _, s in ipairs(order) do vim.list_extend(list, by[s]) end
  end
  return list
end

function C.selected(list)
  for _, e in ipairs(list) do
    if e.id == C.sel then return e end
  end
  return list[1]
end

function C.counts()
  local c = { all = #store.entries, error = 0, warn = 0, info = 0 }
  for _, e in ipairs(store.entries) do
    if e.level == "error" then c.error = c.error + 1
    elseif e.level == "warn" then c.warn = c.warn + 1
    else c.info = c.info + 1 end
  end
  return c
end

-- Actions --------------------------------------------------------------------

local note_timer
function C.say(text)
  C.note = text
  C.refresh()
  note_timer = note_timer or uv.new_timer()
  note_timer:stop()
  note_timer:start(2500, 0, vim.schedule_wrap(function()
    C.note = nil
    C.refresh()
  end))
end

function C.run(e)
  if not e then return end
  local a = e.action
  if not a then return C.say("no action for this entry · y yanks it") end
  if not a.fn then return C.say("“" .. a.label .. "” isn't available after a restart") end
  if C.rec then C.close() end
  vim.schedule(function()
    local ok, err = pcall(a.fn, e)
    if not ok then core().notify(tostring(err), vim.log.levels.ERROR, { title = "murmur" }) end
  end)
end

function C.yank(e)
  if not e then return end
  local text = e.msg
  if e.detail then text = text .. "\n" .. table.concat(e.detail, "\n") end
  vim.fn.setreg('"', text)
  pcall(vim.fn.setreg, "+", text)
  C.say("yanked: " .. T.first_line(e.msg))
end

function C.mute(e)
  if not e then return end
  local on = core().mute(e.src)
  C.say(e.src .. (on and " muted for this session" or " unmuted"))
end

function C.delete(e)
  if not e then return end
  local list = C.list()
  local i
  for k, x in ipairs(list) do if x == e then i = k end end
  store.remove(e)
  local nx = i and (list[i + 1] or list[i - 1])
  C.sel = nx and nx.id or nil
  C.refresh()
  core().changed()
end

function C.clear()
  if C.mode == "glance" then
    store.last_look = T.now()
    core().state.cut = store.last_look
    return C.close()
  end
  store.clear()
  C.sel = nil
  C.say("history cleared")
  core().changed()
end

-- Panels -----------------------------------------------------------------------

local function view() return require("murmur.centre." .. C.mode) end

function C.refresh()
  local rec = C.rec
  if not rec or rec.leaving or not api.nvim_buf_is_valid(rec.buf) then return end
  local A = layouts.area()
  local t = view().rect(A)
  local width = t.w
  C.owners, C.starts = view().render(C, rec.buf, width)
  local c = rec.to or rec.cur
  if t.x ~= c.x or t.y ~= c.y or t.w ~= c.w or t.h ~= c.h then render.tween(rec, t, 120) end
  if rec.win and api.nvim_win_is_valid(rec.win) and view().place_cursor then
    view().place_cursor(C, rec.win)
  end
end

local tick
local function start_tick()
  tick = tick or uv.new_timer()
  tick:stop()
  tick:start(1000, 1000, vim.schedule_wrap(function() C.refresh() end))
end

function C.move(d)
  local list = C.list()
  if #list == 0 then return end
  local cur = 1
  for i, e in ipairs(list) do if e.id == C.sel then cur = i end end
  C.sel = list[math.max(1, math.min(#list, cur + d))].id
  C.refresh()
end

local function on_cursor(buf)
  local rec = C.rec
  if not rec or not rec.win or api.nvim_get_current_win() ~= rec.win then return end
  local line = api.nvim_win_get_cursor(rec.win)[1]
  local owner = C.owners[line]
  if owner and type(owner) == "number" and owner ~= C.sel then
    C.sel = owner
    if C.mode == "drawer" then C.refresh() end
  end
  local _ = buf
end

local function map(buf, lhs, fn, desc)
  vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
end

local function cur_entry() return store.get(C.sel) end

local function keymaps(buf)
  map(buf, "q", C.close, "Close")
  map(buf, "<Esc>", C.close, "Close")
  map(buf, "y", function() C.yank(cur_entry()) end, "Yank entry")
  map(buf, "m", function() C.mute(cur_entry()) end, "Mute source")
  map(buf, "x", C.clear, C.mode == "glance" and "Mark read" or "Clear history")
  map(buf, "I", function() C.open("inbox") end, "Inbox")
  if C.mode == "glance" then
    map(buf, "<CR>", function()
      local line = api.nvim_win_get_cursor(0)[1]
      local src = C.owners[line]
      C.open("inbox", { query = type(src) == "string" and ("src:" .. src .. " ") or nil })
    end, "Open in the inbox")
    return
  end
  map(buf, "<CR>", function() C.run(cur_entry()) end, "Run action")
  map(buf, "d", function() C.delete(cur_entry()) end, "Delete entry")
  map(buf, "f", function()
    local order = { all = "error", error = "warn", warn = "info", info = "all" }
    C.filter, C.sel = order[C.filter], nil
    C.refresh()
  end, "Cycle level filter")
  map(buf, "D", function() C.open("drawer") end, "Drawer")
  map(buf, "L", function() C.open("log") end, "Log")
  if C.mode == "drawer" then
    map(buf, "g", function() C.group = C.group == "time" and "source" or "time" C.refresh() end, "Group by time/source")
    for _, k in ipairs({ "j", "<Down>" }) do map(buf, k, function() C.move(1) end, "Next entry") end
    for _, k in ipairs({ "k", "<Up>" }) do map(buf, k, function() C.move(-1) end, "Previous entry") end
  end
end

function C.is_open() return C.rec ~= nil end

function C.open(mode, opts)
  mode = mode or cfg().centre
  local M = core()
  local S = M.state
  if not S.centre then S.cut = store.last_look end
  for _, e in ipairs(store.entries) do e.read = true end
  -- toasts step aside: what they said is in here now
  S.vis, S.held = {}, {}
  M.relayout()
  if mode == "inbox" then
    if C.rec then C.close(true) end
    S.centre = false
    store.last_look = T.now()
    M.changed()
    return require("murmur.centre.inbox").open(opts)
  end
  if not VIEWS[mode] then return end
  if C.rec and C.mode == mode then
    if C.rec.win and api.nvim_win_is_valid(C.rec.win) then api.nvim_set_current_win(C.rec.win) end
    return
  end
  if C.rec then C.close(true) end
  local old = render.recs.centre -- still sliding out
  if old then render.remove(old) end
  S.centre = true
  C.mode = mode
  C.prev = api.nvim_get_current_win()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "murmur"
  keymaps(buf)
  local v = view()
  local A = layouts.area()
  local t = v.rect(A)
  local rec = {
    key = "centre", centre = true, custom = true, focusable = true, enter = true, buf = buf,
    edge = v.edge, cursorline = v.cursorline or false, zindex = cfg().zindex - 5,
    winhl = "Normal:MurmurCentre,CursorLine:MurmurSel,EndOfBuffer:MurmurCentre",
  }
  C.rec = rec
  render.recs.centre = rec
  C.owners, C.starts = v.render(C, buf, t.w)
  -- start one cell in, so the window exists (and has focus) from the first frame
  local motion = cfg().motion
  local m = motion == "wipe" and "slide" or motion
  local from = render.off_rect(t, v.edge, m)
  from.x = math.min(from.x, vim.o.columns - 1)
  from.y = math.min(from.y, vim.o.lines - 1)
  from.w, from.h = math.max(from.w, 1), math.max(from.h, 1)
  rec.cur = from
  render.apply(rec)
  render.tween(rec, t, m == "none" and 0 or cfg().durations.enter)
  if rec.win then
    vim.wo[rec.win].cursorlineopt = "line"
    if v.place_cursor then v.place_cursor(C, rec.win) end
  end
  api.nvim_create_autocmd("WinLeave", {
    buffer = buf,
    callback = function()
      vim.schedule(function()
        if C.rec == rec and api.nvim_get_current_win() ~= rec.win then C.close() end
      end)
    end,
  })
  api.nvim_create_autocmd("CursorMoved", { buffer = buf, callback = function() on_cursor(buf) end })
  start_tick()
  M.changed()
end

function C.close(instant)
  local rec = C.rec
  if not rec then return end
  C.rec = nil
  if tick then tick:stop() end
  local M = core()
  M.state.centre = false
  store.last_look = T.now()
  if rec.win and api.nvim_get_current_win() == rec.win and C.prev and api.nvim_win_is_valid(C.prev) then
    api.nvim_set_current_win(C.prev)
  end
  rec.leaving = true
  local motion = cfg().motion
  local m = motion == "wipe" and "slide" or motion
  local dur = (instant or m == "none") and 0 or cfg().durations.leave
  render.tween(rec, render.off_rect(rec.cur, rec.edge, m), dur, function()
    if render.recs.centre == rec then render.recs.centre = nil end
    render.remove(rec)
  end)
  M.changed()
end

function C.toggle(mode)
  mode = mode or cfg().centre
  if C.rec and C.mode == mode then return C.close() end
  C.open(mode)
end

return C

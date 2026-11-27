-- murmur.nvim: calmer notifications. `setup()` replaces vim.notify; messages
-- are merged, routed by level and shown by one of four layouts, and every one
-- is kept in a notification centre.
local api, uv = vim.api, vim.uv or vim.loop
local config = require("murmur.config")
local store = require("murmur.store")
local render = require("murmur.render")
local layouts = require("murmur.layouts")
local T = require("murmur.text")

local M = {}

M.state = {
  vis = {}, -- entries on screen, newest first
  held = {}, -- waiting for InsertLeave
  focus = false, -- only errors pop up
  insert = false,
  muted = {}, -- source -> true, this session only
  centre = false, -- a centre is open (new entries go there, not to toasts)
  cut = 0, -- "new since you looked" boundary of the open centre
}
local S = M.state
M.did_setup = false

local function cfg() return config.options end

local NUM = { [0] = "debug", [1] = "debug", [2] = "info", [3] = "warn", [4] = "error", [5] = "error" }
local NAMES = {
  trace = "debug", debug = "debug", info = "info", warn = "warn", warning = "warn",
  error = "error", err = "error", success = "success", ok = "success",
}
function M.level(l)
  if type(l) == "number" then return NUM[l] or "info" end
  if type(l) == "string" then return NAMES[l:lower()] or "info" end
  return "info"
end

-- The sender when no title is given: the first Lua module up the stack that
-- isn't murmur or Neovim's runtime ("…/lua/pdfview/viewer.lua" -> "pdfview",
-- "…/lua/plugins/dap.lua" -> "dap").
function M.source_of(level)
  for i = level or 3, 14 do
    local info = debug.getinfo(i, "S")
    if not info then break end
    local src = info.source or ""
    if src:sub(1, 1) == "@" then
      src = src:sub(2)
      local skip = src:find("/lua/murmur/", 1, true) or src:find("/runtime/lua/vim/", 1, true)
        or src:match("^vim/") or src:find("/lua/noice/", 1, true)
      if not skip then
        local mod = src:match("/lua/(.+)%.lua$")
        if mod then
          local parts = vim.split(mod, "/", { plain = true })
          if parts[1] == "plugins" and parts[2] then return parts[2] end
          return parts[1]
        end
        local name = vim.fn.fnamemodify(src, ":t:r")
        if name ~= "" then return name end
      end
    end
  end
  return "nvim"
end

local function ttl(e)
  if e.timeout ~= nil then return e.timeout end
  local l = cfg().levels[e.level]
  if l == nil then return 3000 end
  return l.ttl
end

local function detail(d)
  if type(d) == "string" then return vim.split(d, "\n", { plain = true }) end
  if type(d) == "table" then return d end
end

-- Statusline / lualine refresh, coalesced.
local pending_changed = false
local function changed()
  if pending_changed then return end
  pending_changed = true
  vim.schedule(function()
    pending_changed = false
    pcall(api.nvim_exec_autocmds, "User", { pattern = "MurmurChanged", modeline = false })
  end)
end
M.changed = changed

local function centre_refresh()
  local c = package.loaded["murmur.centre"]
  if c then c.refresh() end
end

function M.relayout(instant)
  if not M.did_setup then return end
  local A = layouts.area()
  local fn = layouts[cfg().layout] or layouts.stack
  render.sync(fn(S.vis, A), cfg().motion, instant)
end

local exp_timer
local function schedule_expiry()
  exp_timer = exp_timer or uv.new_timer()
  exp_timer:stop()
  local nxt = math.huge
  for _, e in ipairs(S.vis) do
    if e.expire < nxt then nxt = e.expire end
  end
  if nxt == math.huge then return end
  exp_timer:start(math.max(0, nxt - uv.now()) + 5, 0, vim.schedule_wrap(function()
    local now, keep = uv.now(), {}
    for _, e in ipairs(S.vis) do
      if e.expire > now then keep[#keep + 1] = e end
    end
    if #keep ~= #S.vis then
      S.vis = keep
      M.relayout()
    end
    schedule_expiry()
  end))
end

local function index(list, e)
  for i, x in ipairs(list) do
    if x == e then return i end
  end
end

function M.show(e)
  if e.level ~= "error" then e.read = true end
  local i = index(S.vis, e)
  if i then table.remove(S.vis, i) end
  table.insert(S.vis, 1, e)
  e.bump = uv.hrtime()
  local t = ttl(e)
  e.expire = (e.progress or t == false) and math.huge or (uv.now() + t)
  M.relayout()
  schedule_expiry()
  changed()
end

local function quiet(e)
  return ttl(e) == 0 or S.muted[e.src] or (S.focus and e.level ~= "error")
end

function M.route(e)
  if quiet(e) then
    -- debug lines and muted sources aren't news; focus mode's are
    if ttl(e) == 0 or S.muted[e.src] then e.read = true end
    centre_refresh()
    return changed()
  end
  if S.centre then
    e.read = true
    centre_refresh()
    return changed()
  end
  if cfg().hold_insert and S.insert and e.level ~= "error" then
    if not index(S.held, e) then S.held[#S.held + 1] = e end
    return changed()
  end
  if index(S.vis, e) then
    -- already on screen: a repeat or an update
    if e.level ~= "error" then e.read = true end
    e.bump = uv.hrtime()
    local t = ttl(e)
    e.expire = (e.progress or t == false) and math.huge or (uv.now() + t)
    table.remove(S.vis, index(S.vis, e))
    table.insert(S.vis, 1, e)
    M.relayout()
    schedule_expiry()
    return changed()
  end
  M.show(e)
end

---@param msg any
---@param level? integer|string
---@param opts? { title?: string, timeout?: integer|false, replace?: integer|{id:integer}, id?: string, key?: string, detail?: string|string[], action?: { label: string, fn: function }, kind?: "success" }
function M.notify(msg, level, opts)
  if vim.in_fast_event() then
    vim.schedule(function() M.notify(msg, level, opts) end)
    return
  end
  if msg == nil then return end
  if type(msg) ~= "string" then msg = vim.inspect(msg) end
  if msg:match("^%s*$") then return end
  opts = opts or {}
  local lv = opts.kind == "success" and "success" or M.level(level)
  local src = opts.title and opts.title ~= "" and tostring(opts.title) or M.source_of(3)
  local now = T.now()
  store.log(lv, now)

  local rep = opts.replace
  local e = (rep and store.get(type(rep) == "table" and rep.id or rep)) or store.by_rid(opts.id)
  if e then
    -- an update of the same notification: no ×N
    e.msg, e.level, e.t, e.read = msg, lv, now, false
    if opts.title then e.src = src end
    if opts.detail then e.detail = detail(opts.detail) end
    if opts.action then e.action = opts.action end
    if opts.timeout ~= nil then e.timeout = opts.timeout end
  else
    local key = opts.key or (src .. "|" .. msg)
    e = store.dupe(key, now)
    if e then
      e.count, e.t, e.read, e.level = e.count + 1, now, false, lv
      if opts.detail then e.detail = detail(opts.detail) end
    else
      e = store.push({
        id = store.next_id(), level = lv, src = src, msg = msg, key = key, rid = opts.id,
        count = 1, t = now, t0 = now, read = false, kind = "msg",
        detail = detail(opts.detail), action = opts.action, timeout = opts.timeout,
      })
    end
  end
  M.route(e)
  return { id = e.id }
end

-- Progress: one entry per task, updated in place, ✓ when done.
local prog = {}
---@param id string
---@param o { src: string, title: string, message?: string, percentage?: number, done?: boolean }
function M.progress(id, o)
  local e = prog[id]
  local text = o.title .. ((o.message and o.message ~= "") and (" · " .. o.message) or "")
  local now = T.now()
  if not e then
    if o.done then return end
    e = store.push({
      id = store.next_id(), level = "info", src = o.src, msg = text, key = "progress:" .. id, rid = "progress:" .. id,
      count = 1, t = now, t0 = now, read = false, kind = "progress", progress = (o.percentage or 0) / 100,
    })
    prog[id] = e
    store.log("info", now)
    return M.route(e)
  end
  e.t = now
  if o.done then
    prog[id] = nil
    e.progress, e.level, e.msg = nil, "success", text
    if index(S.vis, e) then
      e.expire = uv.now() + (cfg().levels.success.ttl or 2500)
      schedule_expiry()
    end
  else
    e.progress = o.percentage and o.percentage / 100 or e.progress
    e.msg = text
  end
  if index(S.vis, e) then M.relayout() else centre_refresh() end
  changed()
end

-- Public actions ------------------------------------------------------------

function M.dismiss()
  for _, e in ipairs(S.vis) do
    if e.level == "error" then e.read = true end
  end
  S.vis, S.held = {}, {}
  schedule_expiry()
  M.relayout()
  changed()
end

function M.set_focus(on)
  if on == nil then on = not S.focus end
  S.focus = on
  if on then
    local keep = {}
    for _, e in ipairs(S.vis) do
      if e.level == "error" then keep[#keep + 1] = e end
    end
    S.vis = keep
    M.relayout()
  end
  changed()
  return on
end

function M.set_layout(name)
  if not layouts[name] or name == "area" then return false end
  render.clear()
  cfg().layout = name
  M.relayout()
  return true
end

function M.set_motion(name)
  if not vim.tbl_contains(config.MOTIONS, name) then return false end
  cfg().motion = name
  return true
end

function M.mute(src, on)
  if on == nil then on = not S.muted[src] end
  S.muted[src] = on or nil
  if on then
    local keep = {}
    for _, e in ipairs(S.vis) do
      if e.src ~= src then keep[#keep + 1] = e end
    end
    S.vis = keep
    M.relayout()
  end
  return on
end

function M.open(mode) require("murmur.centre").open(mode) end
function M.close() require("murmur.centre").close() end
function M.toggle(mode) require("murmur.centre").toggle(mode) end

function M.counts()
  return { unread = store.unread(), held = #S.held, focus = S.focus, visible = #S.vis }
end

-- For a statusline: "◆ 3 new", "⏸ 2", "focus"; empty when there is nothing to say.
function M.status()
  local c, t = M.counts(), {}
  if c.focus then t[#t + 1] = "focus" end
  if c.held > 0 then t[#t + 1] = "⏸ " .. c.held end
  if c.unread > 0 then t[#t + 1] = "◆ " .. c.unread .. " new" end
  return table.concat(t, "  ")
end

function M.history() return store.entries end

local function release()
  local h = S.held
  S.held = {}
  for i, e in ipairs(h) do
    vim.defer_fn(function()
      if not S.centre and not quiet(e) then M.show(e) end
    end, (i - 1) * cfg().release_gap)
  end
  changed()
end

function M.setup(opts)
  config.setup(opts)
  require("murmur.hl").setup()
  if not M.did_setup then
    M.original_notify = vim.notify
    store.load()
    local g = api.nvim_create_augroup("murmur", { clear = true })
    api.nvim_create_autocmd("InsertEnter", {
      group = g,
      callback = function(ev)
        local bt = vim.bo[ev.buf].buftype
        if bt == "" or bt == "acwrite" then S.insert = true end
      end,
    })
    api.nvim_create_autocmd("InsertLeave", {
      group = g,
      callback = function()
        if not S.insert then return end
        S.insert = false
        release()
      end,
    })
    api.nvim_create_autocmd({ "VimResized", "TabNew", "TabClosed" }, {
      group = g,
      callback = function()
        M.relayout(true)
        centre_refresh()
      end,
    })
    api.nvim_create_autocmd("OptionSet", {
      group = g,
      pattern = { "showtabline", "laststatus", "cmdheight" },
      callback = function() M.relayout(true) end,
    })
    api.nvim_create_autocmd("VimLeavePre", { group = g, callback = store.save })
  end
  M.did_setup = true
  if cfg().progress.enabled then require("murmur.progress").setup() end
  vim.notify = M.notify
  M.relayout(true)
end

-- Put the original vim.notify back (murmur keeps its history).
function M.restore()
  if M.original_notify then vim.notify = M.original_notify end
end

return M

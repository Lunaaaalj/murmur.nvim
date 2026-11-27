-- The history: every entry ever routed, newest first, plus the activity log
-- (one record per notify call, repeats included) the Log centre draws.
local T = require("murmur.text")
local M = {}

---@class murmur.Entry
---@field id integer
---@field level "error"|"warn"|"info"|"success"|"debug"
---@field src string
---@field msg string
---@field key string        dedupe key (src|msg unless given)
---@field rid? string       replace id (nvim-notify `replace`, noice message ids, progress tokens)
---@field count integer
---@field t integer         last time (ms)
---@field t0 integer        first time (ms)
---@field read boolean
---@field progress? number  0..1 while a progress task runs
---@field kind "msg"|"progress"
---@field detail? string[]
---@field action? { label: string, fn?: function }
---@field expire? number    toast expiry (ms), math.huge = sticky

M.entries = {} ---@type murmur.Entry[]
M.activity = {} ---@type { t: integer, level: string }[]
M.last_look = 0 -- when a centre was last closed
local seq = 0

local function cfg() return require("murmur.config").options end

function M.next_id()
  seq = seq + 1
  return seq
end

function M.get(id)
  for _, e in ipairs(M.entries) do
    if e.id == id then return e end
  end
end

function M.by_rid(rid)
  if not rid then return end
  for _, e in ipairs(M.entries) do
    if e.rid == rid then return e end
  end
end

-- An entry to merge a repeat into: same key, seen within `dedupe` ms.
function M.dupe(key, now)
  local win = cfg().dedupe
  if not win then return end
  for _, e in ipairs(M.entries) do
    if e.key == key and e.kind == "msg" and now - e.t < win then return e end
  end
end

function M.push(e)
  table.insert(M.entries, 1, e)
  local max = cfg().history.max
  while #M.entries > max do table.remove(M.entries) end
  return e
end

function M.log(level, now)
  M.activity[#M.activity + 1] = { t = now, level = level }
  if #M.activity > 600 then table.remove(M.activity, 1) end
end

function M.remove(e)
  for i, x in ipairs(M.entries) do
    if x == e then return table.remove(M.entries, i) end
  end
end

function M.clear()
  M.entries = {}
  M.activity = {}
end

function M.unread()
  local n = 0
  for _, e in ipairs(M.entries) do
    if not e.read then n = n + 1 end
  end
  return n
end

-- Newest activity first (dedupe moves `t`, not the position).
function M.sorted(filter)
  local out = {}
  for _, e in ipairs(M.entries) do
    if not filter or filter(e) then out[#out + 1] = e end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    return a.id > b.id
  end)
  return out
end

-- Persistence ------------------------------------------------------------

function M.path() return vim.fn.stdpath("state") .. "/murmur/history.json" end

function M.save()
  if not cfg().history.persist then return end
  local out = {}
  for _, e in ipairs(M.entries) do
    if e.kind == "msg" or e.progress == nil then
      out[#out + 1] = {
        level = e.level, src = e.src, msg = e.msg, key = e.key, count = e.count,
        t = e.t, t0 = e.t0, detail = e.detail, action = e.action and e.action.label or nil,
      }
    end
  end
  local path = M.path()
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local ok, json = pcall(vim.json.encode, { version = 1, last_look = M.last_look, entries = out })
  if ok then pcall(vim.fn.writefile, { json }, path) end
end

function M.load()
  if not cfg().history.persist then return end
  local ok, lines = pcall(vim.fn.readfile, M.path())
  if not ok or not lines[1] then return end
  local ok2, data = pcall(vim.json.decode, table.concat(lines, "\n"))
  if not ok2 or type(data) ~= "table" or type(data.entries) ~= "table" then return end
  M.last_look = tonumber(data.last_look) or 0
  local loaded = {}
  for _, x in ipairs(data.entries) do
    if type(x) == "table" and type(x.msg) == "string" then
      loaded[#loaded + 1] = {
        id = M.next_id(), level = x.level or "info", src = x.src or "nvim", msg = x.msg,
        key = x.key or ((x.src or "") .. "|" .. x.msg), count = x.count or 1,
        t = x.t or T.now(), t0 = x.t0 or x.t or T.now(), read = true, kind = "msg",
        detail = type(x.detail) == "table" and x.detail or nil,
        -- the function can't be saved; the label says what it was
        action = x.action and { label = x.action } or nil,
      }
    end
  end
  -- anything already in memory (sent before setup) stays on top
  for _, e in ipairs(loaded) do M.entries[#M.entries + 1] = e end
end

return M

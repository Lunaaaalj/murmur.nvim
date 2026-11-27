-- Headless test suite: `make test`. A tiny test()/eq() harness; XDG dirs point
-- at a temp dir (Makefile), so the history file never touches your state.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
vim.cmd("runtime plugin/murmur.lua")
vim.o.swapfile = false
vim.o.columns, vim.o.lines = 120, 40
vim.o.showtabline = 2
vim.o.laststatus = 3

local api = vim.api
local passed, failed = 0, {}

local function eq(a, b, msg)
  if not vim.deep_equal(a, b) then
    error(("%s\n  expected: %s\n  got:      %s"):format(msg or "not equal", vim.inspect(b), vim.inspect(a)), 2)
  end
end
local function ok(v, msg) if not v then error(msg or "expected truthy", 2) end end

local m = require("murmur")
local store = require("murmur.store")
local render = require("murmur.render")
local config = require("murmur.config")
local T = require("murmur.text")
m.setup({ motion = "none", layout = "stack", history = { persist = true }, progress = { delay = 0 } })

local function reset(over)
  require("murmur.centre").close(true)
  render.clear()
  if render.recs.centre then render.remove(render.recs.centre) end
  store.clear()
  store.last_look = 0
  m.state.vis, m.state.held, m.state.focus, m.state.insert, m.state.muted, m.state.centre = {}, {}, false, false, {}, false
  config.setup(vim.tbl_deep_extend("force", { motion = "none", layout = "stack", progress = { delay = 0 } }, over or {}))
end

local function test(name, fn, over)
  reset(over)
  local okk, err = xpcall(fn, debug.traceback)
  if okk then passed = passed + 1 else failed[#failed + 1] = name .. "\n" .. err end
end

local function floats()
  local out = {}
  for _, w in ipairs(api.nvim_list_wins()) do
    local c = api.nvim_win_get_config(w)
    if c.relative ~= "" then out[#out + 1] = { win = w, cfg = c, text = api.nvim_buf_get_lines(api.nvim_win_get_buf(w), 0, -1, false) } end
  end
  return out
end

-- text ------------------------------------------------------------------------

test("text: fit, pad, wrap, cut_line", function()
  eq(T.fit("hello world", 8), "hello w…")
  eq(T.fit("hi", 8), "hi")
  eq(T.pad("ab", 4), "ab  ")
  eq(T.wrap("one two three four", 9), { "one two", "three", "four" })
  local line = T.cut_line({ { "abc", "A" }, { "def", "B" } }, 4)
  eq(line[1][1], "abc")
  eq(line[2][1], "d")
  eq(T.len({ { "✕" }, { " x" } }), 3)
end)

test("level names and numbers", function()
  eq(m.level(vim.log.levels.ERROR), "error")
  eq(m.level(vim.log.levels.WARN), "warn")
  eq(m.level(vim.log.levels.TRACE), "debug")
  eq(m.level("WARNING"), "warn")
  eq(m.level(nil), "info")
end)

test("source is inferred from the calling module", function()
  -- a chunk named like a config module
  local f = load("return function() local s = require('murmur').source_of(2) return s end", "@/x/.config/nvim/lua/pdfview/viewer.lua")()
  eq(f(), "pdfview")
  local g = load("return function() local s = require('murmur').source_of(2) return s end", "@/x/.config/nvim/lua/plugins/dap.lua")()
  eq(g(), "dap")
end)

-- model -----------------------------------------------------------------------

test("repeats merge into one entry with a count", function()
  for _ = 1, 3 do vim.notify("Session saved", vim.log.levels.INFO, { title = "persist" }) end
  eq(#store.entries, 1)
  eq(store.entries[1].count, 3)
  eq(#m.state.vis, 1)
  eq(#store.activity, 3, "the activity log counts every call")
end)

test("dedupe off keeps every message", function()
  for _ = 1, 3 do vim.notify("Session saved", vim.log.levels.INFO, { title = "persist" }) end
  eq(#store.entries, 3)
end, { dedupe = false })

test("replace updates in place (nvim-notify compatible)", function()
  local r = vim.notify("step 1", vim.log.levels.INFO, { title = "x" })
  vim.notify("step 2", vim.log.levels.INFO, { title = "x", replace = r })
  eq(#store.entries, 1)
  eq(store.entries[1].msg, "step 2")
  eq(store.entries[1].count, 1)
end)

test("debug goes to the centre only, read", function()
  vim.notify("noise", vim.log.levels.DEBUG, { title = "sounds" })
  eq(#m.state.vis, 0)
  eq(#store.entries, 1)
  eq(store.unread(), 0)
end)

test("focus mode: only errors pop up, the rest count as unread", function()
  m.set_focus(true)
  vim.notify("a warning", vim.log.levels.WARN, { title = "pdfview" })
  vim.notify("an error", vim.log.levels.ERROR, { title = "conform" })
  eq(#m.state.vis, 1)
  eq(m.state.vis[1].level, "error")
  eq(store.unread(), 2)
  eq(m.status(), "focus  ◆ 2 new")
end)

test("muted sources stay quiet", function()
  m.mute("header_art", true)
  vim.notify("too small", vim.log.levels.WARN, { title = "header_art" })
  eq(#m.state.vis, 0)
  eq(store.unread(), 0)
end)

test("insert mode holds toasts until InsertLeave (errors pass)", function()
  m.state.insert = true
  vim.notify("held", vim.log.levels.INFO, { title = "git" })
  vim.notify("now", vim.log.levels.ERROR, { title = "conform" })
  eq(#m.state.held, 1)
  eq(#m.state.vis, 1)
  api.nvim_exec_autocmds("InsertLeave", {})
  ok(vim.wait(500, function() return #m.state.vis == 2 end), "held toast was not released")
  eq(#m.state.held, 0)
end)

test("toasts expire after their ttl; errors stay", function()
  vim.notify("short", vim.log.levels.INFO, { title = "a" })
  vim.notify("sticky", vim.log.levels.ERROR, { title = "b" })
  ok(vim.wait(600, function() return #m.state.vis == 1 end), "info did not expire")
  eq(m.state.vis[1].msg, "sticky")
end, { levels = { info = { ttl = 50 } } })

test("progress: one entry, updated, then success", function()
  local P = require("murmur.progress")
  P.handle(1, "lua_ls", "t1", { kind = "begin", title = "Loading workspace", percentage = 0 })
  ok(vim.wait(200, function() return #store.entries == 1 end), "progress never showed")
  P.handle(1, "lua_ls", "t1", { kind = "report", percentage = 50 })
  eq(store.entries[1].progress, 0.5)
  P.handle(1, "lua_ls", "t1", { kind = "end", message = "412 files" })
  eq(#store.entries, 1)
  eq(store.entries[1].level, "success")
  eq(store.entries[1].msg, "Loading workspace · 412 files")
  eq(store.entries[1].progress, nil)
end)

test("progress shorter than the delay never shows", function()
  local P = require("murmur.progress")
  P.handle(1, "lua_ls", "t2", { kind = "begin", title = "Diagnosing" })
  P.handle(1, "lua_ls", "t2", { kind = "end" })
  vim.wait(300)
  eq(#store.entries, 0)
end, { progress = { delay = 100 } })

-- layouts / render ---------------------------------------------------------------

test("stack: three lines, then a +N more line", function()
  for i = 1, 5 do vim.notify("message " .. i, vim.log.levels.INFO, { title = "s" .. i }) end
  local f = floats()
  eq(#f, 4)
  local rows = {}
  for _, x in ipairs(f) do rows[#rows + 1] = x.cfg.row end
  table.sort(rows)
  eq(rows, { 1, 2, 3, 4 })
  local more
  for _, x in ipairs(f) do if x.text[1]:find("+2 more", 1, true) then more = x end end
  ok(more, "no +N more line")
end)

test("island: centred on the tabline row, one float that grows to fit", function()
  vim.notify("short", vim.log.levels.INFO, { title = "a" })
  local f = floats()
  eq(#f, 1)
  eq(f[1].cfg.row, 0)
  local w1 = f[1].cfg.width
  eq(f[1].cfg.col, math.floor((120 - w1) / 2))
  vim.notify("a much longer message than the first one", vim.log.levels.INFO, { title = "b" })
  f = floats()
  eq(#f, 1, "the island stays one window")
  ok(f[1].cfg.width > w1, "the island did not grow")
  ok(f[1].text[1]:find("+1", 1, true), "no +N chip")
end, { layout = "island", island = { caps = { "", "" } } })

test("ledger: one card per source", function()
  vim.notify("one", vim.log.levels.INFO, { title = "git" })
  vim.notify("two", vim.log.levels.INFO, { title = "git" })
  vim.notify("three", vim.log.levels.WARN, { title = "lsp" })
  local f = floats()
  eq(#f, 2)
end, { layout = "ledger" })

test("rail: one line above the statusline, errors win", function()
  vim.notify("err", vim.log.levels.ERROR, { title = "conform" })
  vim.notify("info", vim.log.levels.INFO, { title = "git" })
  local f = floats()
  eq(#f, 1)
  eq(f[1].cfg.row, 40 - 1 - 1 - 1) -- lines - cmdheight - statusline - 1
  ok(f[1].text[1]:find("err", 1, true))
end, { layout = "rail" })

test("multi-line messages render in every layout and centre", function()
  local msg = "# Plugin Updates\n- **mini.nvim**\n- **gitsigns.nvim**"
  for _, layout in ipairs({ "stack", "rail", "ledger", "island" }) do
    m.set_layout(layout)
    vim.notify(msg .. layout, vim.log.levels.INFO, { title = "lazy.nvim" })
    ok(floats()[1], layout .. ": no float")
  end
  for _, mode in ipairs({ "drawer", "log", "glance" }) do
    m.open(mode)
    ok(vim.bo.filetype == "murmur", mode .. " did not open")
  end
  require("murmur.centre").close(true)
end)

test("wipe reveals the text over the frame", function()
  vim.notify("revealed text", vim.log.levels.INFO, { title = "a" })
  local f = floats()
  eq(#f, 1)
  ok(not f[1].text[1]:find("revealed", 1, true), "text should start hidden")
  ok(vim.wait(1000, function()
    local g = floats()
    return g[1] and g[1].text[1]:find("revealed text", 1, true) ~= nil
  end, 10), "never fully revealed")
end, { motion = "wipe", layout = "island", island = { caps = { "", "" } } })

test("slide enters from the right edge", function()
  vim.notify("sliding", vim.log.levels.INFO, { title = "a" })
  ok(vim.wait(1000, function()
    local g = floats()
    return g[1] and g[1].cfg.col == 120 - 60 - 1 and g[1].cfg.width == 60
  end, 10), "never reached its place")
end, { motion = "slide" })

-- centre ---------------------------------------------------------------------------

test("drawer opens focused, selects with j/k, closes back", function()
  local prev = api.nvim_get_current_win()
  vim.notify("first", vim.log.levels.WARN, { title = "a", detail = { "detail line" } })
  vim.notify("second", vim.log.levels.INFO, { title = "b" })
  m.open("drawer")
  local C = require("murmur.centre")
  ok(C.rec and C.rec.win, "no drawer window")
  eq(api.nvim_get_current_win(), C.rec.win)
  eq(vim.bo.filetype, "murmur")
  eq(#m.state.vis, 0, "toasts step aside")
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  ok(text:find("Notifications", 1, true))
  eq(C.sel, store.sorted()[1].id)
  api.nvim_feedkeys("j", "x", false)
  eq(C.sel, store.sorted()[2].id)
  text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  ok(text:find("detail line", 1, true), "the selected entry shows its detail")
  vim.notify("while open", vim.log.levels.INFO, { title = "c" })
  eq(#m.state.vis, 0, "new entries go to the open centre")
  api.nvim_feedkeys("q", "x", false)
  eq(C.rec, nil)
  eq(api.nvim_get_current_win(), prev)
  ok(store.last_look > 0)
end)

test("drawer runs the entry's action", function()
  local ran = false
  vim.notify("x", vim.log.levels.ERROR, { title = "a", action = { label = "go", fn = function() ran = true end } })
  m.open("drawer")
  api.nvim_feedkeys("\r", "x", false)
  ok(vim.wait(200, function() return ran end), "action did not run")
end)

test("log and glance render", function()
  vim.notify("one", vim.log.levels.WARN, { title = "pdfview" })
  vim.notify("two", vim.log.levels.INFO, { title = "git" })
  m.open("log")
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  ok(text:find("Notification log", 1, true) and text:find("last 60 s", 1, true))
  m.open("glance")
  text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  ok(text:find("Since you looked", 1, true))
  ok(text:find("pdfview", 1, true) and text:find("git", 1, true))
  require("murmur.centre").close(true)
end)

test("history persists", function()
  vim.notify("remember me", vim.log.levels.WARN, { title = "a", action = { label = "go", fn = function() end } })
  store.save()
  store.clear()
  store.load()
  eq(#store.entries, 1)
  eq(store.entries[1].msg, "remember me")
  eq(store.entries[1].action.label, "go")
  eq(store.entries[1].action.fn, nil)
end)

test(":Murmur subcommands", function()
  vim.cmd("Murmur layout ledger")
  eq(config.options.layout, "ledger")
  vim.cmd("Murmur motion grow")
  eq(config.options.motion, "grow")
  vim.cmd("Murmur focus on")
  eq(m.state.focus, true)
  vim.cmd("Murmur focus off")
  eq(m.state.focus, false)
end)

print(("%d passed, %d failed"):format(passed, #failed))
for _, f in ipairs(failed) do print("\nFAIL " .. f) end
vim.cmd(#failed == 0 and "qa!" or "cq")

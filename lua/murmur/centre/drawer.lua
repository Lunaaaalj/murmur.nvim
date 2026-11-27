-- Drawer: a full-height list on the right. Entries are grouped "new since you
-- looked" / "earlier" (or by source, `g`); the selected one expands in place
-- with its detail lines and its action. j/k move entry by entry.
local api = vim.api
local store = require("murmur.store")
local layouts = require("murmur.layouts")
local T = require("murmur.text")

local D = { edge = "right", cursorline = false }

local function cfg() return require("murmur.config").options end

function D.rect(A)
  local W = math.min(cfg().drawer.width, A.cols)
  return { x = A.cols - W, y = A.top, w = W, h = A.bottom - A.top + 1 }
end

function D.render(C, buf, W)
  local S = require("murmur").state
  local icons = cfg().icons
  local iw = W - 2
  local list = C.list()
  local sel = C.selected(list)
  C.sel = sel and sel.id or nil
  local lines, owners, starts = {}, {}, {}
  local function add(line, id)
    lines[#lines + 1] = line
    owners[#lines] = id
  end

  local new = 0
  for _, e in ipairs(store.entries) do if e.t > S.cut then new = new + 1 end end
  local meta = ("%d total · %d new%s"):format(#store.entries, new, S.focus and " · focus" or "")
  add({ { " " }, { "Notifications", "MurmurTitle" }, { string.rep(" ", math.max(1, iw - 13 - T.w(meta))) }, { meta, "MurmurMuted" } })

  local c = C.counts()
  local chips = { { " " } }
  for _, f in ipairs({ { "all", "all" }, { "error", icons.error }, { "warn", icons.warn }, { "info", icons.info } }) do
    chips[#chips + 1] = { " " .. f[2] .. " " .. c[f[1]] .. " ", C.filter == f[1] and "MurmurChipOn" or "MurmurChip" }
    chips[#chips + 1] = { " " }
  end
  local g = "by " .. C.group
  chips[#chips + 1] = { string.rep(" ", math.max(1, W - 1 - T.len(chips) - T.w(g))) }
  chips[#chips + 1] = { g, "MurmurMuted" }
  add(chips)

  local function rule(text)
    add({ { " ── " .. text .. " " .. string.rep("─", math.max(0, iw - 4 - T.w(text))), "MurmurFaint" } })
  end

  local function entry(e)
    starts[e.id] = #lines + 1
    local is = e == sel
    local head = { { e.t > S.cut and "▎" or " ", "MurmurUnread" }, layouts.icon(e), { " " }, { e.src, is and "MurmurTitle" or "MurmurSource" } }
    if e.count > 1 then head[#head + 1] = { " ×" .. e.count, "MurmurAccent" } end
    if S.muted[e.src] then head[#head + 1] = { " muted", "MurmurFaint" } end
    local ago = T.ago(e.t)
    head[#head + 1] = { string.rep(" ", math.max(1, W - 1 - T.len(head) - T.w(ago))) }
    head[#head + 1] = { ago, "MurmurFaint" }
    add(head, e.id)
    local body = T.wrap(e.msg, iw - 3)
    if not is and #body > 2 then body = { body[1], T.fit(body[2] .. " …", iw - 3) } end
    for _, l in ipairs(body) do add({ { "   " }, { l, not is and "MurmurMuted" or nil } }, e.id) end
    if e.progress then
      local bar = { { "   " } }
      vim.list_extend(bar, layouts.bar(e.progress, 16))
      add(bar, e.id)
    end
    if is then
      for _, d in ipairs(e.detail or {}) do
        for _, l in ipairs(T.wrap(d, iw - 5)) do add({ { "   │ ", "MurmurFaint" }, { l, "MurmurMuted" } }, e.id) end
      end
      local acts = { { "   " } }
      if e.action then acts[#acts + 1] = { "⏎ " .. e.action.label, "MurmurAccent" } acts[#acts + 1] = { "  " } end
      acts[#acts + 1] = { "y yank  m mute  d delete", "MurmurKey" }
      add(T.fit_line(acts, W - 1), e.id)
    end
  end

  if #list == 0 then
    add({})
    add({ { "  " }, { #store.entries > 0 and "Nothing at this level." or "Nothing yet.", "MurmurMuted" } })
  elseif C.group == "time" then
    local a, b = {}, {}
    for _, e in ipairs(list) do table.insert(e.t > S.cut and a or b, e) end
    if #a > 0 then
      rule(S.cut > 0 and ("new since " .. T.clock(S.cut)) or "new")
      for _, e in ipairs(a) do entry(e) end
    end
    if #b > 0 then
      rule("earlier")
      for _, e in ipairs(b) do entry(e) end
    end
  else
    local src
    for _, e in ipairs(list) do
      if e.src ~= src then
        src = e.src
        local n = 0
        for _, x in ipairs(list) do if x.src == src then n = n + x.count end end
        rule(src .. " · " .. n)
      end
      entry(e)
    end
  end

  add({})
  add({ { " " .. (C.note or "j/k move · ⏎ action · f filter · g group · x clear · q close"), C.note and "MurmurAccent" or "MurmurKey" } })
  T.paint(buf, C.ns, lines)
  if sel and starts[sel.id] then
    local i = starts[sel.id]
    while owners[i] == sel.id do
      api.nvim_buf_set_extmark(buf, C.ns, i - 1, 0, { line_hl_group = "MurmurSel", priority = 50 })
      i = i + 1
    end
  end
  return owners, starts
end

-- Keep the cursor on the selected entry's first line (unless it's already inside it).
function D.place_cursor(C, win)
  local s = C.sel and C.starts[C.sel]
  if not s then return end
  local line = api.nvim_win_get_cursor(win)[1]
  if C.owners[line] ~= C.sel then pcall(api.nvim_win_set_cursor, win, { s, 0 }) end
  -- show the whole selected entry
  api.nvim_win_call(win, function()
    local last = s
    while C.owners[last + 1] == C.sel do last = last + 1 end
    local top, bot = vim.fn.line("w0"), vim.fn.line("w$")
    if last > bot then vim.fn.winrestview({ topline = math.max(1, math.min(s, last - api.nvim_win_get_height(win) + 1)) }) end
    if s < top then vim.fn.winrestview({ topline = s }) end
  end)
end

return D

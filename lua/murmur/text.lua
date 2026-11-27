-- Cell-width text helpers and the painter. A "line" is a list of segments
-- { text, hl, bg = group? }: `hl` colours the text, `bg` (optional) is painted
-- under it at a lower priority, so a level colour keeps the pill's background.
local M = {}
local fn, api = vim.fn, vim.api

function M.w(s) return fn.strdisplaywidth(s) end

-- Cut `s` to at most `w` cells; `ell` appends "…" when something was cut.
local function cut(s, w, ell)
  if w <= 0 then return "" end
  if M.w(s) <= w then return s end
  local limit = ell and w - 1 or w
  local out, cw = {}, 0
  for i = 0, fn.strchars(s) - 1 do
    local ch = fn.strcharpart(s, i, 1)
    local chw = M.w(ch)
    if cw + chw > limit then break end
    out[#out + 1] = ch
    cw = cw + chw
  end
  return table.concat(out) .. (ell and "…" or "")
end
function M.fit(s, w) return cut(s, w, true) end
function M.cut(s, w) return cut(s, w, false) end

function M.pad(s, w)
  local d = w - M.w(s)
  if d < 0 then return M.fit(s, w) end
  return s .. string.rep(" ", d)
end

function M.lpad(s, w)
  local d = w - M.w(s)
  if d < 0 then return M.fit(s, w) end
  return string.rep(" ", d) .. s
end

-- Word-wrap to `w` cells; words longer than a line are cut hard.
function M.wrap(s, w)
  local out = {}
  for _, para in ipairs(vim.split(s, "\n", { plain = true })) do
    local cur = ""
    for word in para:gmatch("%S+") do
      if cur == "" then
        cur = word
      elseif M.w(cur) + 1 + M.w(word) <= w then
        cur = cur .. " " .. word
      else
        out[#out + 1] = cur
        cur = word
      end
      while M.w(cur) > w do
        out[#out + 1] = M.cut(cur, w)
        cur = fn.strcharpart(cur, fn.strchars(M.cut(cur, w)))
      end
    end
    out[#out + 1] = cur
  end
  return out
end

-- First non-empty line. One return value on purpose: it is used inside
-- segment constructors, where a second value would become the highlight.
function M.first_line(s)
  local lines = vim.split(s, "\n", { plain = true, trimempty = true })
  return (lines[1] or "")
end

function M.len(line)
  local n = 0
  for _, s in ipairs(line) do n = n + M.w(s[1]) end
  return n
end

local function trunc(line, w, ell)
  local out, left = {}, w
  for _, s in ipairs(line) do
    if left <= 0 then break end
    local t = cut(s[1], left, ell and M.w(s[1]) > left)
    out[#out + 1] = { t, s[2], bg = s.bg }
    left = left - M.w(t)
  end
  return out
end
-- Fit a line into `w` cells, "…" on the segment that is cut.
function M.fit_line(line, w) return trunc(line, w, true) end
-- Hard cut, for the wipe reveal.
function M.cut_line(line, w) return trunc(line, w, false) end

-- Write `lines` into `buf` with their highlights (namespace `ns`).
function M.paint(buf, ns, lines)
  local text, marks = {}, {}
  for i, line in ipairs(lines) do
    local parts, col = {}, 0
    for _, s in ipairs(line) do
      parts[#parts + 1] = s[1]
      local e = col + #s[1]
      if e > col then
        if s.bg then marks[#marks + 1] = { i - 1, col, e, s.bg, 100 } end
        if s[2] then marks[#marks + 1] = { i - 1, col, e, s[2], 110 } end
      end
      col = e
    end
    text[i] = table.concat(parts)
  end
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, text)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, m in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4], priority = m[5] })
  end
end

-- Wall clock in ms (entries are persisted, so not uv.now()).
function M.now()
  local sec, usec = (vim.uv or vim.loop).gettimeofday()
  return sec * 1000 + math.floor(usec / 1000)
end

function M.ago(t)
  local s = math.floor((M.now() - t) / 1000 + 0.5)
  if s < 5 then return "now" end
  if s < 60 then return s .. "s" end
  if s < 3600 then return math.floor(s / 60) .. "m" end
  if s < 86400 then return math.floor(s / 3600) .. "h" end
  return math.floor(s / 86400) .. "d"
end

function M.clock(t, secs) return os.date(secs and "%H:%M:%S" or "%H:%M", math.floor(t / 1000)) end

return M

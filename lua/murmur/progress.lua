-- LSP $/progress (Neovim 0.10+ LspProgress) as one line per task. A task
-- that ends within `progress.delay` ms never shows, so quick "Diagnosing"
-- passes while you type stay out of the way.
local api = vim.api
local M = {}
local pending = {}

local function cfg() return require("murmur.config").options.progress end

local function ignored(s)
  for _, p in ipairs(cfg().ignore or {}) do
    if s:find(p) then return true end
  end
  return false
end

function M.handle(client_id, name, token, v)
  local core = require("murmur")
  local id = client_id .. ":" .. tostring(token)
  local st = pending[id]
  if v.kind == "begin" then
    if ignored(name .. " " .. (v.title or "")) then return end
    st = { name = name, title = v.title or name, message = v.message, pct = v.percentage, shown = false }
    pending[id] = st
    vim.defer_fn(function()
      if pending[id] == st and not st.shown then
        st.shown = true
        core.progress(id, { src = name, title = st.title, message = st.message, percentage = st.pct })
      end
    end, cfg().delay)
  elseif st and v.kind == "report" then
    st.message = v.message or st.message
    st.pct = v.percentage or st.pct
    if st.shown then core.progress(id, { src = name, title = st.title, message = st.message, percentage = st.pct }) end
  elseif st and v.kind == "end" then
    pending[id] = nil
    if st.shown then core.progress(id, { src = name, title = st.title, message = v.message, done = true }) end
  end
end

function M.setup()
  if M.did or vim.fn.exists("##LspProgress") == 0 then return end
  M.did = true
  api.nvim_create_autocmd("LspProgress", {
    group = api.nvim_create_augroup("murmur_progress", { clear = true }),
    callback = function(ev)
      local d = ev.data
      local p = d and d.params
      local v = p and p.value
      if type(v) ~= "table" or not v.kind then return end
      local client = vim.lsp.get_client_by_id(d.client_id)
      M.handle(d.client_id, client and client.name or "lsp", p.token, v)
    end,
  })
end

return M

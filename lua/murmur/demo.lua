-- :Murmur demo — a scripted run of every kind of message, to see the layout,
-- the motion, merging and the centre without waiting for real events.
local M = {}

local function n(msg, level, opts)
  return function() require("murmur").notify(msg, level, opts) end
end

local L = vim.log.levels
M.script = {
  { 0, function()
    local id, steps = "demo:lsp", { 0, 12, 27, 41, 58, 70, 83, 94 }
    for i, p in ipairs(steps) do
      vim.defer_fn(function()
        require("murmur").progress(id, { src = "lua_ls", title = "Loading workspace", percentage = p })
      end, (i - 1) * 320)
    end
    vim.defer_fn(function()
      require("murmur").progress(id, { src = "lua_ls", title = "Loading workspace", message = "412 files", done = true })
    end, #steps * 320)
  end },
  { 700, n("py-demo-3fa2c1 ready (uv + ipykernel)", L.INFO, { title = "notebook" }) },
  { 1500, function()
    for i = 0, 5 do vim.defer_fn(n("Session saved", L.INFO, { title = "persist" }), i * 140) end
  end },
  { 2900, n('unknown font family "Inter": retrying with system fonts', L.WARN, {
    title = "pdfview", detail = { "typst compile --ignore-system-fonts -", "second run with system fonts: 108 ms" },
  }) },
  { 3900, n("Pushed main → origin · 3 commits", L.INFO, { title = "git", kind = "success" }) },
  { 4700, n("stylua: (21:3) unexpected token 'end'", L.ERROR, {
    title = "conform", detail = { "stylua exited 2", "format on save skipped" },
    action = { label = "show :messages", fn = function() vim.cmd("messages") end },
  }) },
  { 5900, n('"murmur demo" finished · 2m 14s', L.INFO, { title = "claude", kind = "success" }) },
  { 6500, n("afplay 4121 replaced by 4127", L.DEBUG, { title = "sounds" }) },
  { 7100, n("galaxy: window too small (38×14), skipped", L.WARN, { title = "header_art" }) },
  { 7400, n("galaxy: window too small (38×14), skipped", L.WARN, { title = "header_art" }) },
  { 8300, n("▶ Nils Frahm – Says", L.INFO, { title = "music" }) },
}

function M.run()
  for _, s in ipairs(M.script) do vim.defer_fn(s[2], s[1]) end
end

return M

local M = {}

function M.check()
  local h = vim.health
  h.start("murmur")
  if vim.fn.has("nvim-0.10") == 1 then h.ok("Neovim " .. tostring(vim.version())) else h.error("needs Neovim 0.10+") end
  local m = require("murmur")
  if not m.did_setup then return h.warn("setup() hasn't run, so vim.notify is not murmur's") end
  if vim.notify == m.notify then h.ok("vim.notify is murmur's") else h.warn("something replaced vim.notify after murmur's setup()") end
  local o = require("murmur.config").options
  h.info(("layout %s · motion %s · centre %s"):format(o.layout, o.motion, o.centre))
  if pcall(require, "telescope") then h.ok("Telescope: the inbox is a picker") else h.info("no Telescope: the inbox uses vim.ui.select") end
  if package.loaded["noice"] then
    local cfg = require("noice.config").options
    if cfg.notify and cfg.notify.enabled then h.warn("noice's notify is enabled: it replaces vim.notify too (set notify.enabled = false)") end
    if cfg.messages and cfg.messages.view == "murmur" then h.ok("noice routes messages to murmur") else h.info("noice messages go to view " .. tostring(cfg.messages and cfg.messages.view)) end
  end
  h.info(("%d entries in history (%s)"):format(#require("murmur.store").entries, require("murmur.store").path()))
end

return M

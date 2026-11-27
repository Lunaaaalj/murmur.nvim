-- :Murmur only; nothing runs until setup() (which replaces vim.notify).
if vim.g.loaded_murmur then return end
vim.g.loaded_murmur = true

local SUBS = { "drawer", "inbox", "log", "glance", "toggle", "dismiss", "focus", "clear", "layout", "motion", "demo" }

vim.api.nvim_create_user_command("Murmur", function(o)
  local m = require("murmur")
  local a = o.fargs
  local sub = a[1]
  if not sub or sub == "toggle" then return m.toggle(a[2]) end
  if sub == "drawer" or sub == "inbox" or sub == "log" or sub == "glance" then
    return m.open(sub)
  elseif sub == "dismiss" then
    return m.dismiss()
  elseif sub == "focus" then
    local on = ({ on = true, off = false })[a[2] or ""]
    on = m.set_focus(on)
    return vim.api.nvim_echo({ { "murmur: focus mode " .. (on and "on (only errors pop up)" or "off") } }, false, {})
  elseif sub == "clear" then
    require("murmur.store").clear()
    return m.changed()
  elseif sub == "layout" then
    if not m.set_layout(a[2] or "") then vim.api.nvim_echo({ { "murmur: layouts are stack, rail, ledger, island", "WarningMsg" } }, false, {}) end
    return
  elseif sub == "motion" then
    if not m.set_motion(a[2] or "") then vim.api.nvim_echo({ { "murmur: motions are slide, grow, wipe, none", "WarningMsg" } }, false, {}) end
    return
  elseif sub == "demo" then
    return require("murmur.demo").run()
  end
  vim.api.nvim_echo({ { "murmur: unknown subcommand " .. sub, "WarningMsg" } }, false, {})
end, {
  nargs = "*",
  desc = "murmur: notification centre",
  complete = function(lead, line)
    local args = vim.split(line, "%s+")
    local pool = SUBS
    if #args == 3 then
      pool = ({
        focus = { "on", "off", "toggle" },
        layout = { "stack", "rail", "ledger", "island" },
        motion = { "slide", "grow", "wipe", "none" },
        toggle = { "drawer", "log", "glance" },
      })[args[2]] or {}
    elseif #args > 3 then
      pool = {}
    end
    return vim.tbl_filter(function(s) return s:find(lead, 1, true) == 1 end, pool)
  end,
})

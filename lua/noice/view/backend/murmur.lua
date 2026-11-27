-- A noice.nvim view backend, so noice can route messages (msg_show,
-- lsp window/showMessage, …) to murmur:
--
--   require("noice").setup({
--     notify = { enabled = false },                 -- murmur owns vim.notify
--     messages = { view = "murmur", view_error = "murmur", view_warn = "murmur" },
--     lsp = { progress = { enabled = false }, message = { view = "murmur" } },
--     views = { murmur = { backend = "murmur" } },
--   })
--
-- noice requires "noice.view.backend.<name>", which resolves to this file
-- because murmur.nvim is on the runtimepath.
local View = require("noice.view")

---@class MurmurNoiceView: NoiceView
local MurmurView = View:extend("MurmurView")

local KIND = {
  emsg = "error", echoerr = "error", lua_error = "error", rpc_error = "error",
  wmsg = "warn",
}

function MurmurView:is_available() return pcall(require, "murmur") end

function MurmurView:update_options()
  self._opts = vim.tbl_deep_extend("force", { title = nil }, self._opts)
end

function MurmurView:show()
  local murmur = require("murmur")
  for _, m in ipairs(self._messages) do
    local content = m:content()
    if content and not content:match("^%s*$") then
      local level = m.level or KIND[m.kind] or "info"
      -- a message's own title (lsp: the client); noice's view titles
      -- ("Messages", "Notification") say nothing about the sender
      local title = m.opts.title
      if not title or title == "" or title == "Messages" or title == "Notification" then
        title = (m.event == "lsp" and "lsp") or "nvim"
      end
      murmur.notify(content, level, { title = title, id = "noice:" .. m.id })
    end
  end
  self:clear()
end

function MurmurView:hide() end

return MurmurView

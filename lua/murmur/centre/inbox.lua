-- Inbox: a Telescope picker over the whole history. Each entry's ordinal is
-- "src:<source> lvl:<level> <message>", so typing `src:pdfview` or `lvl:warn`
-- narrows it like any fuzzy query. The preview is the full message, the
-- detail lines, first/last time and the action.
--   <CR> run the action   <C-y> yank   <M-m> mute the source   <M-d> delete
-- Without Telescope it falls back to vim.ui.select.
local store = require("murmur.store")
local layouts = require("murmur.layouts")
local T = require("murmur.text")

local I = {}

local function C() return require("murmur.centre") end

local function preview_lines(e)
  local icons = require("murmur.config").options.icons
  local lines = {
    { { icons[e.level] .. " " .. e.level:upper(), layouts.LVL[e.level] }, { " · ", "MurmurFaint" }, { e.src, "MurmurTitle" } },
    { { e.count > 1 and ("%d× · first %s · last %s"):format(e.count, T.clock(e.t0, true), T.clock(e.t, true)) or T.clock(e.t, true), "MurmurMuted" },
      { require("murmur").state.muted[e.src] and " · muted" or "", "MurmurFaint" } },
    {},
  }
  for _, l in ipairs(vim.split(e.msg, "\n", { plain = true })) do lines[#lines + 1] = { { l } } end
  if e.progress then lines[#lines + 1] = layouts.bar(e.progress, 20) end
  if e.detail then
    lines[#lines + 1] = {}
    for _, d in ipairs(e.detail) do lines[#lines + 1] = { { "│ ", "MurmurFaint" }, { d, "MurmurMuted" } } end
  end
  lines[#lines + 1] = {}
  if e.action then
    lines[#lines + 1] = { { "⏎ " .. e.action.label, "MurmurAccent" }, { e.action.fn and "" or "  (not available after a restart)", "MurmurFaint" } }
  end
  lines[#lines + 1] = { { "<C-y> yank · <M-m> mute " .. e.src .. " · <M-d> delete", "MurmurKey" } }
  return lines
end
I.preview_lines = preview_lines

local function fallback(list)
  vim.ui.select(list, {
    prompt = "Notifications",
    format_item = function(e)
      return ("%s %-10s %s%s"):format(require("murmur.config").options.icons[e.level], e.src, T.first_line(e.msg), e.count > 1 and (" ×" .. e.count) or "")
    end,
  }, function(e) if e then C().run(e) end end)
end

function I.open(opts)
  opts = opts or {}
  local list = store.sorted()
  local ok = pcall(require, "telescope")
  if not ok then return fallback(list) end
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local previewers = require("telescope.previewers")
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local entry_display = require("telescope.pickers.entry_display")

  local displayer = entry_display.create({
    separator = " ",
    items = { { width = 1 }, { width = 11 }, { remaining = true }, { width = 4 } },
  })
  local function finder()
    return finders.new_table({
      results = store.sorted(),
      entry_maker = function(e)
        return {
          value = e,
          ordinal = ("src:%s lvl:%s %s"):format(e.src, e.level, e.msg),
          display = function(ent)
            local x = ent.value
            local icon = layouts.icon(x)
            return displayer({
              { icon[1], icon[2] },
              { x.src, "MurmurSource" },
              T.first_line(x.msg) .. (x.count > 1 and (" ×" .. x.count) or ""),
              { T.ago(x.t), "MurmurFaint" },
            })
          end,
        }
      end,
    })
  end

  pickers.new({}, {
    prompt_title = "Notifications",
    default_text = opts.query,
    finder = finder(),
    sorter = conf.generic_sorter({}),
    previewer = previewers.new_buffer_previewer({
      title = "Detail",
      define_preview = function(self, entry)
        local buf = self.state.bufnr
        T.paint(buf, C().ns, preview_lines(entry.value))
        vim.bo[buf].modifiable = true
        local win = self.state.winid
        if win and vim.api.nvim_win_is_valid(win) then vim.wo[win].wrap = true end
      end,
    }),
    attach_mappings = function(bufnr, map)
      local function current()
        local s = state.get_selected_entry()
        return s and s.value
      end
      local function refresh()
        state.get_current_picker(bufnr):refresh(finder(), { reset_prompt = false })
      end
      actions.select_default:replace(function()
        local e = current()
        actions.close(bufnr)
        if e then C().run(e) end
      end)
      map({ "i", "n" }, "<C-y>", function()
        local e = current()
        if e then
          vim.fn.setreg('"', e.msg)
          pcall(vim.fn.setreg, "+", e.msg)
        end
      end)
      map({ "i", "n" }, "<M-m>", function()
        local e = current()
        if e then require("murmur").mute(e.src) refresh() end
      end)
      map({ "i", "n" }, "<M-d>", function()
        local e = current()
        if e then store.remove(e) refresh() require("murmur").changed() end
      end)
      return true
    end,
  }):find()
end

return I

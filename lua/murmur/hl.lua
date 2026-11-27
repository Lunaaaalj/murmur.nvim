-- Every group is a `default` link, so a colorscheme or your config wins.
-- The island caps are derived: their fg is the island's bg.
local api = vim.api
local M = {}

M.links = {
  MurmurNormal = "NormalFloat", -- toast surface
  MurmurErrorNormal = "MurmurNormal", -- an error toast's surface
  MurmurSliver = "Normal", -- the "+N more" line
  MurmurFlash = "Visual", -- a repeat, for a moment
  MurmurError = "DiagnosticError",
  MurmurWarn = "DiagnosticWarn",
  MurmurInfo = "DiagnosticInfo",
  MurmurSuccess = "DiagnosticOk",
  MurmurDebug = "Comment",
  MurmurSource = "Comment",
  MurmurMuted = "Comment",
  MurmurFaint = "NonText",
  MurmurAccent = "Special",
  MurmurTitle = "Title",
  MurmurIsland = "MurmurNormal", -- the pill (its bg)
  MurmurIslandError = "MurmurErrorNormal",
  MurmurIslandEdge = "TabLineFill", -- behind the caps (the tabline row)
  MurmurCentre = "NormalFloat", -- drawer / log / glance surface
  MurmurSel = "Visual", -- the selected entry
  MurmurUnread = "MurmurAccent", -- the bar left of new entries
  MurmurChip = "MurmurMuted",
  MurmurChipOn = "PmenuSel",
  MurmurKey = "MurmurFaint", -- key hints
}

local function bg_of(name)
  local h = api.nvim_get_hl(0, { name = name, link = false })
  return h.bg
end

function M.derive()
  for _, g in ipairs({ "MurmurIsland", "MurmurIslandError" }) do
    local cap = g .. "Cap"
    local cur = api.nvim_get_hl(0, { name = cap })
    if next(cur) == nil or cur.default or vim.g["murmur_derived_" .. cap] then
      local edge = bg_of("MurmurIslandEdge")
      api.nvim_set_hl(0, cap, { fg = bg_of(g) or bg_of("NormalFloat"), bg = edge })
      vim.g["murmur_derived_" .. cap] = true
    end
  end
end

function M.setup()
  for group, link in pairs(M.links) do
    api.nvim_set_hl(0, group, { link = link, default = true })
  end
  M.derive()
  if M.did then return end
  M.did = true
  api.nvim_create_autocmd("ColorScheme", {
    group = api.nvim_create_augroup("murmur_hl", { clear = true }),
    callback = function()
      for group, link in pairs(M.links) do
        api.nvim_set_hl(0, group, { link = link, default = true })
      end
      -- after every other ColorScheme handler (yours may set MurmurIsland)
      vim.schedule(function()
        M.derive()
        local r = package.loaded["murmur.render"]
        if r then
          for _, rec in pairs(r.recs) do
            rec.painted = nil
            if rec.win then r.apply(rec) end
          end
        end
      end)
    end,
  })
end

return M

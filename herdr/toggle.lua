-- Switch between the `editor` and `claude` tabs of the active herdr workspace. In herdr's config.toml:
--   [[keys.command]]
--   key = "alt+j"
--   type = "shell"
--   command = 'nvim -l ~/.config/nvim/herdr/toggle.lua'
local herdr = dofile(vim.fs.dirname(vim.fs.abspath(arg[0])) .. '/../lua/config/herdr.lua')
local ws, active = vim.env.HERDR_ACTIVE_WORKSPACE_ID, vim.env.HERDR_ACTIVE_TAB_ID

local result = herdr.call('tab', 'list', '--workspace', ws)
local target = 'claude'
for _, tab in ipairs(result and result.tabs or {}) do
  if tab.tab_id == active and tab.label == 'claude' then
    target = 'editor'
  end
end
local tab = herdr.tab(ws, target)
if tab then
  herdr.call('tab', 'focus', tab.tab_id)
end

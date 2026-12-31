local M = {}

local herdr = require 'config.herdr'

local in_herdr = vim.env.HERDR_ENV == '1'
local win32 = vim.fn.has 'win32' == 1

local group = vim.api.nvim_create_augroup('user.agent', { clear = true })

vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    require('claudecode.logger').setup { log_level = 'warn' }
  end,
})

local function ignored_args(cmd)
  local base = require('claudecode.terminal').defaults.terminal_cmd
  if not base or base == '' then
    base = 'claude'
  end
  return cmd ~= base and vim.trim(cmd:sub(#base + 1)) or nil
end

-- the HERDR_* ids are launch values, and nvim's pane may have been moved since
local function location()
  local result = herdr.call('pane', 'get', vim.env.HERDR_PANE_ID)
  local pane = result and result.pane or {}
  return pane.workspace_id or vim.env.HERDR_WORKSPACE_ID, pane.tab_id or vim.env.HERDR_TAB_ID
end

-- only a pane running claude: a plain shell could execute the pasted lines
local function claude_pane(ws, tab_id)
  local result = herdr.call('pane', 'list', '--workspace', ws)
  for _, pane in ipairs(result and result.panes or {}) do
    if pane.tab_id == tab_id and pane.agent == 'claude' then
      return pane.pane_id
    end
  end
end

local function warn_not_detected()
  vim.notify('Claude not detected in the claude tab: start it there, or :ClaudeCodeClose and retry', vim.log.levels.WARN)
end

-- Alt+J finds nvim's tab by this label; returns the current workspace
local function mark_editor()
  local ws, own = location()
  local result = herdr.call('tab', 'list', '--workspace', ws)
  for _, tab in ipairs(result and result.tabs or {}) do
    if tab.tab_id == own and tab.label ~= 'editor' and tab.label ~= 'claude' then
      herdr.call('tab', 'rename', tab.tab_id, 'editor')
    end
  end
  return ws
end

local function focus_claude(tab_id)
  mark_editor()
  herdr.call('tab', 'focus', tab_id)
end

local function start_failed(msg)
  vim.notify('Could not start Claude: ' .. msg, vim.log.levels.ERROR)
end

local function open(cmd, env, cfg, focus)
  local ws = mark_editor()
  local tab = herdr.tab(ws, 'claude')
  if tab then
    if focus == false then
      return
    end
    herdr.call('tab', 'focus', tab.tab_id)
    local ignored = ignored_args(cmd)
    if not claude_pane(ws, tab.tab_id) then
      warn_not_detected()
    elseif ignored then
      vim.notify(('Claude is already running, ignored %s'):format(ignored), vim.log.levels.WARN)
    end
    return
  end
  local args = { 'tab', 'create', '--workspace', ws, '--label', 'claude', '--cwd', cfg.cwd or vim.fn.getcwd() }
  table.insert(args, focus == false and '--no-focus' or '--focus')
  for name, value in pairs(env) do
    vim.list_extend(args, { '--env', name .. '=' .. value })
  end
  local created, err = herdr.call(unpack(args))
  if not created then
    return start_failed(err)
  end
  -- the pane runs a shell, so close the tab when Claude exits; the Windows form is untested (PowerShell pane shell)
  local line = cmd .. (win32 and '; & $env:HERDR_BIN_PATH tab close $env:HERDR_TAB_ID' or '; exit')
  local ran, run_err = herdr.call('pane', 'run', created.root_pane.pane_id, line)
  if not ran then
    herdr.call('tab', 'close', created.tab.tab_id)
    start_failed(run_err)
  end
end

-- claudecode.nvim terminal provider; no ensure_visible, so the plugin calls open(..., false)
local provider = {
  setup = function() end,
  open = open,
  simple_toggle = open,
  focus_toggle = open,
  close = function()
    local ws = location()
    local tab = herdr.tab(ws, 'claude')
    if tab then
      herdr.call('tab', 'close', tab.tab_id)
    end
  end,
  get_active_bufnr = function()
    return nil
  end,
  is_available = function()
    return true
  end,
}

require('claudecode').setup {
  terminal = {
    provider = in_herdr and provider or 'none',
  },
  focus_after_send = in_herdr,
  diff_opts = { layout = 'vertical', open_in_new_tab = false },
}

-- `tab focus` also switches the workspace, so leave a background one alone
local function workspace_focused()
  local result = herdr.call('workspace', 'get', (location()))
  return result and result.workspace and result.workspace.focused
end

if in_herdr then
  vim.api.nvim_create_autocmd('VimEnter', {
    group = group,
    callback = function()
      -- $NVIM: started inside an nvim terminal (e.g. lazygit's editor)
      if vim.env.NVIM or vim.fn.argc(-1) ~= 0 or #vim.api.nvim_list_uis() == 0 then
        return
      end
      local ws = mark_editor()
      local tab = herdr.tab(ws, 'claude')
      if tab and claude_pane(ws, tab.tab_id) then
        vim.notify 'Claude was started by an earlier nvim: run /ide in it to reconnect'
      elseif tab then
        warn_not_detected()
      else
        require('claudecode.terminal').ensure_visible()
      end
    end,
  })

  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'ClaudeCodeDiffOpened',
    callback = function()
      if workspace_focused() then
        local _, own = location()
        herdr.call('tab', 'focus', own)
      end
    end,
  })

  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'ClaudeCodeDiffClosed',
    callback = function()
      if vim.v.exiting == vim.NIL and workspace_focused() then
        local tab = herdr.tab((location()), 'claude')
        if tab then
          focus_claude(tab.tab_id)
        end
      end
    end,
  })
end

function M.send_diagnostics(scope)
  local lnum = vim.api.nvim_win_get_cursor(0)[1] - 1
  local diags = vim.diagnostic.get(0, scope == 'line' and { lnum = lnum } or nil)
  if #diags == 0 then
    vim.notify 'No diagnostics'
    return
  end
  table.sort(diags, function(a, b)
    return a.lnum == b.lnum and a.col < b.col or a.lnum < b.lnum
  end)
  local path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ':.')
  local lines = { ('Diagnostics in @%s:'):format(path) }
  for _, d in ipairs(diags) do
    local text = ('- L%d:%d [%s] %s'):format(d.lnum + 1, d.col + 1, vim.diagnostic.severity[d.severity], d.message)
    if d.source then
      text = text .. (' (%s)'):format(d.source)
    end
    table.insert(lines, text)
  end

  M.paste(table.concat(lines, '\n'))
end

-- into the Claude tab without Enter, else the clipboard
function M.paste(text)
  local warning
  if in_herdr then
    local ws = location()
    local tab = herdr.tab(ws, 'claude')
    local pane = tab and claude_pane(ws, tab.tab_id)
    if pane then
      local body = text:gsub('\27', '') -- must not end the bracketed paste early
      if win32 then
        body = body:gsub('\r?\n', '\r\n')
      end
      -- send-text writes raw bytes, so bracket the paste ourselves
      if herdr.call('pane', 'send-text', pane, '\27[200~' .. body .. '\27[201~') then
        focus_claude(tab.tab_id)
        return
      end
    end
    warning = tab and 'Claude is not ready in the claude tab: copied' or 'No Claude tab: copied, <leader>ac starts it'
  end
  vim.fn.setreg('+', text)
  if warning then
    vim.notify(warning, vim.log.levels.WARN)
  else
    vim.notify 'Copied: paste into Claude'
  end
end

local map = vim.keymap.set

map('n', '<leader>ac', '<Cmd>ClaudeCode<CR>', { desc = 'Toggle Claude' })
map('n', '<leader>af', '<Cmd>ClaudeCodeFocus<CR>', { desc = 'Focus Claude' })
map('n', '<leader>aC', '<Cmd>ClaudeCode --continue<CR>', { desc = 'Continue last Claude session' })
map('n', '<leader>aR', '<Cmd>ClaudeCode --resume<CR>', { desc = 'Resume a Claude session' })
map('n', '<leader>am', '<Cmd>ClaudeCodeSelectModel<CR>', { desc = 'Select Claude model' })
map('x', '<leader>as', '<Cmd>ClaudeCodeSend<CR>', { desc = 'Send selection to Claude' })
map('n', '<leader>ab', '<Cmd>ClaudeCodeAdd %<CR>', { desc = 'Add current file to Claude' })
map('n', '<leader>ae', function()
  M.send_diagnostics 'line'
end, { desc = 'Send line diagnostics to Claude' })
map('n', '<leader>aE', function()
  M.send_diagnostics 'buffer'
end, { desc = 'Send buffer diagnostics to Claude' })
map('n', '<leader>aa', '<Cmd>ClaudeCodeDiffAccept<CR>', { desc = 'Accept Claude diff' })
map('n', '<leader>ad', '<Cmd>ClaudeCodeDiffDeny<CR>', { desc = 'Reject Claude diff' })

return M

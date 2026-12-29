local M = {}

local in_tmux = vim.env.TMUX ~= nil
-- '=' stops tmux from prefix-matching another window name
local claude_window = ':=claude'

local group = vim.api.nvim_create_augroup('user.agent', { clear = true })

vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    require('claudecode.logger').setup { log_level = 'warn' }
  end,
})

local function tmux(args, stdin)
  return vim.system(vim.list_extend({ 'tmux' }, args), { text = true, stdin = stdin }):wait()
end

-- not `display -t`: it exits 0 for a missing window
local function has_claude_window()
  local out = tmux({ 'list-windows', '-F', '#{window_name}' }).stdout or ''
  return vim.list_contains(vim.split(out, '\n'), 'claude')
end

local function ignored_args(cmd)
  local base = require('claudecode.terminal').defaults.terminal_cmd
  if not base or base == '' then
    base = 'claude'
  end
  return cmd ~= base and vim.trim(cmd:sub(#base + 1)) or nil
end

local function open(cmd, env, cfg, focus)
  if has_claude_window() then
    if focus == false then
      return
    end
    tmux { 'select-window', '-t', claude_window }
    local ignored = ignored_args(cmd)
    if ignored then
      vim.notify(('Claude is already running, ignored %s'):format(ignored), vim.log.levels.WARN)
    end
    return
  end
  local args = { 'new-window', '-n', 'claude', '-c', cfg.cwd or vim.fn.getcwd() }
  if focus == false then
    table.insert(args, '-d')
  end
  for name, value in pairs(env) do
    vim.list_extend(args, { '-e', name .. '=' .. value })
  end
  table.insert(args, cmd)
  local result = tmux(args)
  if result.code ~= 0 then
    vim.notify('Could not start Claude: ' .. vim.trim(result.stderr or ''), vim.log.levels.ERROR)
  end
end

-- claudecode.nvim terminal provider; no ensure_visible, so the plugin calls open(..., false)
local provider = {
  setup = function() end,
  open = open,
  simple_toggle = open,
  focus_toggle = open,
  close = function()
    tmux { 'kill-window', '-t', claude_window }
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
    provider = in_tmux and provider or 'none',
  },
  focus_after_send = in_tmux,
  diff_opts = { layout = 'vertical', open_in_new_tab = false },
}

if in_tmux then
  vim.api.nvim_create_autocmd('VimEnter', {
    group = group,
    callback = function()
      -- $NVIM: started inside an nvim terminal (e.g. lazygit's editor)
      if vim.env.NVIM or vim.fn.argc(-1) ~= 0 or #vim.api.nvim_list_uis() == 0 then
        return
      end
      if has_claude_window() then
        vim.notify 'Claude was started by an earlier nvim: run /ide in it to reconnect'
      else
        require('claudecode.terminal').ensure_visible()
      end
    end,
  })

  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'ClaudeCodeDiffOpened',
    callback = function()
      tmux { 'select-window', '-t', vim.env.TMUX_PANE }
    end,
  })

  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'ClaudeCodeDiffClosed',
    callback = function()
      if vim.v.exiting == vim.NIL then
        tmux { 'select-window', '-t', claude_window }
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

-- into the Claude window without Enter, else the clipboard
function M.paste(text)
  if in_tmux then
    tmux({ 'load-buffer', '-b', 'agent', '-' }, text)
    if tmux({ 'paste-buffer', '-p', '-d', '-b', 'agent', '-t', claude_window }).code == 0 then
      tmux { 'select-window', '-t', claude_window }
      return
    end
  end
  vim.fn.setreg('+', text)
  if in_tmux then
    vim.notify('No Claude window: copied, <leader>ac starts it', vim.log.levels.WARN)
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

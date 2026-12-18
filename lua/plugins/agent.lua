local agent_window = require 'config.agent_window'

local M = {}

local focus_after_send = true

local group = vim.api.nvim_create_augroup('user.agent', { clear = true })

vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    require('claudecode.logger').setup { log_level = 'warn' }
  end,
})

require('claudecode').setup {
  terminal = {
    provider = agent_window.provider,
  },
  focus_after_send = focus_after_send,
  diff_opts = { layout = 'vertical', open_in_new_tab = false, keep_terminal_focus = false, hide_terminal_in_new_tab = true },
}

local function claude_bufnr()
  local ok, terminal = pcall(require, 'claudecode.terminal')
  if not ok then
    return nil
  end
  local buf = terminal.get_active_terminal_bufnr()
  if buf and vim.api.nvim_buf_is_valid(buf) then
    return buf
  end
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

  if not claude_bufnr() then
    vim.notify('Claude is not running, press Cmd+J', vim.log.levels.WARN)
    return
  end
  local terminal = require 'claudecode.terminal'
  if terminal.send_to_terminal(table.concat(lines, '\n'), { submit = false, focus = focus_after_send }) and not focus_after_send then
    vim.notify 'Sent to Claude'
  end
end

local map = vim.keymap.set

map({ 'n', 't', 'i' }, '<D-j>', '<Cmd>ClaudeCodeFocus<CR>', { desc = 'Toggle Claude' })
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

local function open_diff()
  agent_window.jump(1)
end

map({ 'n', 'i', 't' }, '<D-o>', open_diff, { desc = 'Open the oldest pending Claude diff' })
map('n', '<leader>ao', open_diff, { desc = 'Open the oldest pending Claude diff' })

if not focus_after_send then
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'ClaudeCodeSendComplete',
    callback = function()
      vim.notify 'Sent to Claude'
    end,
  })
end

local function focus_tree()
  agent_window.hide()
  vim.cmd.stopinsert()
  require('neo-tree.command').execute { action = 'focus', reveal = true }
end

vim.api.nvim_create_autocmd('FileType', {
  group = group,
  pattern = 'claudecode',
  callback = function(ev)
    local function tmap(lhs, rhs, desc)
      map('t', lhs, rhs, { buffer = ev.buf, desc = desc })
    end
    tmap('<C-q>', '<C-\\><C-n>', 'Leave terminal mode')
    tmap('<D-w>', '<Cmd>ClaudeCodeFocus<CR>', 'Hide Claude')
    map({ 'n', 't' }, '<D-b>', focus_tree, { buffer = ev.buf, desc = 'Focus file tree' })
    map('n', '<leader>e', focus_tree, { buffer = ev.buf, desc = 'Focus file tree' })
  end,
})

return M

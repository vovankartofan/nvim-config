local group = vim.api.nvim_create_augroup('user.core', { clear = true })

vim.api.nvim_create_autocmd('TextYankPost', {
  group = group,
  callback = function()
    vim.hl.on_yank()
  end,
})

local function checktime()
  if vim.fn.mode() ~= 'c' and vim.fn.getcmdwintype() == '' then
    pcall(vim.cmd.checktime)
  end
end

vim.api.nvim_create_autocmd({ 'FocusGained', 'BufEnter', 'WinEnter', 'TermLeave', 'CursorHold' }, {
  group = group,
  callback = checktime,
})

vim.api.nvim_create_autocmd('FileChangedShellPost', {
  group = group,
  callback = function()
    vim.api.nvim_echo({ { 'Reloaded ' .. vim.fn.expand '<afile>:~:.' } }, false, {})
  end,
})

local M = {}

M.timer = vim.uv.new_timer()
M.timer:start(1000, 1000, vim.schedule_wrap(checktime))

return M

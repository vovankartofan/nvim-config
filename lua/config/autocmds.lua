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

-- drop leftover empty [No Name] buffers once a real file is shown
vim.api.nvim_create_autocmd('BufWinEnter', {
  group = vim.api.nvim_create_augroup('user.noname', { clear = true }),
  callback = function(ev)
    if vim.api.nvim_buf_get_name(ev.buf) == '' or vim.bo[ev.buf].buftype ~= '' then
      return
    end
    vim.schedule(function()
      for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if
          vim.bo[buf].buflisted
          and vim.bo[buf].buftype == ''
          and not vim.bo[buf].modified
          and vim.api.nvim_buf_get_name(buf) == ''
          and vim.fn.bufwinid(buf) == -1
          and vim.api.nvim_buf_line_count(buf) == 1
          and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ''
        then
          vim.api.nvim_buf_delete(buf, {})
        end
      end
    end)
  end,
})

local M = {}

M.timer = vim.uv.new_timer()
M.timer:start(1000, 1000, vim.schedule_wrap(checktime))

return M

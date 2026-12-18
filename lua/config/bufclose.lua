local M = {}

function M.close()
  local buf = vim.api.nvim_get_current_buf()
  local bo = vim.bo[buf]

  if bo.filetype == 'claudecode' then
    vim.cmd 'ClaudeCodeFocus'
    return
  end

  if bo.buftype ~= '' then
    if #vim.api.nvim_tabpage_list_wins(0) > 1 then
      vim.cmd 'close'
    else
      vim.cmd 'bdelete'
    end
    return
  end

  if vim.wo.diff and vim.fn.tabpagenr '$' > 1 then
    vim.cmd 'tabclose'
    return
  end

  require('mini.bufremove').delete(0, false)
end

return M

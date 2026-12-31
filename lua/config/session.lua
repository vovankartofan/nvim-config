local M = {}

local special_ft = { '^neo%-tree', '^dap%-view', '^Overseer', '^codediff' }

local function is_special(win)
  local buf = vim.api.nvim_win_get_buf(win)
  local bt = vim.bo[buf].buftype
  if bt ~= '' and bt ~= 'help' then
    return true
  end
  local ft = vim.bo[buf].filetype
  for _, pat in ipairs(special_ft) do
    if ft:match(pat) then
      return true
    end
  end
  return vim.wo[win].diff
end

local function has_neotree()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == 'neo-tree' then
      return true
    end
  end
  return false
end

function M.close_special_windows()
  vim.g.SessionNeotree = has_neotree() and 1 or nil

  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local wins = vim.api.nvim_tabpage_list_wins(tab)
    local all_special = true
    for _, win in ipairs(wins) do
      if not is_special(win) then
        all_special = false
      end
    end
    if all_special and #vim.api.nvim_list_tabpages() > 1 then
      vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(tab))
    else
      for _, win in ipairs(wins) do
        if vim.api.nvim_win_is_valid(win) and is_special(win) and #vim.api.nvim_list_wins() > 1 then
          pcall(vim.api.nvim_win_close, win, false)
        end
      end
    end
  end
end

function M.path()
  local sep = vim.fn.has 'win32' == 1 and '[\\/:]' or '/'
  return vim.fn.stdpath 'state' .. '/sessions/' .. vim.fn.getcwd():gsub(sep, '%%') .. '.vim'
end

function M.enabled()
  if vim.fn.argc(-1) ~= 0 or vim.g.user_stdin then
    return false
  end
  local cwd = vim.fn.getcwd()
  return cwd ~= vim.env.HOME and cwd ~= '/'
end

local group = vim.api.nvim_create_augroup('user.session', { clear = true })

vim.api.nvim_create_autocmd('StdinReadPre', {
  group = group,
  callback = function()
    vim.g.user_stdin = true
  end,
})

vim.api.nvim_create_autocmd('VimEnter', {
  group = group,
  nested = true,
  callback = function()
    if not M.enabled() then
      return
    end
    local file = M.path()
    if vim.fn.filereadable(file) == 0 then
      file = vim.fn.getcwd() .. '/.nvim/session.vim'
      if vim.fn.filereadable(file) == 0 then
        return
      end
    end
    pcall(vim.cmd.source, vim.fn.fnameescape(file))
    if vim.g.SessionNeotree == 1 then
      pcall(require('neo-tree.command').execute, { action = 'show' })
    end
  end,
})

vim.api.nvim_create_autocmd('VimLeavePre', {
  group = group,
  callback = function()
    if not M.enabled() then
      return
    end
    vim.fn.mkdir(vim.fn.stdpath 'state' .. '/sessions', 'p')
    M.close_special_windows()
    vim.cmd('mksession! ' .. vim.fn.fnameescape(M.path()))
  end,
})

vim.api.nvim_create_user_command('SessionDelete', function()
  local file = M.path()
  if vim.fn.delete(file) == 0 then
    vim.notify('Deleted session ' .. file)
  else
    vim.notify('No session for ' .. vim.fn.getcwd(), vim.log.levels.WARN)
  end
end, { desc = 'Delete the session of the current directory' })

return M

require('gitsigns').setup {
  current_line_blame = true,
  current_line_blame_opts = { delay = 300 },
  on_attach = function(buf)
    local gs = require 'gitsigns'
    local function map(mode, lhs, rhs, desc)
      vim.keymap.set(mode, lhs, rhs, { buffer = buf, desc = desc })
    end
    local function range()
      return { vim.fn.line '.', vim.fn.line 'v' }
    end

    map('n', ']h', function()
      gs.nav_hunk 'next'
    end, 'Next hunk')
    map('n', '[h', function()
      gs.nav_hunk 'prev'
    end, 'Previous hunk')
    map('n', '<leader>gp', gs.preview_hunk, 'Preview hunk')
    map('n', '<leader>gi', gs.preview_hunk_inline, 'Preview hunk inline')
    map('n', '<leader>gs', gs.stage_hunk, 'Stage hunk')
    map('n', '<leader>gr', gs.reset_hunk, 'Reset hunk')
    map('x', '<leader>gs', function()
      gs.stage_hunk(range())
    end, 'Stage selected lines')
    map('x', '<leader>gr', function()
      gs.reset_hunk(range())
    end, 'Reset selected lines')
    map('n', '<leader>gS', gs.stage_buffer, 'Stage buffer')
    map('n', '<leader>gR', gs.reset_buffer, 'Reset buffer')
    map('n', '<leader>gl', function()
      gs.blame_line { full = true }
    end, 'Blame line')
    map('n', '<leader>gB', gs.toggle_current_line_blame, 'Toggle inline blame')
  end,
}

require('codediff').setup { diff = { cycle_hunks_across_files = true } }

vim.keymap.set('n', '<leader>gd', '<Cmd>CodeDiff<CR>', { desc = 'Diff working tree' })
vim.keymap.set('n', '<leader>gf', '<Cmd>CodeDiff file HEAD<CR>', { desc = 'Diff file against HEAD' })
vim.keymap.set('n', '<leader>gh', '<Cmd>CodeDiff history %<CR>', { desc = 'File history' })

local function lazygit()
  if vim.fn.executable 'lazygit' == 0 then
    vim.notify('lazygit is not installed', vim.log.levels.WARN)
    return
  end
  local width = math.floor(vim.o.columns * 0.9)
  local height = math.floor(vim.o.lines * 0.9)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    col = math.floor((vim.o.columns - width) / 2),
    row = math.floor((vim.o.lines - height) / 2),
    style = 'minimal',
  })
  vim.fn.jobstart({ 'lazygit' }, {
    term = true,
    on_exit = function()
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(buf) then
          vim.api.nvim_buf_delete(buf, { force = true })
        end
        pcall(vim.cmd.checktime)
      end)
    end,
  })
  vim.cmd.startinsert()
end

vim.keymap.set('n', '<leader>gg', lazygit, { desc = 'lazygit' })

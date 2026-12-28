require('catppuccin').setup { flavour = 'frappe', auto_integrations = true }
vim.cmd.colorscheme 'catppuccin-frappe'

require('mini.icons').setup()
MiniIcons.mock_nvim_web_devicons()

require('mini.statusline').setup { use_icons = true }
require('mini.ai').setup { n_lines = 500 }
require('mini.surround').setup()
require('mini.pairs').setup()
require('mini.bufremove').setup()

local tabline_hidden_ft = { '^neo%-tree', '^dap%-view', '^codediff' }

require('bufferline').setup {
  highlights = require('catppuccin.special.bufferline').get_theme(),
  options = {
    mode = 'buffers',
    close_command = function(buf)
      require('mini.bufremove').delete(buf, false)
    end,
    right_mouse_command = function(buf)
      require('mini.bufremove').delete(buf, false)
    end,
    diagnostics = 'nvim_lsp',
    always_show_bufferline = true,
    offsets = { { filetype = 'neo-tree', text = 'Explorer', highlight = 'Directory', separator = true } },
    custom_filter = function(buf)
      if vim.bo[buf].buftype ~= '' then
        return false
      end
      local ft = vim.bo[buf].filetype
      for _, pat in ipairs(tabline_hidden_ft) do
        if ft:match(pat) then
          return false
        end
      end
      return true
    end,
  },
}

vim.keymap.set('n', '<S-h>', '<Cmd>BufferLineCyclePrev<CR>', { desc = 'Previous buffer' })
vim.keymap.set('n', '<S-l>', '<Cmd>BufferLineCycleNext<CR>', { desc = 'Next buffer' })
vim.keymap.set('n', '[b', '<Cmd>BufferLineCyclePrev<CR>', { desc = 'Previous buffer' })
vim.keymap.set('n', ']b', '<Cmd>BufferLineCycleNext<CR>', { desc = 'Next buffer' })

local miniclue = require 'mini.clue'
miniclue.setup {
  triggers = {
    { mode = 'n', keys = '<Leader>' },
    { mode = 'x', keys = '<Leader>' },
    { mode = 'n', keys = 'g' },
    { mode = 'x', keys = 'g' },
    { mode = 'n', keys = '[' },
    { mode = 'n', keys = ']' },
    { mode = 'n', keys = '<C-w>' },
    { mode = 'n', keys = 'z' },
    { mode = 'x', keys = 'z' },
    { mode = 'n', keys = "'" },
    { mode = 'n', keys = '`' },
    { mode = 'x', keys = "'" },
    { mode = 'x', keys = '`' },
    { mode = 'n', keys = '"' },
    { mode = 'x', keys = '"' },
  },
  clues = {
    miniclue.gen_clues.g(),
    miniclue.gen_clues.windows(),
    miniclue.gen_clues.z(),
    miniclue.gen_clues.marks(),
    miniclue.gen_clues.registers(),
    { mode = 'n', keys = '<Leader>a', desc = '+Agent' },
    { mode = 'x', keys = '<Leader>a', desc = '+Agent' },
    { mode = 'n', keys = '<Leader>f', desc = '+Find' },
    { mode = 'n', keys = '<Leader>g', desc = '+Git' },
    { mode = 'x', keys = '<Leader>g', desc = '+Git' },
    { mode = 'n', keys = '<Leader>c', desc = '+Code' },
    { mode = 'x', keys = '<Leader>c', desc = '+Code' },
    { mode = 'n', keys = '<Leader>t', desc = '+Tasks' },
    { mode = 'n', keys = '<Leader>d', desc = '+Debug' },
    { mode = 'n', keys = '<Leader>r', desc = '+Review' },
  },
}

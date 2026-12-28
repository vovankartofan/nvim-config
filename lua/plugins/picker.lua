local fzf = require 'fzf-lua'
fzf.setup { defaults = { file_icons = 'mini' } }
fzf.register_ui_select(function(opts, items)
  if opts.kind ~= 'user_review' then
    return {}
  end
  -- the review lists are a few short lines: a small box
  return {
    winopts = { height = #items + 4, width = 60, row = 0.4 },
  }
end)

local map = vim.keymap.set

map('n', '<M-p>', '<Cmd>FzfLua files<CR>', { desc = 'Go to file' })
map('n', '<M-F>', '<Cmd>FzfLua live_grep<CR>', { desc = 'Search in files' })
map('x', '<M-F>', '<Cmd>FzfLua grep_visual<CR>', { desc = 'Search selection in files' })

map('n', '<leader>p', '<Cmd>FzfLua files<CR>', { desc = 'Files' })
map('n', '<leader>fg', '<Cmd>FzfLua live_grep<CR>', { desc = 'Live grep' })
map('n', '<leader>fb', '<Cmd>FzfLua buffers<CR>', { desc = 'Buffers' })
map('n', '<leader>fo', '<Cmd>FzfLua oldfiles<CR>', { desc = 'Recent files' })
map('n', '<leader>fr', '<Cmd>FzfLua resume<CR>', { desc = 'Resume picker' })
map('n', '<leader>fh', '<Cmd>FzfLua helptags<CR>', { desc = 'Help tags' })
map('n', '<leader>fk', '<Cmd>FzfLua keymaps<CR>', { desc = 'Keymaps' })
map('n', '<leader>fw', '<Cmd>FzfLua grep_cword<CR>', { desc = 'Grep word under cursor' })
map('n', '<leader>fs', '<Cmd>FzfLua lsp_document_symbols<CR>', { desc = 'Document symbols' })
map('n', '<leader>fS', '<Cmd>FzfLua lsp_live_workspace_symbols<CR>', { desc = 'Workspace symbols' })
map('n', '<leader>fd', '<Cmd>FzfLua diagnostics_document<CR>', { desc = 'Document diagnostics' })

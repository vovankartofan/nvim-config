local fzf = require 'fzf-lua'
fzf.setup { defaults = { file_icons = 'mini' } }
fzf.register_ui_select()

local map = vim.keymap.set

map('n', '<D-p>', '<Cmd>FzfLua files<CR>', { desc = 'Go to file' })
map('t', '<D-p>', '<C-\\><C-n><Cmd>FzfLua files<CR>', { desc = 'Go to file' })
map('n', '<D-S-f>', '<Cmd>FzfLua live_grep<CR>', { desc = 'Search in files' })
map('x', '<D-S-f>', '<Cmd>FzfLua grep_visual<CR>', { desc = 'Search selection in files' })

map('n', '<leader>ff', '<Cmd>FzfLua files<CR>', { desc = 'Files' })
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

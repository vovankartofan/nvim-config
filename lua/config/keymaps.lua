local map = vim.keymap.set

map('n', '<Esc>', '<Cmd>nohlsearch<CR>')

map({ 'n', 'i', 'x' }, '<D-s>', '<Cmd>write<CR>', { desc = 'Save file' })

map('n', '<D-/>', 'gcc', { remap = true, desc = 'Toggle comment' })
map('x', '<D-/>', 'gc', { remap = true, desc = 'Toggle comment' })
map('i', '<D-/>', '<C-o>gcc', { remap = true, desc = 'Toggle comment' })

map('n', '<D-w>', function()
  require('config.bufclose').close()
end, { desc = 'Close editor' })

map('n', '<C-h>', '<C-w>h', { desc = 'Window left' })
map('n', '<C-j>', '<C-w>j', { desc = 'Window down' })
map('n', '<C-k>', '<C-w>k', { desc = 'Window up' })
map('n', '<C-l>', '<C-w>l', { desc = 'Window right' })

map('n', '<leader>w', '<Cmd>write<CR>', { desc = 'Write' })
map('n', '<leader>W', '<Cmd>wall<CR>', { desc = 'Write all' })
map('n', '<leader>q', '<Cmd>quit<CR>', { desc = 'Quit window' })
map('n', '<leader>Q', '<Cmd>quitall<CR>', { desc = 'Quit all' })

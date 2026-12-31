local map = vim.keymap.set

map('n', '<Esc>', '<Cmd>nohlsearch<CR>')

map({ 'n', 'i', 'x' }, '<C-s>', '<Cmd>write<CR>', { desc = 'Save file' })

-- terminals and multiplexers send Ctrl+/ as either of these
for _, lhs in ipairs { '<C-/>', '<C-_>' } do
  map('n', lhs, 'gcc', { remap = true, desc = 'Toggle comment' })
  map('x', lhs, 'gc', { remap = true, desc = 'Toggle comment' })
  map('i', lhs, '<C-o>gcc', { remap = true, desc = 'Toggle comment' })
end

map('n', '<M-w>', function()
  require('config.bufclose').close()
end, { desc = 'Close editor' })

map('n', '<C-h>', '<C-w>h', { desc = 'Window left' })
map('n', '<C-j>', '<C-w>j', { desc = 'Window down' })
map('n', '<C-k>', '<C-w>k', { desc = 'Window up' })
map('n', '<C-l>', '<C-w>l', { desc = 'Window right' })

map('n', '<leader>w', '<Cmd>write<CR>', { desc = 'Write' })
map('n', '<leader>W', '<Cmd>wall<CR>', { desc = 'Write all' })
map('n', '<leader>q', '<Cmd>quit<CR>', { desc = 'Quit window' })
map('n', '<leader>Q', function()
  require('config.quit').quit_all()
end, { desc = 'Quit all' })

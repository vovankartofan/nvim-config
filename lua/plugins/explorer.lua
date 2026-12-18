require('neo-tree').setup {
  close_if_last_window = false,
  popup_border_style = '',
  auto_clean_after_session_restore = true,
  open_files_do_not_replace_types = { 'terminal', 'qf', 'claudecode' },
  filesystem = {
    follow_current_file = { enabled = true },
    use_libuv_file_watcher = true,
    hijack_netrw_behavior = 'open_default',
  },
  source_selector = {
    winbar = true,
    sources = {
      { source = 'filesystem' },
      { source = 'git_status' },
    },
  },
  git_status = {
    commands = {
      codediff = function(state)
        local node = state.tree:get_node()
        if node.type ~= 'file' then
          return
        end
        require('neo-tree.sources.common.commands').open(state)
        vim.cmd 'CodeDiff file HEAD'
      end,
    },
    window = {
      mappings = { ['D'] = 'codediff' },
    },
  },
  window = { position = 'left', width = 32 },
}

local function toggle()
  require('neo-tree.command').execute { toggle = true, reveal = true }
end

vim.keymap.set('n', '<D-b>', toggle, { desc = 'Toggle file tree' })
vim.keymap.set('t', '<D-b>', "<C-\\><C-n><Cmd>lua require('neo-tree.command').execute { toggle = true, reveal = true }<CR>", { desc = 'Toggle file tree' })
vim.keymap.set('n', '<leader>e', toggle, { desc = 'Toggle file tree' })

vim.api.nvim_create_autocmd('FileType', {
  group = vim.api.nvim_create_augroup('user.explorer', { clear = true }),
  pattern = 'neo-tree',
  callback = function(ev)
    vim.keymap.set('n', '<leader>as', '<Cmd>ClaudeCodeTreeAdd<CR>', { buffer = ev.buf, desc = 'Add file to Claude' })
  end,
})

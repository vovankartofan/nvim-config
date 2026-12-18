local prettier = { 'prettierd' }

require('conform').setup {
  formatters_by_ft = {
    lua = { 'stylua' },
    javascript = prettier,
    javascriptreact = prettier,
    typescript = prettier,
    typescriptreact = prettier,
    json = prettier,
    jsonc = prettier,
    yaml = prettier,
    markdown = prettier,
    html = prettier,
    css = prettier,
    c = { 'clang_format' },
    cpp = { 'clang_format' },
    python = { 'ruff_organize_imports', 'ruff_format' },
    sh = { 'shfmt' },
    bash = { 'shfmt' },
    cmake = { 'gersemi' },
  },
  format_on_save = { timeout_ms = 1000, lsp_format = 'fallback' },
  notify_on_error = true,
}

vim.keymap.set({ 'n', 'x' }, '<leader>cf', function()
  require('conform').format { async = true, lsp_format = 'fallback' }
end, { desc = 'Format' })

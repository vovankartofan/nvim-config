local M = {}

M.mason_packages = {
  'lua-language-server',
  'typescript-language-server',
  'clangd',
  'neocmakelsp',
  'basedpyright',
  'ruff',
  'json-lsp',
  'yaml-language-server',
  'marksman',
  'bash-language-server',
  'html-lsp',
  'css-lsp',
  'prettierd',
  'clang-format',
  'shfmt',
  'gersemi',
  'codelldb',
  'js-debug-adapter',
  'debugpy',
  'bash-debug-adapter',
}

M.parsers = {
  'bash',
  'c',
  'cmake',
  'cpp',
  'css',
  'diff',
  'gitcommit',
  'html',
  'javascript',
  'jsdoc',
  'json',
  'lua',
  'luadoc',
  'markdown',
  'markdown_inline',
  'python',
  'query',
  'regex',
  'tsx',
  'typescript',
  'vim',
  'vimdoc',
  'yaml',
}

function M.ensure()
  local ok, registry = pcall(require, 'mason-registry')
  if not ok then
    return
  end
  registry.refresh(vim.schedule_wrap(function()
    local started = {}
    for _, name in ipairs(M.mason_packages) do
      if not registry.is_installed(name) then
        local pkg_ok, pkg = pcall(registry.get_package, name)
        if pkg_ok then
          pkg:install()
          table.insert(started, name)
        end
      end
    end
    if #started > 0 then
      vim.notify('Mason: installing ' .. table.concat(started, ', '))
    end
  end))
end

vim.api.nvim_create_autocmd('VimEnter', {
  group = vim.api.nvim_create_augroup('user.tools', { clear = true }),
  callback = function()
    if #vim.api.nvim_list_uis() == 0 then
      return
    end
    vim.defer_fn(M.ensure, 100)
  end,
})

return M

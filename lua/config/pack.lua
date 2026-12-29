vim.api.nvim_create_autocmd('PackChanged', {
  group = vim.api.nvim_create_augroup('user.pack', { clear = true }),
  callback = function(ev)
    if ev.data.spec.name == 'nvim-treesitter' and ev.data.kind == 'update' then
      if not ev.data.active then
        vim.cmd.packadd 'nvim-treesitter'
      end
      vim.cmd 'TSUpdate'
    end
  end,
})

local gh = function(repo)
  return 'https://github.com/' .. repo
end

vim.pack.add({
  { src = gh 'catppuccin/nvim', name = 'catppuccin', version = vim.version.range '2.*' },
  { src = gh 'nvim-mini/mini.nvim', version = 'stable' },
  { src = gh 'akinsho/bufferline.nvim', version = vim.version.range '4.*' },
  { src = gh 'nvim-lua/plenary.nvim' },
  { src = gh 'MunifTanjim/nui.nvim' },
  { src = gh 'nvim-neo-tree/neo-tree.nvim', version = 'v3.x' },
  { src = gh 'ibhagwan/fzf-lua' },
  { src = gh 'neovim/nvim-lspconfig', version = vim.version.range '2.*' },
  { src = gh 'mason-org/mason.nvim', version = vim.version.range '2.*' },
  { src = gh 'nvim-treesitter/nvim-treesitter', version = 'main' },
  { src = gh 'stevearc/conform.nvim', version = vim.version.range '9.*' },
  { src = gh 'lewis6991/gitsigns.nvim', version = vim.version.range '2.*' },
  { src = gh 'esmuellert/codediff.nvim', version = vim.version.range '4.*' },
  { src = gh 'georgeguimaraes/review.nvim', version = vim.version.range '1.*' },
  { src = gh 'coder/claudecode.nvim', version = vim.version.range '0.4' },
  { src = gh 'stevearc/overseer.nvim', version = vim.version.range '2.*' },
  { src = gh 'mfussenegger/nvim-dap' },
  { src = gh 'igorlfs/nvim-dap-view', version = vim.version.range '1.*' },
}, { confirm = false })

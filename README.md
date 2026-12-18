# nvim

A minimal, personal Neovim config: Vim motions with VS Code-style Cmd/F-key shortcuts, built around Claude Code running in a fullscreen window (claudecode.nvim), with a buffer tabline (bufferline.nvim). Plugins are managed by the built-in `vim.pack`. See `CLAUDE.md` for the layout and keymaps.

## Requirements

- Neovim >= 0.12, git, a C compiler
- Homebrew: `brew install ripgrep fd fzf lazygit stylua tree-sitter-cli`
- `claude` (Claude Code) on PATH
- Ghostty with `cmd+w`, `cmd+j` and `cmd+shift+f` unbound, so those Cmd keys reach Neovim

## Bootstrap

```sh
nvim --headless '+qa'
nvim --headless -c "lua vim.cmd('MasonInstall ' .. table.concat(require('config.tools').mason_packages, ' '))" -c qa
nvim --headless -c "lua require('nvim-treesitter').install(require('config.tools').parsers):wait(300000)" -c qa
```

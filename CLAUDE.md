# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal Neovim configuration forked from kickstart.nvim, then split from the single-file `init.lua` into modules. Plugins are managed by lazy.nvim. The upstream kickstart README/`doc/kickstart.txt` describe the original single-file layout and `lua/custom/plugins` — that no longer matches this repo.

## Commands

There is no build or test suite. Validate changes by loading Neovim:

- Format Lua: `stylua .` (check only: `stylua --check .`). stylua is not currently installed on PATH or in Mason (`brew install stylua`). Settings in `.stylua.toml`: 2-space indent, 160 col, single quotes, no call parentheses (`require 'x'`, `setup {}`).
- Smoke-test startup headlessly: `nvim --headless '+qa'` (errors print to stderr; a `vim.lsp.with() is deprecated` warning is currently expected). For plugin-loading errors: `nvim --headless '+Lazy! sync' '+qa'`.
- Health checks: `:checkhealth` (includes `lua/kickstart/health.lua`).
- Plugin state: `:Lazy`, `:Mason`, `:LspInfo`.

The `.github/workflows/stylua.yml` CI only runs on the upstream `nvim-lua/kickstart.nvim` repo, so it is inert here.

## Architecture

- `init.lua` loads `config.options` → `config.keymaps` → `config.autocmds`, bootstraps lazy.nvim, and calls `require('lazy').setup` with a few inline plugins plus `{ import = 'plugins' }`.
- `lua/plugins/*.lua`: each file returns a lazy.nvim spec (or list of specs). Adding a plugin = adding a new file here; lazy picks it up automatically. Plugin-specific keymaps live inside their spec (`keys = {...}` or `vim.keymap.set` in `config`), not in `config/keymaps.lua`.
- `lazy-lock.json` pins plugin versions (it is listed in `.gitignore` but still tracked; update it via `:Lazy update`).

Cross-file wiring worth knowing:

- **LSP** (`plugins/lsp.lua`): mason + mason-lspconfig auto-install servers from the `servers` table; a shared `on_attach` defines the buffer-local `:Format` command (formats only via `null-ls`), attaches nvim-navic (used by lualine), and triggers copilot-cmp. tsserver has a diagnostic filter (`messages_to_filter`). clangd is set up a second time below the loop with `--offset-encoding=utf-16`.
- **Formatting** is split across two plugins: `none-ls.lua` provides the formatters (prettierd, stylua, clang_format, etc.) and `<leader>ff`/`<leader>fl`; `conform.lua` does format-on-save (stylua for Lua, LSP fallback otherwise).
- **Completion**: `cmp.lua` with copilot (`copilot.lua`) as a cmp source.
- **Debugging** (`debug.lua`): nvim-dap + dap-ui + mason-nvim-dap. `<F5>` re-reads `.vscode/launch.json` from the cwd each time; starting a session closes neo-tree and opens dap-ui. DAP sign colours are re-applied on every `ColorScheme` event in `config/autocmds.lua`.
- **Sessions** (`mini.lua`): mini.sessions auto-reads/writes a per-project session at `./.nvim/session.vim` (gitignored), and a `VimLeavePre` autocmd also runs `mksession!`. The pre-write hook closes neo-tree and fires `User SessionSavePre`; post-read reopens neo-tree.
- **Tasks** (`asynctasks.lua`): asynctasks.vim, `<leader>tb` runs the `build` task, `<leader>ts` lists tasks via Telescope.
- **Theme**: catppuccin (frappe), loaded with `priority = 1000`.
- Leader is `<space>`; which-key groups are registered in `which-key.lua` — add a group there when introducing a new `<leader>` prefix.

## Gotchas

- Keymaps collide across files: `<leader>q` and `<leader>w` are set twice in `config/keymaps.lua` (the later `:q`/`:w` mappings win), and `<leader>e` is used both for diagnostics float and neo-tree. Grep for a key (`grep -rn "<leader>x" lua init.lua`) before binding it.
- Some APIs used are older-style (`vim.loop`, `vim.lsp.with`, `which-key.register`, `tsserver`, neodev); keep that in mind if plugins are updated past `lazy-lock.json`.

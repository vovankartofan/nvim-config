# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal, minimal Neovim config for Neovim 0.12+, built on 0.12 built-ins (`vim.pack`, `vim.lsp.config`/`vim.lsp.enable`, built-in completion and snippets, built-in `gc` comments). Editing is Vim-modal with VS Code-style Cmd/F-key shortcuts on top, and the workflow centres on Claude Code running in a fullscreen window inside nvim (claudecode.nvim).

## Commands

There is no build or test suite. Validate changes by loading Neovim:

- Format Lua: `stylua .` (check only: `stylua --check .`). Settings in `.stylua.toml`: 2-space indent, 160 col, single quotes, no call parentheses (`require 'x'`, `setup {}`).
- Smoke-test startup headlessly: `nvim --headless '+qa'`. It must print nothing.
- Smoke-test a language: `nvim --headless some.ts '+sleep 8' '+messages' '+qa!'`. It must print no `E…` errors and no `deprecated` text.
- Health: `:checkhealth vim.deprecated vim.lsp vim.treesitter fzf_lua`.
- Plugin state: `:lua vim.pack.update()` (shows a confirmation buffer), `:Mason`, `:checkhealth vim.lsp`.
- Bootstrap a new machine (after the first `nvim` start installs the plugins):
  - `nvim --headless -c "lua vim.cmd('MasonInstall ' .. table.concat(require('config.tools').mason_packages, ' '))" -c qa`
  - `nvim --headless -c "lua require('nvim-treesitter').install(require('config.tools').parsers):wait(300000)" -c qa`
- External tools (Homebrew): `rg`, `fd`, `fzf`, `lazygit`, `stylua`, `tree-sitter-cli`, and `claude` on PATH.

## Architecture

- `init.lua` sets the leader, calls `vim.loader.enable()`, then requires modules in this order: `config.options` → `config.pack` → `config.keymaps` → `config.autocmds` → `plugins.ui` → `plugins.explorer` → `plugins.picker` → `plugins.lsp` → `plugins.treesitter` → `plugins.format` → `plugins.git` → `plugins.agent` → `plugins.tasks` → `plugins.debug` → `config.session`.
- `lua/config/pack.lua` is the single plugin list: one `vim.pack.add({...}, { confirm = false })` call plus a `PackChanged` hook that runs `:TSUpdate` when nvim-treesitter updates. To add a plugin, add a spec row there, then configure it in the matching `lua/plugins/<area>.lua` module (or a new module required from `init.lua`).
- `nvim-pack-lock.json` is vim.pack's lockfile and is meant to be committed; revert a bad update with `git checkout HEAD -- nvim-pack-lock.json`. The old `lazy-lock.json` was removed along with lazy.nvim.
- `lua/plugins/*.lua` are plain modules, not plugin-manager specs. Each configures its plugins and owns that area's keymaps.
- `lua/config/tools.lua` is the single list of Mason packages and treesitter parsers. Missing Mason packages are installed asynchronously on `VimEnter` (UI sessions only).
- `lua/overseer/template/user_build.lua` is an overseer template provider for CMake (and plain `make` when there is no CMakeLists.txt).

Cross-file wiring worth knowing:

- **LSP** (`plugins/lsp.lua`): mason installs binaries only (no mason-lspconfig). Servers are enabled explicitly with `vim.lsp.enable{…}` and use nvim-lspconfig's `lsp/*.lua` configs. `ts_ls` drops 5 exact diagnostic messages (`ts_filtered_messages`). `lua_ls` gets the nvim runtime library in `on_init`. Completion is built-in (`'autocomplete'`, `'complete'` with `o`, `vim.lsp.completion.enable` on attach); `<Tab>`/`<S-Tab>` move through the menu or jump snippet fields, `<CR>` accepts only a selected item and otherwise falls through to mini.pairs.
- **Formatting** is conform only (`plugins/format.lua`), with format-on-save and an LSP fallback.
- **Auto-reload** (`config/autocmds.lua`): a 1 s `vim.uv` timer plus `FocusGained`/`BufEnter`/`WinEnter`/`TermLeave`/`CursorHold` run `checktime`, because with Claude in a terminal inside nvim `FocusGained` never fires. neo-tree uses the libuv file watcher.
- **Agent** (`plugins/agent.lua` + `config/agent_window.lua`): claudecode.nvim with a custom terminal provider. `agent_window.lua` owns the Claude terminal job and a borderless float that covers everything between the tabline and the statusline; hiding it keeps Claude running, and the editor layout underneath is never touched. The buffer gets `filetype=claudecode`; buffer-local maps `<C-q>`, `<D-w>`, `<D-b>` and `<leader>e` hang off that filetype, and sessions and `<D-w>` use it to recognise the window. `<Esc><Esc>` is deliberately not mapped in terminal mode (it is a Claude Code action).
  - Agent bar: `agent_window.lua` takes over `'tabline'`. While the window is open the row shows one clickable link per pending Claude diff; otherwise it calls bufferline. Diffs open in the editor behind the window without switching (`hide_terminal_in_new_tab`). After accept/reject the window reopens only if the diff was opened from it.
  - Guards: focus landing in a normal window hides the float; a file loaded into the float (picker, `:e`) is moved to an editor window. claudecode.nvim focuses the proposed buffer when a diff opens; the `ClaudeCodeDiffOpened` handler returns focus to Claude, or to the popup open over it, in the same tick. Keep `keep_terminal_focus = false`: the plugin's own refocus is scheduled, so typed keys could edit the proposal first, and it would take focus from popups.
  - Sends open the window with focus; set `focus_after_send = false` in `agent.lua` to stay in the editor with a notification instead.
  - Windows of the agent view carry `vim.w.agent_window`. Neovim cannot split a float, so extra panes must be sibling floats.
- **Sessions** (`config/session.lua`): hand-rolled. Saved on `VimLeavePre` and restored on `VimEnter` only when nvim starts with no file args and no stdin, outside `$HOME` and `/`. Files live in `stdpath('state')/sessions/<cwd with / → %>.vim`, so nothing is written into projects. Terminal, neo-tree, dap-view, overseer, codediff and diff windows are closed before saving; neo-tree is reopened after restore. `:SessionDelete` removes the current project's session. A legacy `./.nvim/session.vim` is sourced once if no state session exists.
- **Build tasks** (`plugins/tasks.lua`): overseer. `<D-S-b>` runs `run_task{ tags = {'BUILD'} }` (a picker appears when several BUILD templates match, e.g. tasks.json plus CMake). The CMake build dir is, in order: `vim.g.cmake_build_dir` from the project's `.nvim.lua` (`'exrc'` is on; run `:trust` once), `cmake.buildDirectory` from `.vscode/settings.json`, then `build/`.
- **Debugging** (`plugins/debug.lua`): nvim-dap with hand-defined adapters (codelldb/lldb, pwa-node/node, python/debugpy, bash) from Mason binaries, and nvim-dap-view. `dap.continue()` reads `.vscode/launch.json` itself on every start. Starting a session closes neo-tree.
- **Git review** (`plugins/git.lua`): gitsigns hunks and inline current-line blame (on by default), codediff.nvim for working-tree diffs (downloads a prebuilt library on first use), lazygit in a floating terminal that runs `checktime` on exit.
- **UI** (`plugins/ui.lua`): catppuccin frappe, mini.nvim (icons with the nvim-web-devicons mock, statusline, clue, ai, surround, pairs, bufremove), and bufferline.nvim as a buffer tabline (catppuccin theme; closes through mini.bufremove; replaced by the agent bar while the Claude window is open; `custom_filter` hides terminals and the neo-tree/dap-view/claudecode/codediff buffers). Leader groups are registered in the mini.clue `clues` list; add one there when introducing a new `<leader>` prefix.

## Keymaps

Leader is `<Space>`. Cmd keys (`<D-…>`) need Ghostty to pass them through: `~/Library/Application Support/com.mitchellh.ghostty/config` unbinds `cmd+w`, `cmd+j` and `cmd+shift+f`; the other Cmd keys have no Ghostty default and arrive via the kitty keyboard protocol.

| Key | Action |
|-----|--------|
| `<D-p>` / `<D-S-f>` | fzf-lua files / live grep (visual: grep selection) |
| `<D-s>` | write |
| `<D-/>` | toggle comment (built-in `gc`) |
| `<D-b>`, `<leader>e` | toggle neo-tree (winbar tabs: Files / Git; in Git, `D` opens a side-by-side CodeDiff of the file vs HEAD); in the Claude window: hide it and focus the tree |
| `<D-w>` | close editor (`config/bufclose.lua`: keeps the layout; hides Claude; closes a codediff tab) |
| `<D-j>` | show / hide the fullscreen Claude window |
| `<D-o>`, `<leader>ao` | open the oldest pending Claude diff |
| `<S-h>` / `<S-l>`, `[b` / `]b` | previous / next buffer in the tabline |
| `<D-S-b>`, `<leader>tb` | run the build task |
| `<F2>` / `<F12>`, `gd` | LSP rename / go to definition |
| `<F5>` `<S-F5>` `<F9>` `<F10>` `<F11>` `<S-F11>` | debug continue, stop, breakpoint, step over, into, out |
| `<leader>a…` | agent: `c` toggle, `f` focus, `C`/`R` continue/resume, `m` model, `s` send selection (visual) or tree file (neo-tree), `b` add current file, `e`/`E` send line/buffer diagnostics, `o` open pending diff, `a`/`d` accept/reject diff |
| `]h` `[h`, `<leader>g…` | next/prev hunk; git: `p`/`i` preview, `s`/`r` stage/reset, `S`/`R` buffer, `b` blame popup, `B` toggle inline blame, `d`/`f`/`h` CodeDiff, `g` lazygit |
| `<leader>f…` | find (fzf-lua) |
| `<leader>c…` | code: `f` format, `a` code action |
| `<leader>t…` / `<leader>d…` | tasks / debug |

Grep for a key (`grep -rn "<leader>x" lua init.lua`) before binding it.

## Gotchas

- `vim.pack` is marked experimental in 0.12. nvim-treesitter tracks the `main` branch and fzf-lua/nvim-dap track their default branches; the lockfile is the real pin.
- In headless runs, `-c` commands execute before `VimEnter` (so before session restore), and the cursor row is 0 until the first redraw; use `-c 1` before cursor-dependent calls such as `dap.set_breakpoint()`.
- `:MasonInstall` in headless mode reports tar's verbose output as an `E5108 … Vim:x bin/` error even though the install succeeds.

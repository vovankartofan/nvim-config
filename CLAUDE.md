# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A personal, minimal Neovim config for Neovim 0.12+, built on 0.12 built-ins (`vim.pack`, `vim.lsp.config`/`vim.lsp.enable`, built-in completion and snippets, built-in `gc` comments). Editing is Vim-modal with VS Code-style Alt/Ctrl/F-key shortcuts on top, and the workflow centres on Claude Code running in its own herdr tab next to nvim (claudecode.nvim).

## Commands

The one check is `nvim -l tests/diffwrap.lua` (2-3 min): run it after changing `lua/plugins/diffwrap.lua` or `lua/plugins/changes.lua` or updating codediff or review.nvim. Validate other changes by loading Neovim:

- Check the herdr wiring against a fake herdr (after changing `plugins/agent.lua` or `config/herdr.lua`): `nvim --headless -c 'lua dofile("tests/herdr.lua")' -c qa` prints `herdr ok`.
- Format Lua: `stylua .` (check only: `stylua --check .`). Settings in `.stylua.toml`: 2-space indent, 160 col, single quotes, no call parentheses (`require 'x'`, `setup {}`).
- Smoke-test startup headlessly: `nvim --headless '+qa'`. It must print nothing.
- Smoke-test a language: `nvim --headless some.ts '+sleep 8' '+messages' '+qa!'`. It must print no `E…` errors and no `deprecated` text.
- Health: `:checkhealth vim.deprecated vim.lsp vim.treesitter fzf_lua`.
- Plugin state: `:lua vim.pack.update()` (shows a confirmation buffer), `:Mason`, `:checkhealth vim.lsp`.
- Bootstrap a new machine (after the first `nvim` start installs the plugins):
  - `nvim --headless -c "lua vim.cmd('MasonInstall ' .. table.concat(require('config.tools').mason_packages, ' '))" -c qa`
  - `nvim --headless -c "lua require('nvim-treesitter').install(require('config.tools').parsers):wait(300000)" -c qa`
- External tools (Homebrew): `rg`, `fd`, `fzf`, `lazygit`, `stylua`, `tree-sitter-cli`, `herdr`, and `claude` on PATH.
- Test a worktree copy in `~/.config/nvim.worktrees/<name>` (plain `nvim` loads the main checkout), from a plain terminal tab that is not inside herdr:

  ```sh
  export NVIM_APPNAME=nvim.worktrees/<name>
  herdr --session nvim-test   # then run `nvim` in the pane
  # teardown, same shell, after detaching
  herdr session stop nvim-test; herdr session delete nvim-test; rm -rf ~/.local/state/nvim.worktrees
  ```

  `Alt+J` still runs the `toggle.lua` named in herdr's `config.toml`, i.e. the main checkout's.

## Architecture

- `init.lua` sets the leader, calls `vim.loader.enable()`, then requires modules in this order: `config.options` → `config.pack` → `config.keymaps` → `config.autocmds` → `plugins.ui` → `plugins.explorer` → `plugins.picker` → `plugins.lsp` → `plugins.treesitter` → `plugins.format` → `plugins.git` → `plugins.branch` → `plugins.agent` → `plugins.review` → `plugins.diffwrap` → `plugins.changes` → `plugins.tasks` → `plugins.debug` → `config.session`.
- `lua/config/pack.lua` is the single plugin list: one `vim.pack.add({...}, { confirm = false })` call plus a `PackChanged` hook that runs `:TSUpdate` when nvim-treesitter updates. To add a plugin, add a spec row there, then configure it in the matching `lua/plugins/<area>.lua` module (or a new module required from `init.lua`).
- `nvim-pack-lock.json` is vim.pack's lockfile and is meant to be committed; revert a bad update with `git checkout HEAD -- nvim-pack-lock.json`. The old `lazy-lock.json` was removed along with lazy.nvim.
- `lua/plugins/*.lua` are plain modules, not plugin-manager specs. Each configures its plugins and owns that area's keymaps.
- `lua/config/tools.lua` is the single list of Mason packages and treesitter parsers. Missing Mason packages are installed asynchronously on `VimEnter` (UI sessions only).
- `lua/overseer/template/user_build.lua` is an overseer template provider for CMake (and plain `make` when there is no CMakeLists.txt).

Cross-file wiring worth knowing:

- **LSP** (`plugins/lsp.lua`): mason installs binaries only (no mason-lspconfig). Servers are enabled explicitly with `vim.lsp.enable{…}` and use nvim-lspconfig's `lsp/*.lua` configs. `ts_ls` drops 5 exact diagnostic messages (`ts_filtered_messages`). `lua_ls` gets the nvim runtime library in `on_init`. Completion is built-in (`'autocomplete'`, `'complete'` with `o`, `vim.lsp.completion.enable` on attach); `<Tab>`/`<S-Tab>` move through the menu or jump snippet fields, `<CR>` accepts only a selected item and otherwise falls through to mini.pairs.
- **Formatting** is conform only (`plugins/format.lua`), with format-on-save and an LSP fallback.
- **Auto-reload** (`config/autocmds.lua`): a 1 s `vim.uv` timer plus `FocusGained`/`BufEnter`/`WinEnter`/`TermLeave`/`CursorHold` run `checktime`, because Claude edits files while nvim stays visible or in the background; herdr panes get `FocusGained` on tab switch. neo-tree uses the libuv file watcher.
- **Agent** (`plugins/agent.lua`, `config/herdr.lua`, `herdr/toggle.lua`): claudecode.nvim with a custom terminal provider.
  - `config/herdr.lua` is the only herdr CLI wrapper. It requires nothing, because `toggle.lua` loads it with `nvim -l`.
  - The provider creates a herdr tab `claude` with the plugin's env and runs Claude in its shell; outside herdr the provider is `'none'`.
  - nvim creates the tab at `VimEnter` (no file args, not nested) and names its own tab `editor`. A leftover `claude` tab is never recreated. After an nvim restart, run `/ide` in Claude.
  - Diff open/close switches herdr tabs, only while the workspace is focused, because `tab focus` would switch workspaces (manual permission mode only; auto mode shows no IDE diffs).
  - Diagnostics are sent with `pane send-text` as a bracketed paste, only to a pane herdr detects as `claude`; otherwise they go to the `+` register.
  - `Alt+J` is a herdr `[[keys.command]]` running `herdr/toggle.lua` (see README).
- **User review** (`plugins/review.lua`): review.nvim on codediff, plus snapshot, submit and replies of our own. The `amc-handle-user-review` skill reads the file it writes.
  - The diff compares two commits. The snapshot is a hidden commit of all current files (ignored files and `docs/work-items/` left out), built in a copy of the index. Refs: `refs/user-review/<checkout>/pending/{base,snapshot}` until submitted, then `.../<n>`.
  - The file is `docs/work-items/<slug>/user-review-<n>.md` in the outer checkout. Format-on-save is off for it.
  - review.nvim's `close` key is off (closing exports and archives the drafts), so `q` is codediff's and keeps them. Its `BufWritePost` autocmd is removed, because it moves drafts when a live file is written.
  - It relies on review.nvim internals (`store`, the autocmd group `review`): keep the `1.*` pin.
  - It wraps `codediff.core.git` so a commit-to-commit diff cannot stage or reset files (also outside reviews): keep the `4.*` pin.
  - `paste` in `plugins/agent.lua` sends both the review command and diagnostics.
- **Diff wrapping** (`plugins/diffwrap.lua`): soft wrap in side-by-side codediff views. It pads the two panes to equal screen rows with blank virtual lines and syncs their scroll itself instead of `scrollbind`.
  - It wraps codediff's `compat.set_win_local`, `render.establish_scrollbind` and `ui.core.render_diff`, and `review.marks.refresh`, installed on the first diff: keep the `4.*` / `1.*` pins.
  - A one-file view only wraps. Conflict and inline views stay `nowrap`.
  - Limits: a one-sided block taller than the window misaligns until the next shared line or the end of the file, and a tall last block scrolls to its end only from the pane that holds it; `scrolloff` is 0 in two-pane diffs.
- **Change overview** (`plugins/changes.lua`): `change i/N` (and `file j/M` in diffs) on the statusline, and in diffs a text minimap. It is a real split (filetype `changestrip`), not a float, which would hide wrapped text; `codediff.ui.layout.arrange` is wrapped so the split is closed while codediff sizes its windows. The strip window is `winfixbuf`, so `:windo bnext` / `:windo e` report an error on it. Conflict views get no minimap and no counter. Relies on codediff internals: keep the `4.*` pin.
- **Sessions** (`config/session.lua`): hand-rolled. Saved on `VimLeavePre` and restored on `VimEnter` only when nvim starts with no file args and no stdin, outside `$HOME` and `/`. Files live in `stdpath('state')/sessions/<cwd with / → %>.vim`, so nothing is written into projects. Terminal, neo-tree, dap-view, overseer, codediff and diff windows are closed before saving; neo-tree is reopened after restore. `:SessionDelete` removes the current project's session. A legacy `./.nvim/session.vim` is sourced once if no state session exists.
- **Build tasks** (`plugins/tasks.lua`): overseer. `<M-B>` runs `run_task{ tags = {'BUILD'} }` (a picker appears when several BUILD templates match, e.g. tasks.json plus CMake). The CMake build dir is, in order: `vim.g.cmake_build_dir` from the project's `.nvim.lua` (`'exrc'` is on; run `:trust` once), `cmake.buildDirectory` from `.vscode/settings.json`, then `build/`.
- **Debugging** (`plugins/debug.lua`): nvim-dap with hand-defined adapters (codelldb/lldb, pwa-node/node, python/debugpy, bash) from Mason binaries, and nvim-dap-view. `dap.continue()` reads `.vscode/launch.json` itself on every start. Starting a session closes neo-tree.
- **Git review** (`plugins/git.lua`): gitsigns hunks and inline current-line blame (on by default), codediff.nvim for working-tree diffs (downloads a prebuilt library on first use), lazygit in a floating terminal that runs `checktime` on exit.
- **Branches** (`plugins/branch.lua`): statusline branch read from `HEAD`, separate branch and worktree dropdowns on fzf-lua; a worktree opens as its own herdr workspace (`herdr worktree open`) with nvim in a tab `editor`; new worktrees go to `<repo>.worktrees/<name>`.
- **UI** (`plugins/ui.lua`): catppuccin frappe, mini.nvim (icons with the nvim-web-devicons mock, statusline, clue, ai, surround, pairs, bufremove), and bufferline.nvim as a buffer tabline (catppuccin theme; closes through mini.bufremove; `custom_filter` hides terminals and the neo-tree/dap-view/codediff buffers). Leader groups are registered in the mini.clue `clues` list; add one there when introducing a new `<leader>` prefix.

## Keymaps

Leader is `<Space>`. Alt keys need the Option key sent as Alt (see README). `M-j` is a herdr binding. In the Claude tab Alt+B/D/F/M/O/P/T/V/Y belong to Claude.

| Key | Action |
|-----|--------|
| `<M-p>` / `<M-F>` | fzf-lua files / live grep (visual: grep selection) |
| `<C-s>` | write |
| `<C-/>` | toggle comment (built-in `gc`) |
| `<M-b>`, `<leader>e` | toggle neo-tree (winbar tabs: Files / Git; in Git, `D` opens a side-by-side CodeDiff of the file vs HEAD) |
| `<M-w>` | close editor (`config/bufclose.lua`: keeps the layout; closes a codediff tab) |
| `<M-j>` | herdr: switch editor / Claude tab |
| `<S-h>` / `<S-l>`, `[b` / `]b` | previous / next buffer in the tabline |
| `<M-B>`, `<leader>tb` | run the build task |
| `<F2>` / `<F12>`, `gd` | LSP rename / go to definition |
| `<F5>` `<S-F5>` `<F9>` `<F10>` `<F11>` `<S-F11>` | debug continue, stop, breakpoint, step over, into, out (`<F17>`/`<F23>` are aliases of `<S-F5>`/`<S-F11>`) |
| `<leader>a…` | agent: `c` toggle, `f` focus, `C`/`R` continue/resume, `m` model, `s` send selection (visual) or tree file (neo-tree), `b` add current file, `e`/`E` send line/buffer diagnostics, `a`/`d` accept/reject diff |
| `]c` / `[c` | in diffs: next/previous change, continuing into the next/previous file (in file history they stay in the commit) |
| `]h` `[h`, `<leader>g…` | next/prev hunk; git: `p`/`i` preview, `s`/`r` stage/reset, `S`/`R` buffer, `b` branch dropdown (also click the statusline branch), `w` worktree dropdown (also right click it), `l` blame popup, `B` toggle inline blame, `d`/`f`/`h` CodeDiff, `g` lazygit |
| `<leader>rr` / `rs` / `rl` | review: open changes / submit (in the diff: write the file; in the file: paste the command into Claude) / replies in quickfix |
| in the review diff | `i` comment, `F` file comment, `e`/`d` edit/delete, `r` reviewed, `q` close (drafts kept) |
| `<leader>p` | find file |
| `<leader>f…` | find (fzf-lua) |
| `<leader>c…` | code: `f` format, `a` code action |
| `<leader>t…` / `<leader>d…` | tasks / debug |

Grep for a key (`grep -rn "<leader>x" lua init.lua`) before binding it.

## Gotchas

- `vim.pack` is marked experimental in 0.12. nvim-treesitter tracks the `main` branch and fzf-lua/nvim-dap track their default branches; the lockfile is the real pin.
- In headless runs, `-c` commands execute before `VimEnter` (so before session restore), and the cursor row is 0 until the first redraw; use `-c 1` before cursor-dependent calls such as `dap.set_breakpoint()`.
- `:MasonInstall` in headless mode reports tar's verbose output as an `E5108 … Vim:x bin/` error even though the install succeeds.

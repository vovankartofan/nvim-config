# nvim

A minimal, personal Neovim config: Vim motions with Alt/Ctrl/F-key shortcuts, built around Claude Code running in its own tmux window (claudecode.nvim), with a buffer tabline (bufferline.nvim). Plugins are managed by the built-in `vim.pack`. See `CLAUDE.md` for the layout and keymaps.

## Requirements

- Neovim >= 0.12, git, a C compiler
- Homebrew: `brew install ripgrep fd fzf lazygit stylua tree-sitter-cli tmux`
- `claude` (Claude Code) on PATH
- Option key sent as Alt. Ghostty: `macos-option-as-alt = left` (left Option then no longer types special characters). Terminal.app: Settings > Profiles > Keyboard > Use Option as Meta key.

## Bootstrap

```sh
nvim --headless '+qa'
nvim --headless -c "lua vim.cmd('MasonInstall ' .. table.concat(require('config.tools').mason_packages, ' '))" -c qa
nvim --headless -c "lua require('nvim-treesitter').install(require('config.tools').parsers):wait(300000)" -c qa
```

## Workspace

Add an alias to your shell rc:

```sh
alias ws=~/.config/nvim/tmux/workspace.sh
```

- `ws [dir]` creates or reattaches the folder's tmux session (a new one is named after the folder). A second folder with the same name gets a path checksum as suffix.
- `<leader>gb` or a click on the branch in the statusline: branches. `enter` switches (a branch checked out in a worktree, marked `+`, opens that worktree's session); `ctrl-a`, or `enter` on a name that matches nothing, creates the branch.
- `<leader>gw` or a right click on the branch: worktrees. `enter` opens one in its own session (outside tmux it shows the command instead); `ctrl-a`, or `enter` on a name that matches nothing, creates a worktree for that branch in `<repo>.worktrees/`. Blame popup is `<leader>gl`.
- Window `editor` is nvim, window `claude` is created by nvim, other windows are free.
- `Alt+J` switches between `editor` and `claude`. `Ctrl+B d` detaches. Press `Ctrl+B` twice to send it to Claude.
- After restarting nvim, run `/ide` in Claude to reconnect.
- Outside tmux, run `claude` in another terminal and connect with `/ide`.
- Optional, only for sessions started with plain `tmux`: add `source-file ~/.config/nvim/tmux/tmux.conf` to `~/.config/tmux/tmux.conf`.

## Review

Review an agent's changes and send all comments at once. The `amc-handle-user-review` skill must be installed for the agent.

- `<leader>rr` picks a checkout and what to compare, then opens the diff on a snapshot of it.
- In the diff: `i` comment (also on a visual selection), `F` file comment, `e` / `d` edit / delete, `r` mark reviewed, `q` close. Drafts are kept, and `<leader>rr` reopens the same snapshot.
- `<leader>rs` in the diff writes `user-review-<n>.md` and opens it; add a comment on the whole change under `C1`. `<leader>rs` in that file pastes the command into Claude: press Enter there.
- `<leader>rl` lists the comments and replies in quickfix.
- `:Review clear` in the diff tab drops the draft review. Do not use `:Review close`: it archives the drafts.
- Long lines wrap in side-by-side diffs (review and git), with both sides row-aligned. The inline (`t`) and conflict views do not wrap. A one-sided block taller than the window can be off until the next shared line or the end of the file; at the end of a file, scroll in the pane that holds the block to reach its last line.
- `]c` / `[c` jump between changes and continue into the next / previous file (in file history they stay in the file; conflict views have no counter or minimap). The statusline shows `change i/N` and `file j/M`; a minimap on the right of the diff marks the changes.

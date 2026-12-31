-- Branch name in the statusline: left click or <leader>gb for branches, right click or <leader>gw for worktrees.

local statusline = require 'mini.statusline'
local herdr = require 'config.herdr'

local function first_line(path)
  local f = io.open(path)
  if not f then
    return
  end
  local line = f:read '*l' -- nil for a directory
  f:close()
  return line
end

-- read HEAD ourselves: gitsigns leaves g:gitsigns_head unset in linked worktrees
local function head()
  local cwd = vim.fn.getcwd() -- '' once the directory is deleted, which vim.fs.root rejects
  local root = cwd ~= '' and vim.fs.root(cwd, '.git')
  if not root then
    return
  end
  local dir = root .. '/.git'
  local link = (first_line(dir) or ''):match '^gitdir: (.+)' -- worktree, submodule
  if link then
    dir = vim.fn.isabsolutepath(link) == 1 and link or root .. '/' .. link
  end
  local ref = first_line(dir .. '/HEAD')
  return ref and (ref:match '^ref: refs/heads/(.+)' or ref:sub(1, 7))
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

local function run(cmd)
  local r = vim.system(cmd, { text = true, cwd = vim.fn.getcwd() }):wait()
  return r.code == 0, vim.trim(r.stdout or ''), vim.trim(r.stderr or '')
end

local function git(...)
  return run { 'git', ... }
end

local function start_nvim(tab_id, pane_id)
  local ok, err = herdr.call('tab', 'rename', tab_id, 'editor')
  if ok then
    ok, err = herdr.call('pane', 'run', pane_id, 'nvim')
  end
  if not ok then
    notify(err, vim.log.levels.ERROR)
  end
end

-- for a checkout `worktree open` does not know: git names a submodule's git dir, not its folder
local function open_directory(path)
  local real = vim.uv.fs_realpath(path) or path
  local result = herdr.call('pane', 'list')
  for _, pane in ipairs(result and result.panes or {}) do
    if pane.cwd == real then
      local ok, err = herdr.call('workspace', 'focus', pane.workspace_id)
      return ok and { already_open = true, workspace = { workspace_id = pane.workspace_id } }, err
    end
  end
  return herdr.call('workspace', 'create', '--cwd', path, '--focus')
end

local function open_workspace(path, main)
  if vim.env.HERDR_ENV ~= '1' then
    notify('Not in herdr, open nvim in ' .. path, vim.log.levels.WARN)
    return
  end
  local opened, err = herdr.call('worktree', 'open', '--cwd', main, '--path', path, '--focus')
  if not opened and err:find 'worktree_not_found' then
    opened, err = open_directory(path)
  end
  if not opened then
    notify(err, vim.log.levels.ERROR)
    return
  end
  local id = opened.workspace.workspace_id
  if not opened.already_open then
    start_nvim(opened.root_pane.tab_id, opened.root_pane.pane_id)
  elseif not herdr.tab(id, 'editor') then
    local created, create_err = herdr.call('tab', 'create', '--workspace', id, '--cwd', path, '--label', 'editor', '--focus')
    if not created then
      notify(create_err, vim.log.levels.ERROR)
      return
    end
    start_nvim(created.tab.tab_id, created.root_pane.pane_id)
  end
end

local function has_unsaved(top)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].modified and vim.bo[buf].buftype == '' then
      local name = vim.api.nvim_buf_get_name(buf)
      if vim.startswith(vim.fs.normalize(vim.uv.fs_realpath(name) or name), top .. '/') then
        return true
      end
    end
  end
  return false
end

-- git's own message is shown on success and on failure (dirty tree, bad name, ...)
local function switch(...)
  local ok, out, err = git('switch', ...)
  notify(err ~= '' and err or out, not ok and vim.log.levels.ERROR or nil)
  if ok then
    vim.cmd.checktime()
    vim.defer_fn(vim.cmd.redrawstatus, 100) -- nvim is still leaving the picker's terminal mode here
  end
end

-- worktrees first, then local branches that are not checked out anywhere
local function list(top)
  local items, by_branch, main = {}, {}, nil
  local _, out = git('worktree', 'list', '--porcelain')
  local _, common = git('rev-parse', '--path-format=absolute', '--git-common-dir')
  local _, gitdir = git('rev-parse', '--path-format=absolute', '--git-dir')
  for i, block in ipairs(vim.split(out, '\n\n')) do
    local path = block:match '^worktree ([^\n]+)'
    -- in a submodule or --separate-git-dir repo git reports the git dir as the main worktree
    if i == 1 and path == common and not block:match '\nbare' then
      if gitdir == common then
        path = top
      else
        local ok, real = git('-C', path, 'rev-parse', '--show-toplevel')
        path = ok and real or nil
      end
    end
    if i == 1 then
      main = path
    end
    if path and not block:match '\nbare' and not block:match '\nprunable' then
      local branch = block:match '\nbranch refs/heads/([^\n]+)'
      local item = { path = path, branch = branch, current = path == top }
      table.insert(items, item)
      if branch then
        by_branch[branch] = item
      end
    end
  end
  local _, refs = git('for-each-ref', '--sort=-committerdate', '--format=%(refname:lstrip=2)', 'refs/heads')
  for _, branch in ipairs(vim.split(refs, '\n', { trimempty = true })) do
    if not by_branch[branch] then
      table.insert(items, { branch = branch })
    end
  end
  return items, by_branch, main or top
end

local function new_worktree(name, by_branch, main)
  if by_branch[name] then
    if not by_branch[name].current then
      open_workspace(by_branch[name].path, main)
    end
    return
  end
  local path = main .. '.worktrees/' .. name:gsub('/', '-')
  local ok, _, err
  if git('show-ref', '--verify', '--quiet', 'refs/heads/' .. name) then
    ok, _, err = git('worktree', 'add', path, name)
  else
    ok, _, err = git('worktree', 'add', '-b', name, path)
  end
  if not ok then
    notify(err, vim.log.levels.ERROR)
    return
  end
  notify('Created worktree ' .. path)
  open_workspace(path, main)
end

-- a dropdown sitting on the statusline, at the left edge
local function dropdown(entries)
  local width = 40
  for _, entry in ipairs(entries) do
    width = math.max(width, vim.api.nvim_strwidth(entry) + 6)
  end
  local height = math.min(#entries + 5, 12, vim.o.lines - 3) -- prompt, rule, hint, borders
  return {
    height = height,
    width = math.min(width, vim.o.columns - 2),
    row = vim.o.lines - vim.o.cmdheight - 1 - height,
    col = 0,
    backdrop = false,
    -- releasing the statusline click outside the picker would leave terminal mode
    on_create = function(e)
      for _, release in ipairs { '<LeftRelease>', '<RightRelease>' } do
        vim.keymap.set('t', release, '<Nop>', { buffer = e.bufnr })
      end
    end,
  }
end

local function show(entries, ghost, hint, no_match_hint, actions)
  require('fzf-lua').fzf_exec(entries, {
    prompt = '  ',
    fzf_opts = {
      ['--no-multi'] = true,
      ['--info'] = 'hidden',
      ['--header'] = hint,
      ['--ghost'] = ghost,
    },
    fzf_args = '--color=ghost:italic',
    keymap = {
      fzf = {
        result = ([=[transform-header:[ "$FZF_MATCH_COUNT" = 0 ] && echo '%s' || echo '%s']=]):format(no_match_hint, hint),
      },
    },
    winopts = dropdown(entries),
    actions = actions,
  })
end

local function typed(opts)
  return vim.trim(opts.last_query or '')
end

local function repo()
  if vim.fn.getcwd() == '' then
    notify('The current directory no longer exists', vim.log.levels.WARN)
    return
  end
  local ok, top, err = git('rev-parse', '--show-toplevel')
  if not ok then
    notify(err, vim.log.levels.WARN)
    return
  end
  return top, list(top)
end

local function pick_branch()
  local top, items, _, main = repo()
  if not top then
    return
  end
  local entries, by_entry = {}, {}
  for _, item in ipairs(items) do
    if item.branch then
      local entry = (item.current and '*' or item.path and '+' or ' ') .. ' ' .. item.branch
      table.insert(entries, entry)
      by_entry[entry] = item
    end
  end

  local function create(opts)
    local name = typed(opts)
    if name ~= '' then
      switch('-c', name)
    end
  end

  show(entries, 'Switch or create a branch…', 'enter: switch | ctrl-a: new', 'enter: create this branch', {
    ['enter'] = function(selected, opts)
      local item = by_entry[selected[1]]
      if not item then
        create(opts)
      elseif item.current then
        return
      elseif item.path then
        open_workspace(item.path, main)
      elseif has_unsaved(top) then
        notify('Save or discard the modified buffers first', vim.log.levels.WARN)
      else
        switch(item.branch)
      end
    end,
    ['ctrl-a'] = function(_, opts)
      create(opts)
    end,
  })
end

local function pick_worktree()
  local top, items, by_branch, main = repo()
  if not top then
    return
  end
  local entries, by_entry = {}, {}
  for _, item in ipairs(items) do
    if item.path then
      local entry = (item.current and '*' or ' ') .. ' ' .. (item.branch or vim.fs.basename(item.path))
      if by_entry[entry] then -- a detached folder named like a branch
        entry = entry .. '  ' .. item.path
      end
      table.insert(entries, entry)
      by_entry[entry] = item
    end
  end

  local function create(opts)
    local name = typed(opts)
    if name ~= '' then
      new_worktree(name, by_branch, main)
    end
  end

  show(entries, 'Open or create a worktree…', 'enter: open | ctrl-a: new', 'enter: create this worktree', {
    ['enter'] = function(selected, opts)
      local item = by_entry[selected[1]]
      if not item then
        create(opts)
      elseif not item.current then
        open_workspace(item.path, main)
      end
    end,
    ['ctrl-a'] = function(_, opts)
      create(opts)
    end,
  })
end

function _G.GitBranchClick(_, _, button)
  local open = button == 'l' and pick_branch or button == 'r' and pick_worktree
  if open then
    vim.schedule(open) -- no :stopinsert here, in normal mode it cancels the picker's startinsert
  end
end

-- the same branch in every window (neo-tree too), clickable
statusline.section_git = function(args)
  local name = not statusline.is_truncated(args.trunc_width) and head()
  if not name then
    return ''
  end
  return '%@v:lua.GitBranchClick@\u{e0a0} ' .. name:gsub('%%', '%%%%') .. '%X'
end

vim.keymap.set('n', '<leader>gb', pick_branch, { desc = 'Branches' })
vim.keymap.set('n', '<leader>gw', pick_worktree, { desc = 'Worktrees' })

require('review').setup {
  keymaps = { close = false, export_clipboard = false, clear_comments = false, send_sidekick = false },
  export = { clipboard = false, clear_on_close = false },
}
-- review.nvim moves drafts when a live file is written; drafts belong to a snapshot
vim.api.nvim_clear_autocmds { group = 'review', event = 'BufWritePost' }

-- codediff treats the files of a commit-to-commit diff as unstaged changes, so its git keys would act on the real checkout
local codediff_git = require 'codediff.core.git'
for _, action in ipairs { 'stage_file', 'unstage_file', 'stage_all', 'unstage_all', 'restore_file', 'delete_untracked' } do
  local run = codediff_git[action]
  codediff_git[action] = function(...)
    local explorer = require('review.hooks').get_explorer(vim.api.nvim_get_current_tabpage())
    local target = explorer and explorer.data.target_revision
    if target and target ~= 'WORKING' and target ~= ':0' then
      return select(-1, ...) 'This diff compares two commits: it is read-only'
    end
    return run(...)
  end
end

local review_file = '/user%-review%-(%d+)%.md$'

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO)
end

local function warn(msg)
  notify(msg, vim.log.levels.WARN)
end

local function fail(msg)
  notify(msg, vim.log.levels.ERROR)
end

-- keeps leading whitespace: the output may be quoted code
local function git(dir, args, env)
  local result = vim.system(vim.list_extend({ 'git', '-C', dir }, args), { text = true, env = env }):wait()
  if result.code ~= 0 then
    return nil, vim.trim(result.stderr or '')
  end
  return (result.stdout:gsub('\n+$', ''))
end

local function rev(dir, name)
  return git(dir, { 'rev-parse', '-q', '--verify', name })
end

local function targets()
  local cwd = vim.uv.fs_realpath(vim.fn.getcwd())
  local outer = git(cwd, { 'rev-parse', '--show-toplevel' })
  if not outer then
    return {}
  end
  while true do
    local parent = git(outer, { 'rev-parse', '--show-superproject-working-tree' })
    if not parent or parent == '' then
      break
    end
    outer = parent
  end

  local list, main, current = {}, nil, nil
  for _, block in ipairs(vim.split(git(outer, { 'worktree', 'list', '--porcelain' }) or '', '\n\n')) do
    local path = block:match '^worktree ([^\n]+)'
    local top = path and not block:match '\nbare' and vim.uv.fs_realpath(path)
    main = main or vim.uv.fs_realpath(path or '')
    if top then
      local name = vim.fs.basename(top)
      local subs = git(top, { 'submodule', 'foreach', '--quiet', '--recursive', 'echo $displaypath' }) or ''
      subs = vim.list_extend({ '.' }, vim.split(subs, '\n', { trimempty = true }))
      -- the work item sits in a submodule when that is the project
      local slug, item = 'user-review', nil
      if top ~= main then
        for _, sub in ipairs(subs) do
          if vim.fn.isdirectory(top .. '/' .. sub .. '/docs/work-items/' .. name) == 1 then
            slug, item = name, top .. '/' .. sub
            break
          end
        end
      end
      for _, sub in ipairs(subs) do
        local dir = sub == '.' and top or vim.uv.fs_realpath(top .. '/' .. sub)
        if dir then
          local t = { dir = dir, top = top, repo = sub, label = sub == '.' and name or name .. '/' .. sub, slug = slug, item = item }
          table.insert(list, t)
          if vim.startswith(cwd .. '/', dir .. '/') and (not current or #dir > #current.dir) then
            current = t
          end
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if (a == current) ~= (b == current) then
      return a == current
    end
    return a.label < b.label
  end)
  return list
end

local function ref(dir, leaf)
  return 'refs/user-review/' .. (vim.fs.basename(dir):gsub('[^%w_-]', '-')) .. '/' .. leaf
end

-- The pending refs follow the first draft, so drafts only ever reopen the snapshot they were made on
local draft_store = require 'review.store'
local add_draft = draft_store.add
draft_store.add = function(...)
  local dir = require('review.utils').project_root()
  local explorer = require('review.hooks').get_explorer(vim.api.nvim_get_current_tabpage())
  local data = explorer and explorer.data
  local made_on = {}
  if data and data.base_revision and data.target_revision and vim.uv.fs_realpath(data.git_root) == dir then
    -- both or neither: a diff against the working tree has no snapshot to reopen
    local base, snap = rev(dir, data.base_revision .. '^{commit}'), rev(dir, data.target_revision .. '^{commit}')
    if base and snap then
      made_on = { ['pending/base'] = base, ['pending/snapshot'] = snap }
    end
  end
  draft_store.load(true)
  local first = draft_store.count() == 0
  for _, leaf in ipairs { 'pending/base', 'pending/snapshot' } do
    local pending = rev(dir, ref(dir, leaf))
    if first then
      git(dir, made_on[leaf] and { 'update-ref', ref(dir, leaf), made_on[leaf] } or { 'update-ref', '-d', ref(dir, leaf) })
    elseif pending and pending ~= made_on[leaf] then
      warn 'Not added: the drafts belong to another diff. Reopen it with <leader>rr, or drop them with :Review clear'
      return false
    end
  end
  return add_draft(...)
end

local function last_n(dir)
  local best
  for _, name in ipairs(vim.split(git(dir, { 'for-each-ref', '--format=%(refname:lstrip=3)', ref(dir, '') }) or '', '\n')) do
    if name:match '^%d+$' then
      best = math.max(best or 0, tonumber(name))
    end
  end
  return best
end

-- All current files as a tree, built in a copy of the index so the real one is untouched
local function snapshot_tree(dir)
  if not rev(dir, 'HEAD') then
    return nil, 'no commit yet'
  end
  local tmp = vim.fn.tempname()
  local function build()
    local real, err = git(dir, { 'rev-parse', '--path-format=absolute', '--git-path', 'index' })
    if not real then
      return nil, err
    end
    local st = vim.uv.fs_stat(real)
    if st then
      assert(vim.uv.fs_copyfile(real, tmp))
      -- git's racy-file check needs the old mtime
      assert(vim.uv.fs_utime(tmp, st.atime.sec, st.mtime.sec))
    end
    local env = { GIT_INDEX_FILE = tmp }
    local out
    for _, args in ipairs { { 'add', '-A' }, { 'reset', '-q', 'HEAD', '--', 'docs/work-items' }, { 'write-tree' } } do
      out, err = git(dir, args, env)
      if not out then
        return nil, err
      end
    end
    return out
  end
  local ok, tree, err = pcall(build)
  vim.uv.fs_unlink(tmp)
  if not ok then
    return nil, tree
  end
  return tree, err
end

local function task_start(t)
  if t.item then
    local path = t.item .. '/docs/work-items/' .. t.slug .. '/task-status.md'
    local text = vim.fn.filereadable(path) == 1 and table.concat(vim.fn.readfile(path), '\n') or ''
    local sha = text:match '%*%*Starting commit:%*%*%s*`?(%x+)'
    if sha and git(t.dir, { 'merge-base', '--is-ancestor', sha, 'HEAD' }) then
      return rev(t.dir, sha .. '^{commit}')
    end
  end
  for _, name in ipairs { 'main', 'master', 'origin/HEAD' } do
    if rev(t.dir, name .. '^{commit}') then
      return git(t.dir, { 'merge-base', 'HEAD', name })
    end
  end
end

-- `snap` nil: commit the snapshot tree once this scope is picked
local function scopes(t, tree)
  local dir, list = t.dir, {}
  local head = rev(dir, 'HEAD')
  local function tree_of(commit)
    return rev(dir, commit .. '^{tree}')
  end
  local start = task_start(t)
  if start and start ~= head and tree_of(start) ~= tree then
    table.insert(list, { label = 'Whole task', base = start })
  end
  if tree_of 'HEAD' ~= tree then
    table.insert(list, { label = 'Uncommitted', base = head })
  end
  local parent = rev(dir, 'HEAD~1')
  if parent and tree_of(parent) ~= tree_of 'HEAD' then
    table.insert(list, { label = 'Last commit', base = parent, snap = head })
  end
  local n = last_n(dir)
  local last = n and rev(dir, ref(dir, n))
  if last and tree_of(last) ~= tree then
    table.insert(list, { label = 'Since my last review', base = last })
  end
  return list
end

local function open_review(t)
  vim.cmd.tabnew()
  vim.bo.bufhidden = 'wipe'
  -- codediff takes the repo from the current buffer, so it has to start from an empty one
  vim.cmd.tcd(vim.fn.fnameescape(t.dir))
  local empty = vim.api.nvim_get_current_tabpage()

  local function close_empty()
    if vim.api.nvim_tabpage_is_valid(empty) and #vim.api.nvim_list_tabpages() > 1 then
      vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(empty))
    end
  end

  local function start(base, snap)
    vim.schedule(function()
      if not vim.api.nvim_tabpage_is_valid(empty) then
        return
      end
      vim.api.nvim_set_current_tabpage(empty)
      require('review').open_commits(base, snap)
      if vim.api.nvim_get_current_tabpage() == empty then
        warn 'The diff did not open'
      else
        close_empty()
      end
    end)
  end

  local store = require 'review.store'
  store.load(true)
  local count = store.count()
  if count > 0 then
    local base, snap = rev(t.dir, ref(t.dir, 'pending/base')), rev(t.dir, ref(t.dir, 'pending/snapshot'))
    if base and snap then
      notify(('Reopening the unsubmitted review (%d comments)'):format(count))
      start(base, snap)
    else
      warn(('%d comments belong to no review; open :Review list, or :Review clear (in %s) to drop them'):format(count, t.dir))
      close_empty()
    end
    return
  end

  local tree, err = snapshot_tree(t.dir)
  if not tree then
    fail('Snapshot failed: ' .. err)
    close_empty()
    return
  end
  local list = scopes(t, tree)
  if #list == 0 then
    notify 'Nothing to review'
    close_empty()
    return
  end
  vim.ui.select(list, {
    prompt = 'Review',
    kind = 'user_review',
    format_item = function(s)
      return s.label
    end,
  }, function(scope)
    if not scope then
      close_empty()
      return
    end
    local snap, e = scope.snap, nil
    if not snap then
      snap, e = git(t.dir, { 'commit-tree', tree, '-p', 'HEAD', '-m', 'user review snapshot' })
    end
    local ok = snap ~= nil
    for leaf, sha in pairs { ['pending/base'] = scope.base, ['pending/snapshot'] = snap } do
      if ok then
        ok, e = git(t.dir, { 'update-ref', ref(t.dir, leaf), sha })
      end
    end
    if not ok then
      fail('Snapshot failed: ' .. e)
      close_empty()
      return
    end
    start(scope.base, snap)
  end)
end

local function review()
  local list = targets()
  if #list == 0 then
    notify 'Not a git repository'
  elseif #list == 1 then
    open_review(list[1])
  else
    vim.ui.select(list, {
      prompt = 'Review which checkout',
      kind = 'user_review',
      format_item = function(t)
        return t.label
      end,
    }, function(t)
      if t then
        open_review(t)
      end
    end)
  end
end

-- not a diff pane that shows a tracked review file
local function is_review_file(name)
  return name:match(review_file) and not name:match '^codediff://'
end

local function quote(dir, commit, c)
  local out = c.line > 0 and git(dir, { 'show', commit .. ':' .. c.file })
  if not out then
    return {}
  end
  local all = vim.split(out, '\n', { plain = true })
  local lines, longest = {}, 2
  for i = c.line, c.line_end or c.line do
    local line = all[i] or ''
    for run in line:gmatch '`+' do
      longest = math.max(longest, #run)
    end
    table.insert(lines, line)
  end
  local fence = ('`'):rep(longest + 1)
  table.insert(lines, 1, fence)
  table.insert(lines, fence)
  return lines
end

local function render(n, t, base, snap, comments)
  local lines = {
    '# User review ' .. n,
    '',
    '- **Repo:** ' .. t.repo,
    '- **Base:** ' .. base,
    '- **Snapshot:** ' .. snap,
    '',
    '## C1 · general',
    '',
    '',
  }
  for i, c in ipairs(comments) do
    local place = c.file
    if c.line > 0 then
      place = place .. ':' .. c.line .. (c.line_end and '-' .. c.line_end or '') .. (c.side == 'old' and ' (old)' or '')
    end
    table.insert(lines, ('## C%d · %s%s'):format(i + 1, place, c.type ~= 'note' and ' · ' .. c.type or ''))
    vim.list_extend(lines, quote(t.dir, c.side == 'old' and base or snap, c))
    for _, line in ipairs(vim.split(c.text, '\n', { plain = true })) do
      -- indented, so that text never reads as a heading or a reply
      if line:match '^## C%d' or line:match '^%*%*Reply %(' then
        line = ' ' .. line
      end
      table.insert(lines, line)
    end
    table.insert(lines, '')
  end
  return lines
end

local function submit()
  local name = vim.api.nvim_buf_get_name(0)
  if is_review_file(name) then
    local ok, err = pcall(vim.cmd.update)
    if not ok then
      fail('Not sent, the file could not be saved: ' .. err)
      return
    end
    require('plugins.agent').paste('/amc-handle-user-review ' .. name)
    return
  end

  local dir = vim.uv.fs_realpath(vim.fn.getcwd())
  local t = vim.iter(targets()):find(function(x)
    return x.dir == dir
  end)
  local base = t and rev(dir, ref(dir, 'pending/base'))
  local snap = t and rev(dir, ref(dir, 'pending/snapshot'))
  -- the file list, because the panes report no revision for an added or deleted file
  local explorer = require('review.hooks').get_explorer(vim.api.nvim_get_current_tabpage())
  local data = explorer and explorer.data
  if
    not (base and snap and data and data.git_root)
    or vim.uv.fs_realpath(data.git_root) ~= dir
    or data.base_revision ~= base
    or data.target_revision ~= snap
  then
    warn 'Nothing to submit: open a review with <leader>rr'
    return
  end

  local store = require 'review.store'
  store.load(true)
  local folder = t.top .. '/docs/work-items/' .. t.slug
  local n = last_n(dir) or 0
  for file in vim.fs.dir(folder) do
    n = math.max(n, tonumber(('/' .. file):match(review_file)) or 0)
  end
  n = n + 1
  local path = ('%s/user-review-%d.md'):format(folder, n)
  local ok, err = pcall(function()
    local lines = render(n, t, base, snap, store.get_all())
    vim.fn.mkdir(folder, 'p')
    assert(vim.fn.writefile(lines, path) == 0, 'write failed: ' .. path)
  end)
  if not ok then
    fail('Review not written, drafts kept: ' .. err)
    return
  end

  ok, err = git(dir, { 'update-ref', ref(dir, n), snap })
  if ok then
    ok, err = pcall(require('review').clear)
  end
  if not ok then
    fail(('Review written to %s, but not closed: %s'):format(path, err))
    return
  end
  for _, leaf in ipairs { 'pending/base', 'pending/snapshot' } do
    git(dir, { 'update-ref', '-d', ref(dir, leaf) })
  end

  local tab = vim.api.nvim_get_current_tabpage()
  local last = #vim.api.nvim_list_tabpages() == 1
  if not last then
    vim.cmd.tabclose()
  end
  vim.cmd.tabedit(vim.fn.fnameescape(path))
  if last then
    vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(tab))
  end
  vim.api.nvim_win_set_cursor(0, { 8, 0 })
end

local function newest_review_file()
  local best, best_time = nil, 0
  for _, t in ipairs(targets()) do
    local root = t.top .. '/docs/work-items'
    for slug in vim.fs.dir(root) do
      for file in vim.fs.dir(root .. '/' .. slug) do
        local path = root .. '/' .. slug .. '/' .. file
        local st = path:match(review_file) and vim.uv.fs_stat(path)
        local time = st and st.mtime.sec + st.mtime.nsec / 1e9
        if time and time > best_time then
          best, best_time = path, time
        end
      end
    end
  end
  return best
end

local function parse(lines)
  local repo, list, current, fence, after_heading = '.', {}, nil, nil, false
  for i, line in ipairs(lines) do
    local heading_before = after_heading
    after_heading = false
    if fence then
      if line == fence then
        fence = nil
      else
        table.insert(current.quote, line)
      end
    elseif heading_before and current.place:match ':%d' and line:match '^```' then
      -- only the quote is a block: backticks in comment text may be unbalanced
      fence, current.quote = line:match '^`+', {}
    elseif line:match '^## C%d+ · .' then
      local id, rest = line:match '^## (C%d+) · (.+)$'
      local cut = rest:find(' · ', 1, true)
      current = { id = id, place = cut and rest:sub(1, cut - 1) or rest, lnum = i }
      table.insert(list, current)
      after_heading = true
    elseif current then
      local status, reply = line:match '^%*%*Reply %((%a+)%):%*%*%s*(.*)'
      if status then
        current.status, current.reply = status, reply
      elseif line:match '%S' and not line:match '^```' then
        current.text = current.text or line
      end
    else
      repo = line:match '^%- %*%*Repo:%*%* (.-)%s*$' or repo
    end
  end
  return repo, list
end

-- where `block` starts in `lines`, the match nearest to `lnum`
local function find_near(lines, block, lnum)
  local best
  for i = 1, #lines - #block + 1 do
    if (not best or math.abs(i - lnum) < math.abs(best - lnum)) and vim.deep_equal(vim.list_slice(lines, i, i + #block - 1), block) then
      best = i
    end
  end
  return best
end

local function locate(root, c)
  local place, old = c.place:gsub(' %(old%)$', '')
  local path, lnum = place:match '^(.-):(%d+)%-?%d*$'
  path, lnum = root .. (path or place), tonumber(lnum) or 1
  if c.place == 'general' or vim.fn.filereadable(path) == 0 then
    return nil
  end
  if old == 0 and c.quote and #c.quote > 0 then
    local lines = vim.fn.readfile(path)
    lnum = find_near(lines, c.quote, lnum) or find_near(lines, { c.quote[1] }, lnum) or lnum
  end
  return path, lnum
end

local function replies()
  local file = vim.api.nvim_buf_get_name(0)
  if not is_review_file(file) then
    file = newest_review_file()
  end
  if not file then
    notify 'No user review file'
    return
  end
  local repo, comments = parse(vim.fn.readfile(file))
  local top = file:match '^(.-)/docs/work%-items/' or vim.fs.dirname(file)
  local root = top .. '/' .. (repo ~= '.' and repo .. '/' or '')
  local items = {}
  for _, c in ipairs(comments) do
    -- a hand-written comment that is only a code block reads as a quote
    local body = c.text or (c.quote and c.quote[1])
    if body then
      local path, lnum = locate(root, c)
      table.insert(items, {
        filename = path or file,
        lnum = path and lnum or c.lnum,
        text = ('%s %s: %s'):format(c.id, c.status or 'open', c.reply or body),
      })
    end
  end
  vim.fn.setqflist({}, ' ', { title = vim.fs.basename(file), items = items })
  vim.cmd.copen()
end

local map = vim.keymap.set

map('n', '<leader>rr', review, { desc = 'Review changes' })
map('n', '<leader>rs', submit, { desc = 'Submit review' })
map('n', '<leader>rl', replies, { desc = 'Review replies' })

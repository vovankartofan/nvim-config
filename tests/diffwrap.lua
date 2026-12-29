-- Checks lua/plugins/diffwrap.lua: an `nvim --embed` child with a UI, on the config this file sits in, gets real input,
-- and the two panes of each side-by-side diff must stay on the same screen rows. Run: nvim -l tests/diffwrap.lua (2-3 min)
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
local appname = root:sub(#(vim.env.HOME .. '/.config/') + 1)
local tmp = vim.fn.tempname()
local repo, data = tmp .. '/repo', tmp .. '/data/' .. appname
for _, d in ipairs { repo, data, tmp .. '/state' } do
  vim.fn.mkdir(d, 'p')
end
for _, d in ipairs { 'site', 'mason' } do -- reuse the main checkout's plugins, nothing is downloaded
  vim.uv.fs_symlink(vim.env.HOME .. '/.local/share/nvim/' .. d, data .. '/' .. d)
end

local function text(tag, n)
  local t = {}
  for i = 1, n do
    t[i] = tag .. i
  end
  return table.concat(t, ' ')
end
local old = {}
for i = 1, 100 do
  old[i] = 'line ' .. i
end
old[5] = 'changed ' .. text('o', 60)
old[20] = 'short'
for i = 45, 50 do
  old[i] = 'deleted ' .. i .. ' ' .. (i % 2 == 0 and text('d', 40) or '')
end
old[60] = 'was long ' .. text('w', 90)
old[70] = 'same long ' .. text('s', 70)
old[99] = 'tail ' .. text('t', 50)
local new = vim.deepcopy(old)
new[5] = 'changed ' .. text('n', 25)
new[20] = 'now long ' .. text('x', 80)
new[60] = 'short now'
new[75] = 'long addition ' .. text('h', 40)
new[100] = 'end ' .. text('e', 50)
for _ = 45, 50 do
  table.remove(new, 45)
end
for i = 1, 5 do
  table.insert(new, 29 + i, 'added ' .. i .. ' ' .. (i % 2 == 1 and text('a', 50) or ''))
end

-- no run of rows taller than a window: that case is a known limit
for _, lines in ipairs { old, new } do
  for i, l in ipairs(lines) do
    lines[i] = l:sub(1, 100)
  end
end

local function git(...)
  local r = vim.system({ 'git', '-C', repo, '-c', 'user.name=test', '-c', 'user.email=test@localhost', ... }):wait()
  assert(r.code == 0, r.stderr)
  return vim.trim(r.stdout)
end
git('init', '-q')
vim.fn.writefile(old, repo .. '/a.txt')
vim.fn.writefile({ 'one', 'two ' .. text('p', 60), 'three' }, repo .. '/b.txt')
git('add', '.')
git('commit', '-qm', 'base')
vim.fn.writefile(new, repo .. '/a.txt')
vim.fn.writefile({ 'one', 'two', 'inserted', 'three' }, repo .. '/b.txt')

local env = vim.fn.environ()
env.TMUX, env.TMUX_PANE, env.NVIM = nil, nil, nil
env.NVIM_APPNAME, env.XDG_DATA_HOME, env.XDG_STATE_HOME = appname, tmp .. '/data', tmp .. '/state'
-- own msgpack-rpc client: Neovim's built-in one cannot take the UI's redraw notifications
local stdin, stdout = vim.uv.new_pipe(), vim.uv.new_pipe()
local envlist = {}
for k, v in pairs(env) do
  envlist[#envlist + 1] = k .. '=' .. v
end
local proc = assert(vim.uv.spawn(vim.v.progpath, { args = { '--embed' }, stdio = { stdin, stdout, nil }, cwd = repo, env = envlist }, function() end))
local unpack, replies, buffered, msgid = vim.mpack.Unpacker(), {}, '', 0
stdout:read_start(function(_, chunk)
  if not chunk then
    return
  end
  buffered = buffered .. chunk
  local pos = 1
  while pos <= #buffered do
    local msg, nextpos = unpack(buffered, pos)
    if msg == nil then
      pos = nextpos
      break
    end
    pos = nextpos
    if msg[1] == 1 then
      replies[msg[2]] = msg
    end
  end
  buffered = buffered:sub(pos)
end)
local function req(method, ...)
  msgid = msgid + 1
  local id = msgid
  stdin:write(vim.mpack.encode { 0, id, method, { ... } })
  assert(
    vim.wait(20000, function()
      return replies[id] ~= nil
    end, 1),
    'no reply to ' .. method
  )
  local r = replies[id]
  replies[id] = nil
  if r[3] ~= vim.NIL then
    error(method .. ': ' .. vim.inspect(r[3]))
  end
  return r[4]
end
local function lua(code, ...)
  return req('nvim_exec_lua', code, { ... })
end
req('nvim_ui_attach', 101, 30, { ext_linegrid = true })
local function settle(ms)
  vim.wait(ms or 60)
  req('nvim_command', 'redraw')
  vim.wait(10)
  req('nvim_command', 'redraw')
end
-- requests are served while init.lua is still running
assert(
  vim.wait(20000, function()
    return lua 'return vim.v.vim_did_enter' == 1
  end, 50),
  'the child did not finish starting'
)
settle(500)

local function errors()
  local out = req('nvim_exec2', 'messages', { output = true }).output
  return (out:find 'E%d+' or out:find 'Error') and out:sub(-2000) or nil
end
assert(not errors(), errors())

-- wait for a diff view: a session, `panes` diff windows with their buffers loaded
local function ready(name, panes)
  local ok = vim.wait(20000, function()
    settle(100)
    return lua(
      [[
      local s = require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage())
      if not s then return false end
      local wins = {}
      for _, side in ipairs { 'original', 'modified' } do
        local w = s[side .. '_win']
        if w and vim.api.nvim_win_is_valid(w) then
          local buf = vim.api.nvim_win_get_buf(w)
          if not vim.api.nvim_buf_is_loaded(buf) or table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) == '' then return false end
          wins[w] = true
        end
      end
      return vim.tbl_count(wins) == ...
    ]],
      panes or 2
    )
  end, 1)
  assert(ok, name .. ': the diff view did not open')
  settle(700)
end

lua [[
  _G.check = function()
    local lifecycle = require 'codediff.ui.lifecycle'
    local s = lifecycle.get_session(vim.api.nvim_get_current_tabpage())
    local a, b = s.original_win, s.modified_win
    local ours = vim.api.nvim_get_namespaces().diffwrap
    local function index(win) -- line number at each row of the unwrapped grid
      local buf = vim.api.nvim_win_get_buf(win)
      local extra = {}
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true, type = 'virt_lines' })) do
        local d = m[4]
        if d.virt_lines and d.ns_id ~= ours then
          local at = d.virt_lines_above and m[2] or m[2] + 1
          extra[at] = (extra[at] or 0) + #d.virt_lines
        end
      end
      local grid, k = {}, 0
      vim.api.nvim_win_call(win, function()
        local l, count = 1, vim.api.nvim_buf_line_count(buf)
        while l <= count do
          local fold_end = vim.fn.foldclosedend(l)
          if fold_end > 0 then
            k = k + 1
            grid[k] = l
            l = fold_end + 1
          else
            k = k + (extra[l - 1] or 0) + 1
            grid[k] = l
            l = l + 1
          end
        end
      end)
      return grid
    end
    local ga, gb = index(a), index(b)
    local bad, seen = {}, 0
    for k, la in pairs(ga) do
      local lb = gb[k]
      if lb then
        local ra, rb = vim.fn.screenpos(a, la, 1).row, vim.fn.screenpos(b, lb, 1).row
        if ra ~= 0 or rb ~= 0 then
          seen = seen + 1
          if ra ~= rb then bad[#bad + 1] = ('%d:%d@%d/%d'):format(la, lb, ra, rb) end
        end
      end
    end
    local function v(w)
      local x = vim.api.nvim_win_call(w, vim.fn.winsaveview)
      return ('t%d f%d s%d l%d'):format(x.topline, x.topfill, x.skipcol, x.lnum)
    end
    return { bad = #bad > 0 and table.concat(bad, ' ', 1, math.min(#bad, 4)) or nil, seen = seen, a = v(a), b = v(b),
      off = { require('plugins.diffwrap').offset(a), require('plugins.diffwrap').offset(b) }, wrap = { vim.wo[a].wrap, vim.wo[b].wrap } }
  end
]]

local results, order = {}, {}
local function record(name, bad)
  if not results[name] then
    results[name] = { steps = 0, fail = 0 }
    order[#order + 1] = name
  end
  local t = results[name]
  t.steps = t.steps + 1
  if bad then
    t.fail = t.fail + 1
    t.first = t.first or ('step %d: %s'):format(t.steps, bad)
  end
end

local function check(name)
  local r = lua 'return check()'
  local bad = r.bad or r.off[1] ~= r.off[2] or not (r.wrap[1] and r.wrap[2]) or r.seen == 0
  record(
    name,
    bad
        and ('%s | a[%s] b[%s] off %s wrap %s seen %d'):format(
          r.bad or '-',
          r.a,
          r.b,
          vim.inspect(r.off, { newline = '', indent = '' }),
          vim.inspect(r.wrap, { newline = '', indent = '' }),
          r.seen
        )
      or nil
  )
  return r
end

local function expect(name, got, want)
  record(
    name,
    not vim.deep_equal(got, want)
        and ('got %s, want %s'):format(vim.inspect(got, { newline = '', indent = '' }), vim.inspect(want, { newline = '', indent = '' }))
      or nil
  )
end
local function keys(name, k, times)
  for _ = 1, times or 1 do
    req('nvim_input', k)
    settle(25)
    check(name)
  end
end
local function focus(side)
  lua(
    [[local s = require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage())
    vim.api.nvim_set_current_win(s[... .. '_win'])]],
    side
  )
  settle()
end

local function main()
  req('nvim_command', 'edit a.txt')
  req('nvim_command', 'CodeDiff file HEAD')
  ready 'initial open'
  check 'initial open'

  for _, side in ipairs { 'modified', 'original' } do
    focus(side)
    check(side .. ' focus')
    keys(side .. ' gg', 'gg')
    keys(side .. ' C-e', '<C-e>', 130)
    keys(side .. ' C-y', '<C-y>', 130)
    keys(side .. ' G', 'G')
    keys(side .. ' gg after G', 'gg')
    keys(side .. ' C-d', '<C-d>', 14)
    keys(side .. ' C-u', '<C-u>', 14)
    keys(side .. ' j', 'j', 110)
    keys(side .. ' k', 'k', 110)
    keys(side .. ' zt/zz/zb', '20Gzt')
    keys(side .. ' zt/zz/zb', '60Gzz')
    keys(side .. ' zt/zz/zb', '35Gzb')
  end

  local function wheel(name, side, dir, n)
    local col = side == 'original' and 10 or 75
    for _ = 1, n do
      req('nvim_input_mouse', 'wheel', dir, '', 0, 10, col)
      settle(30)
      check(name)
    end
  end
  for _, focused in ipairs { 'modified', 'original' } do
    focus(focused)
    keys('wheel reset', 'gg')
    for _, over in ipairs { 'modified', 'original' } do
      local name = 'wheel over ' .. over .. (over == focused and ' (focused)' or ' (unfocused)')
      wheel(name, over, 'down', 50)
      wheel(name, over, 'up', 50)
    end
  end

  focus 'modified'
  keys('top inside wrapped line', '20Gzt')
  keys('top inside wrapped line', '<C-e>', 2)
  for _, side in ipairs { 'original', 'modified', 'original', 'modified' } do
    focus(side) -- pane switch must not reset the partial top line
    check 'pane switch at partial top'
  end

  for _, size in ipairs { { 80, 30 }, { 140, 20 }, { 101, 30 } } do
    req('nvim_ui_try_resize', size[1], size[2])
    settle(200)
    check 'resize'
    keys('after resize C-e', '<C-e>', 15)
    keys('after resize C-y', '<C-y>', 15)
  end

  -- file switch in the multi-file view
  lua 'vim.cmd.tabclose()'
  req('nvim_command', 'CodeDiff')
  ready 'explorer open'
  for _, f in ipairs { ']f', ']f', ']f' } do
    focus 'modified'
    req('nvim_input', f)
    ready 'file switch'
    check 'file switch'
    keys('after switch', 'gg')
    keys('after switch', '<C-e>', 25)
  end

  -- review.nvim comment boxes on a commit-to-commit diff
  lua 'vim.cmd.tabclose()'
  git('add', '.')
  git('commit', '-qm', 'new')
  lua([[require('review').open_commits(...)]], git('rev-parse', 'HEAD~1'), git('rev-parse', 'HEAD'))
  ready 'review open'

  for _ = 1, 3 do
    local ft = lua 'return vim.bo.filetype'
    if ft == 'text' then
      break
    end
    req('nvim_input', '<C-w>l')
    settle()
  end
  req('nvim_input', ']f')
  settle(300)
  req('nvim_input', '[f')
  settle(700)
  focus 'modified'
  keys('review open', '20G')
  for _, l in ipairs { '20Gi', '70Gi' } do
    req('nvim_input', l)
    settle(200)
    req('nvim_input', 'a long review comment ' .. text('c', 5))
    settle(100)
    req('nvim_input', '<C-s>')
    settle(500)
    check 'comment added'
  end
  expect('comment marks', lua [[return #vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_get_namespaces().review, 0, -1, {})]] > 0, true)
  focus 'modified'
  keys('comments gg', 'gg')
  keys('comments C-e', '<C-e>', 130)
  keys('comments C-y', '<C-y>', 130)
  req('nvim_ui_try_resize', 90, 30) -- much narrower and the added block outgrows the window (known limit)
  settle(300)
  keys('comments resized C-e', '<C-e>', 60)

  -- comment edit and delete (still in the review diff)
  req('nvim_ui_try_resize', 101, 30)
  settle(300)
  local function review_rows()
    return lua [[local rows = 0
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_get_namespaces().review, 0, -1, { details = true })) do
      rows = rows + #(m[4].virt_lines or {})
    end
    return rows]]
  end
  focus 'modified'
  local rows_before = review_rows()
  req('nvim_input', '20Ge')
  settle(300)
  req('nvim_input', '<C-o>G<End><CR>second line<CR>third line')
  req('nvim_input', '<C-s>')
  settle(700)
  expect('comment edit grows box', review_rows(), rows_before + 2)
  check 'comment edited'
  keys('after edit C-e', '<C-e>', 10)
  lua [[_G.ui_select, vim.ui.select = vim.ui.select, function(items, _, done) done(items[1]) end]]
  req('nvim_input', '20Gd')
  settle(700)
  lua [[vim.ui.select = _G.ui_select]]
  expect('comment deleted', review_rows() < rows_before, true)
  check 'comment deleted'
  keys('after delete C-e', '<C-e>', 10)

  -- the other views
  local function marks()
    return lua [[local n = 0
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      n = n + #vim.api.nvim_buf_get_extmarks(buf, vim.api.nvim_get_namespaces().diffwrap, 0, -1, {})
    end
    return n]]
  end
  local function diff_wins()
    return lua [[local s = require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage())
    local out, seen = {}, {}
    for _, side in ipairs { 'original', 'modified', 'result' } do
      local w = s[side .. '_win']
      if w and vim.api.nvim_win_is_valid(w) and not seen[w] then
        seen[w] = true
        out[#out + 1] = { wrap = vim.wo[w].wrap, name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w)) }
      end
    end
    return out]]
  end
  local function focus_diff()
    lua [[local s = require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage())
    local w = s.modified_win
    if not (w and vim.api.nvim_win_is_valid(w)) then w = s.original_win end
    vim.api.nvim_set_current_win(w)]]
    settle()
  end
  local function close_views()
    lua 'vim.cmd("tabnew") vim.cmd("silent! tabonly!") vim.cmd("silent! %bwipeout!")'
    settle(300)
  end
  local function next_file()
    focus_diff()
    req('nvim_input', ']f')
    settle(1200)
  end

  -- walks the file list: an added and a deleted file get one wrapped pane, a.txt stays aligned
  local function one_and_two_pane(label, added)
    local found = {}
    for _ = 1, 4 do
      next_file()
      local wins = diff_wins()
      local one = #wins == 1 and (wins[1].name:find(added, 1, true) and added or wins[1].name:match 'b%.txt')
      if one then
        found[one] = true
        expect(label .. ' ' .. one .. ' wraps', wins[1].wrap, true)
        expect(label .. ' ' .. one .. ' no padding', marks(), 0)
      elseif #wins == 2 and wins[2].name:match 'a%.txt' then
        found.a = true
        check(label .. ' back on a.txt')
        keys(label .. ' back on a.txt', '<C-e>', 10)
      end
    end
    expect(label .. ' files seen', found, { a = true, ['b.txt'] = true, [added] = true })
  end

  close_views()
  local changed = vim.deepcopy(new)
  changed[5] = ('changed again ' .. text('q', 20)):sub(1, 90)
  changed[75] = 'edited'
  vim.fn.writefile(changed, repo .. '/a.txt')
  vim.fn.writefile({ 'brand new ' .. text('n', 30), 'two' }, repo .. '/new.txt')
  vim.uv.fs_unlink(repo .. '/b.txt')
  req('nvim_command', 'CodeDiff')
  ready 'added/deleted explorer'
  one_and_two_pane('working tree', 'new.txt')

  -- layout toggle
  for _ = 1, 3 do
    if (diff_wins()[2] or { name = '' }).name:match 'a%.txt' then
      break
    end
    next_file()
  end
  focus 'modified'
  req('nvim_input', 't')
  ready('inline', 1)
  expect('inline nowrap', diff_wins()[1].wrap, false)
  expect('inline no padding', marks(), 0)
  focus_diff()
  req('nvim_input', 't')
  ready 'side-by-side again'
  check 'side-by-side again'
  keys('side-by-side again', '<C-e>', 10)

  -- visual mode and a click in the unfocused pane
  focus 'modified'
  keys('visual', 'gg')
  keys('visual', 'V')
  keys('visual', 'j', 30)
  keys('visual', '<Esc>')
  for _, col in ipairs { 55, 95 } do
    for _, action in ipairs { 'press', 'release' } do
      req('nvim_input_mouse', 'left', action, '', 0, 8, col)
      settle(100)
    end
    check 'click'
  end

  -- tab away and back
  focus 'modified'
  keys('tabs', '20Gzt')
  req('nvim_command', 'tabnew')
  settle(500)
  expect('other tab no padding', marks(), 0)
  req('nvim_input', 'gT')
  settle(700)
  check 'tab back'
  keys('tab back', '<C-e>', 10)

  -- close
  focus 'modified'
  req('nvim_input', 'q')
  settle(700)
  req('nvim_command', 'edit a.txt')
  settle(300)
  expect('after q options', lua 'return { vim.wo.scrolloff, vim.wo.smoothscroll, vim.wo.wrap, vim.wo.linebreak }', { 10, false, true, false })
  expect('after q no padding', marks(), 0)

  -- history
  close_views()
  git('add', '-A')
  git('commit', '-qm', 'worktree')
  req('nvim_command', 'CodeDiff history a.txt')
  local opened = vim.wait(5000, function()
    settle(100)
    return lua [[local s = require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage())
    return s ~= nil and s.original_win ~= s.modified_win and s.modified_bufnr ~= nil and vim.api.nvim_buf_is_valid(s.modified_bufnr)
      and vim.api.nvim_buf_line_count(s.modified_bufnr) > 1]]
  end, 1)
  if not opened then
    req('nvim_input', '<CR>')
  end
  ready 'history'
  focus 'modified'
  check 'history'
  keys('history', '<C-e>', 20)

  -- merge conflict next to a normal changed file
  close_views()
  vim.fn.writefile({ 'base ' .. text('c', 40), 'x' }, repo .. '/c.txt')
  git('add', '-A')
  git('commit', '-qm', 'c')
  git('checkout', '-qb', 'other')
  vim.fn.writefile({ 'theirs ' .. text('c', 40), 'x' }, repo .. '/c.txt')
  git('commit', '-qam', 'theirs')
  git('checkout', '-q', '-')
  vim.fn.writefile({ 'ours ' .. text('c', 40), 'x' }, repo .. '/c.txt')
  git('commit', '-qam', 'ours')
  vim.system({ 'git', '-C', repo, '-c', 'user.name=test', '-c', 'user.email=test@localhost', 'merge', 'other' }):wait()
  vim.fn.writefile(new, repo .. '/a.txt')
  req('nvim_command', 'CodeDiff')
  ready 'conflict explorer'
  local conflict_seen, normal_seen = false, false
  for _ = 1, 4 do
    local wins = diff_wins()
    if #wins == 3 then
      conflict_seen = true
      expect('conflict nowrap', { wins[1].wrap, wins[2].wrap, wins[3].wrap }, { false, false, false })
      expect('conflict no padding', marks(), 0)
    elseif #wins == 2 and wins[2].name:match 'a%.txt' then
      normal_seen = true
      check 'normal after conflict'
      keys('normal after conflict', '<C-e>', 10)
    end
    if conflict_seen and normal_seen then
      break
    end
    next_file()
  end
  expect('conflict and normal seen', { conflict_seen, normal_seen }, { true, true })
  git('merge', '--abort')

  -- review.nvim view with an added and a deleted file in the range
  close_views()
  git('add', '-A')
  git('commit', '-qm', 'before range')
  vim.fn.writefile(changed, repo .. '/a.txt')
  vim.fn.writefile({ 'one', ('two ' .. text('p', 60)):sub(1, 90) }, repo .. '/b.txt')
  git('add', '-A')
  git('commit', '-qm', 'range base')
  vim.fn.writefile(new, repo .. '/a.txt')
  vim.fn.writefile({ ('brand new again ' .. text('n', 30)):sub(1, 80) }, repo .. '/zz.txt')
  vim.uv.fs_unlink(repo .. '/b.txt')
  git('add', '-A')
  git('commit', '-qm', 'range')
  lua([[require('review').open_commits(...)]], git('rev-parse', 'HEAD~1'), git('rev-parse', 'HEAD'))
  ready 'review range'
  one_and_two_pane('review range', 'zz.txt')

  -- compact mode (folds)
  close_views()
  vim.fn.writefile(changed, repo .. '/a.txt')
  req('nvim_command', 'edit! a.txt')
  req('nvim_command', 'CodeDiff file HEAD')
  ready 'compact'
  focus 'modified'
  local function folded()
    return lua [[local n = 0
    for l = 1, vim.api.nvim_buf_line_count(0) do
      if vim.fn.foldclosed(l) == l then n = n + 1 end
    end
    return n]]
  end
  local function first_fold()
    return lua [[for l = 1, vim.api.nvim_buf_line_count(0) do
    if vim.fn.foldclosed(l) == l then return l end
  end]]
  end
  req('nvim_input', 'gggc')
  settle(700)
  expect('compact folds', folded() > 0, true)
  check 'compact on'
  keys('compact C-e', '<C-e>', 30)
  keys('compact C-y', '<C-y>', 30)
  local fold = first_fold()
  req('nvim_input', fold .. 'Gzo')
  settle(700)
  check 'fold opened'
  keys('fold opened', '<C-e>', 10)
  req('nvim_input', fold .. 'Gzc')
  settle(700)
  check 'fold closed'
  req('nvim_input', 'gc')
  settle(700)
  expect('compact off', folded(), 0)
  check 'compact off'
  keys('compact off', '<C-e>', 30)

  -- compact across a file switch
  close_views()
  vim.fn.writefile({ 'one', 'two' }, repo .. '/c.txt')
  req('nvim_command', 'CodeDiff')
  ready 'compact explorer'
  for _ = 1, 2 do
    if (diff_wins()[2] or { name = '' }).name:match 'a%.txt' then
      break
    end
    next_file()
  end
  focus 'modified'
  req('nvim_input', 'gggc')
  settle(700)
  next_file()
  next_file()
  check 'compact after switch'
  keys('compact after switch', '<C-e>', 20)

  -- editing the working-tree pane
  close_views()
  req('nvim_command', 'edit! a.txt')
  req('nvim_command', 'CodeDiff file HEAD')
  ready 'editing'
  focus 'modified'
  local function cursor()
    return lua [[return { vim.api.nvim_win_get_cursor(0)[1], vim.api.nvim_get_current_line():match 'TYPED$' ~= nil }]]
  end
  local function edit(name, input)
    req('nvim_input', input)
    settle(1000)
    check(name)
  end
  edit('append', '20GA ' .. ('z '):rep(75) .. 'TYPED<Esc>')
  expect('append cursor', cursor(), { 20, true })
  edit('open line', 'o' .. ('y '):rep(75) .. 'TYPED<Esc>')
  expect('open line cursor', cursor(), { 21, true })
  edit('delete line', 'dd')
  local count = lua 'return vim.api.nvim_buf_line_count(0)'
  edit('append at end', 'Go' .. ('e '):rep(75) .. 'TYPED<Esc>')
  expect('append at end cursor', cursor(), { count + 1, true })
  keys('after editing', 'gg')
  keys('after editing', '<C-e>', 20)
  req('nvim_command', 'edit!')

  -- gm aligns a moved block; our sync must leave it alone
  close_views()
  lua [[require('codediff').setup { diff = { compute_moves = true } }]]
  local moved = {}
  for i = 1, 100 do
    moved[i] = ('local value_%d = compute_something(%d)'):format(i, i)
  end
  moved[32] = 'local long = ' .. ('word '):rep(18)
  moved[27], moved[58] = 'local above = ' .. ('word '):rep(18), 'local below = ' .. ('word '):rep(18)
  vim.fn.writefile(moved, repo .. '/m.txt')
  git('add', '-A')
  git('commit', '-qm', 'moved base')
  local block = {}
  for _ = 1, 6 do
    block[#block + 1] = table.remove(moved, 30)
  end
  for i, l in ipairs(block) do
    table.insert(moved, 59 + i, l)
  end
  vim.fn.writefile(moved, repo .. '/m.txt')
  req('nvim_command', 'edit! m.txt')
  req('nvim_command', 'CodeDiff file HEAD')
  ready 'gm'
  focus 'modified'
  local function block_rows()
    return lua [[local s = require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage())
    local move = s.stored_diff_result.moves[1]
    return { vim.fn.screenpos(s.original_win, move.original.start_line, 1).row, vim.fn.screenpos(s.modified_win, move.modified.start_line, 1).row }]]
  end
  expect('gm has a move', lua [[return #require('codediff.ui.lifecycle').get_session(vim.api.nvim_get_current_tabpage()).stored_diff_result.moves > 0]], true)
  req('nvim_input', '60Ggm')
  settle(500)
  local aligned = block_rows()
  expect('gm aligns', { aligned[1] == aligned[2], aligned[1] > 0 }, { true, true })
  settle(700)
  expect('gm stays', block_rows(), aligned)
  req('nvim_input', 'gg')
  settle(700)
  check 'after gm'
  keys('after gm', '<C-e>', 20)

  -- a block taller than the window at the end of a file: the pane that holds it must reach the last line
  close_views()
  local short, long = {}, {}
  for i = 1, 115 do
    long[i] = i % 10 == 0 and ('long ' .. text('l', 40)):sub(1, 100) or ('line ' .. i)
    short[i] = i <= 20 and long[i] or nil
  end
  vim.fn.writefile(short, repo .. '/appended.txt')
  vim.fn.writefile(long, repo .. '/removed.txt')
  git('add', '-A')
  git('commit', '-qm', 'tails')
  vim.fn.writefile(long, repo .. '/appended.txt')
  vim.fn.writefile(short, repo .. '/removed.txt')
  req('nvim_command', 'CodeDiff')
  ready 'tail explorer'
  local function at_end()
    return lua [[local last = vim.fn.line '$'
      return { vim.fn.line '.' == last, vim.fn.line 'w$' == last }]]
  end
  for i, case in ipairs { { 'appended', 'modified' }, { 'removed', 'original' } } do
    if i > 1 then
      next_file()
    end
    local file, side = case[1], case[2]
    expect(file .. ' shown', diff_wins()[2].name:find(file, 1, true) ~= nil, true)
    focus(side)
    req('nvim_input', 'G')
    settle(500)
    expect(file .. ' G reaches the end', at_end(), { true, true })
    req('nvim_input', 'gg')
    settle(300)
    for _ = 1, lua 'return vim.api.nvim_win_text_height(0, {}).all' do
      req('nvim_input', '<C-e>')
      settle(25)
    end
    settle(300)
    expect(file .. ' C-e reaches the end', at_end()[2], true)
  end

  -- files browsed in the diff keep the user's options afterwards
  req('nvim_input', 'q')
  settle(700)
  for _, file in ipairs { 'appended.txt', 'removed.txt' } do
    req('nvim_command', 'edit ' .. file)
    settle(300)
    expect('options after ' .. file, lua 'return { vim.wo.scrolloff, vim.wo.smoothscroll }', { 10, false })
  end

  close_views()
  local big = {}
  for i = 1, 5000 do
    big[i] = i % 10 == 0 and text('b', 60):sub(1, 100) or ('line ' .. i)
  end
  vim.fn.writefile(big, repo .. '/big.txt')
  git('add', '.')
  git('commit', '-qm', 'big')
  big[2500] = 'changed'
  vim.fn.writefile(big, repo .. '/big.txt')
  req('nvim_command', 'edit big.txt')
  req('nvim_command', 'CodeDiff file HEAD')
  ready '5000 lines'
  focus 'modified'
  keys('5000 lines', 'G')
  keys('5000 lines', '<C-y>', 5)
end

local ok, err = xpcall(main, debug.traceback)
local messages = select(2, pcall(errors))

local failed = not ok
for _, n in ipairs(order) do
  local t = results[n]
  failed = failed or t.fail > 0
  io.write(('%-34s %s %3d steps%s\n'):format(n, t.fail == 0 and 'ok  ' or 'FAIL', t.steps, t.fail == 0 and '' or ('  ' .. t.fail .. ' bad, ' .. t.first)))
end
if not ok then
  io.write('aborted: ' .. err .. '\n')
end
if messages then
  failed = true
  io.write('messages: ' .. messages .. '\n')
end
proc:kill 'sigterm'
vim.fn.delete(tmp, 'rf')
os.exit(failed and 1 or 0)

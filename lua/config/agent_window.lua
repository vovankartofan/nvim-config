local M = {}

local S = { buf = nil, job = nil, win = nil, prev = nil, last_float = nil, return_tab = nil, stopping = false, diffs = {} }
M.state = S

local function buf_valid()
  return S.buf ~= nil and vim.api.nvim_buf_is_valid(S.buf)
end

local function win_valid()
  return S.win ~= nil and vim.api.nvim_win_is_valid(S.win)
end

local function is_view(win)
  return vim.w[win].agent_window == true
end

local function is_float(win)
  return vim.api.nvim_win_get_config(win).relative ~= ''
end

local function geometry()
  return {
    relative = 'editor',
    row = 1,
    col = 0,
    width = vim.o.columns,
    height = math.max(1, vim.o.lines - vim.o.cmdheight - 2),
    border = 'none',
    style = 'minimal',
    zindex = 40,
  }
end

local function blocked_by_popup()
  local win = vim.api.nvim_get_current_win()
  if is_float(win) and not is_view(win) then
    vim.notify('Close the popup first', vim.log.levels.WARN)
    return true
  end
  return false
end

local function enter_terminal()
  local function insert()
    if win_valid() and vim.api.nvim_get_current_win() == S.win and vim.api.nvim_get_current_buf() == S.buf then
      vim.cmd.startinsert()
    end
  end
  insert()
  vim.defer_fn(insert, 50)
end

local function open_window()
  if win_valid() and vim.api.nvim_win_get_tabpage(S.win) ~= vim.api.nvim_get_current_tabpage() then
    vim.api.nvim_win_close(S.win, true)
  end
  if win_valid() then
    vim.api.nvim_set_current_win(S.win)
    return
  end
  S.prev = vim.api.nvim_get_current_win()
  S.win = vim.api.nvim_open_win(S.buf, true, geometry())
  vim.w[S.win].agent_window = true
  vim.wo[S.win].winhighlight = 'NormalFloat:Normal'
  vim.cmd.redrawtabline()
end

function M.show()
  if not buf_valid() or blocked_by_popup() then
    return
  end
  S.return_tab = nil
  open_window()
  enter_terminal()
end

function M.hide()
  if win_valid() then
    local focused = vim.api.nvim_get_current_win() == S.win
    vim.api.nvim_win_close(S.win, true)
    if focused and S.prev and vim.api.nvim_win_is_valid(S.prev) then
      vim.api.nvim_set_current_win(S.prev)
    end
  end
  S.win = nil
  vim.cmd.redrawtabline()
end

local function discard(buf)
  if S.buf == buf then
    M.hide()
    S.buf, S.job = nil, nil
  end
  if vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_buf_delete(buf, { force = true })
  end
end

local function start(cmd, env, cfg)
  if blocked_by_popup() then
    return
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'hide'
  S.buf, S.stopping, S.return_tab = buf, false, nil
  open_window()

  local ok, job = pcall(vim.fn.jobstart, require('claudecode.utils').parse_command(cmd), {
    term = true,
    env = env,
    cwd = cfg.cwd,
    on_exit = function(_, code)
      vim.schedule(function()
        local expected = code == 0 or (S.buf == buf and S.stopping)
        discard(buf)
        if not expected then
          vim.notify(('Claude exited with code %d'):format(code), vim.log.levels.WARN)
        end
      end)
    end,
  })
  if not ok or job <= 0 then
    discard(buf)
    vim.notify('Could not start Claude: ' .. (ok and cmd or tostring(job)), vim.log.levels.ERROR)
    return
  end

  S.job = job
  vim.bo[buf].filetype = 'claudecode'
  enter_terminal()
end

local function ignored_args(cmd)
  local base = require('claudecode.terminal').defaults.terminal_cmd
  if not base or base == '' then
    base = 'claude'
  end
  return cmd ~= base and vim.trim(cmd:sub(#base + 1)) or nil
end

M.provider = {
  setup = function() end,
  open = function(cmd, env, cfg)
    if buf_valid() then
      M.show()
    else
      start(cmd, env, cfg)
    end
  end,
  close = function()
    if S.job then
      S.stopping = true
      vim.fn.jobstop(S.job)
    end
  end,
  simple_toggle = function(cmd, env, cfg)
    if not buf_valid() then
      start(cmd, env, cfg)
      return
    end
    local ignored = ignored_args(cmd)
    if ignored then
      M.show()
      vim.notify(('Claude is already running, ignored %s'):format(ignored), vim.log.levels.WARN)
    elseif win_valid() then
      M.hide()
    else
      M.show()
    end
  end,
  focus_toggle = function(cmd, env, cfg)
    if not buf_valid() then
      start(cmd, env, cfg)
    elseif vim.api.nvim_get_current_win() == S.win then
      M.hide()
    else
      M.show()
    end
  end,
  ensure_visible = function() end,
  get_active_bufnr = function()
    return buf_valid() and S.buf or nil
  end,
  is_available = function()
    return true
  end,
}

local function pending_diffs()
  return vim.tbl_filter(function(diff)
    return diff.diff_window ~= nil and vim.api.nvim_win_is_valid(diff.diff_window)
  end, S.diffs)
end

local function bar()
  local parts = { '%#TabLineSel# Claude %#TabLineFill#' }
  local diffs = pending_diffs()
  if #diffs > 0 then
    table.insert(parts, '  Diffs:')
    for i, diff in ipairs(diffs) do
      local name = vim.fs.basename(diff.file_path):gsub('%%', '%%%%')
      table.insert(parts, (" %%#WarningMsg#%%%d@v:lua.require'config.agent_window'.click@[%s]%%X%%#TabLineFill#"):format(i, name))
    end
    table.insert(parts, '%<   Cmd+O opens the first')
  end
  return table.concat(parts)
end

function M.tabline()
  if win_valid() and vim.api.nvim_win_get_tabpage(S.win) == vim.api.nvim_get_current_tabpage() then
    return bar()
  end
  return _G.nvim_bufferline()
end

function M.jump(index)
  local diff = pending_diffs()[index]
  if not diff then
    vim.notify 'No pending diff'
    return
  end
  if blocked_by_popup() then
    return
  end
  if win_valid() then
    S.return_tab = diff.tab_name
  end
  M.hide()
  vim.cmd.stopinsert()
  vim.api.nvim_set_current_win(diff.diff_window)
end

function M.click(index)
  vim.schedule(function()
    M.jump(index)
  end)
end

local function remove_diff(tab_name)
  S.diffs = vim.tbl_filter(function(diff)
    return diff.tab_name ~= tab_name
  end, S.diffs)
end

local function is_listed(tab_name)
  return vim.iter(S.diffs):any(function(diff)
    return diff.tab_name == tab_name
  end)
end

local function editor_window()
  local candidates = vim.api.nvim_tabpage_list_wins(0)
  table.insert(candidates, 1, vim.api.nvim_get_current_win())
  for _, win in ipairs(candidates) do
    local wo = vim.wo[win]
    if not is_float(win) and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == '' and not wo.diff and not wo.winfixbuf then
      return win
    end
  end
  vim.cmd 'botright vsplit'
  vim.wo.winfixbuf = false
  vim.cmd.diffoff()
  return vim.api.nvim_get_current_win()
end

local function move_to_editor()
  if not win_valid() or not buf_valid() then
    return
  end
  local buf = vim.api.nvim_win_get_buf(S.win)
  if buf == S.buf then
    return
  end
  local view = vim.api.nvim_win_call(S.win, vim.fn.winsaveview)
  M.hide()
  vim.api.nvim_set_current_win(editor_window())
  vim.api.nvim_win_set_buf(0, buf)
  vim.fn.winrestview(view)
end

local function return_focus()
  if not win_valid() then
    return
  end
  local last = S.last_float
  local target = last and vim.api.nvim_win_is_valid(last.win) and last.win or S.win
  vim.api.nvim_set_current_win(S.win)
  if target ~= S.win then
    vim.api.nvim_set_current_win(target)
    if last.terminal_mode then
      vim.cmd.startinsert()
    end
  end
end

local group = vim.api.nvim_create_augroup('user.agent_window', { clear = true })

vim.api.nvim_create_autocmd('WinLeave', {
  group = group,
  callback = function()
    local win = vim.api.nvim_get_current_win()
    if win_valid() and is_float(win) then
      S.last_float = { win = win, terminal_mode = vim.api.nvim_get_mode().mode == 't' }
    end
  end,
})

vim.api.nvim_create_autocmd('User', {
  group = group,
  pattern = 'ClaudeCodeDiffOpened',
  callback = function(ev)
    remove_diff(ev.data.tab_name)
    table.insert(S.diffs, ev.data)
    return_focus()
    vim.cmd.redrawtabline()
  end,
})

vim.api.nvim_create_autocmd('User', {
  group = group,
  pattern = 'ClaudeCodeDiffClosed',
  callback = function(ev)
    local tab_name = ev.data.tab_name
    remove_diff(tab_name)
    if vim.v.exiting ~= vim.NIL then
      return
    end
    vim.cmd.redrawtabline()
    vim.schedule(function()
      if S.return_tab == tab_name and not is_listed(tab_name) then
        M.show()
      end
    end)
  end,
})

vim.api.nvim_create_autocmd('VimResized', {
  group = group,
  callback = function()
    if win_valid() then
      vim.api.nvim_win_set_config(S.win, geometry())
    end
  end,
})

vim.api.nvim_create_autocmd('WinEnter', {
  group = group,
  callback = function()
    if not win_valid() then
      return
    end
    local win = vim.api.nvim_get_current_win()
    if win == S.win then
      vim.schedule(enter_terminal)
    elseif not is_float(win) then
      vim.schedule(function()
        if win_valid() and not is_float(vim.api.nvim_get_current_win()) then
          M.hide()
        end
      end)
    end
  end,
})

vim.api.nvim_create_autocmd('BufWinEnter', {
  group = group,
  callback = function(ev)
    if ev.buf ~= S.buf and is_view(vim.api.nvim_get_current_win()) then
      vim.schedule(move_to_editor)
    end
  end,
})

vim.o.tabline = "%!v:lua.require'config.agent_window'.tabline()"

return M

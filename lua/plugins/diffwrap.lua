-- Soft wrap in codediff's side-by-side views (review and git diffs). Neovim's scrollbind does not count wrapped rows,
-- so the panes are padded to equal screen rows with blank virtual lines and scrolled in step here.
-- Relies on internals of codediff (4.*) and review.nvim (1.*).
-- shortcut: a one-sided run taller than the window (topfill cap) misaligns until the next shared line or the end of
-- the file, and past the other pane's last line only the pane holding the run scrolls on;
-- revisit if Neovim lifts the cap or codediff gets its own wrapping
-- shortcut: padding rows are blank; highlight them if changed blocks read badly
-- shortcut: inline and conflict layouts stay nowrap; wrap inline once its deleted lines can wrap

local api = vim.api
local ns = api.nvim_create_namespace 'diffwrap'

local installed = false
local layout = {} -- [win] = { buf, before[t] = screen rows above the text of 0-based line t, rows[t] = its wrapped height }
local touched = {} -- [win] = true while we own its options
local last = {} -- [win] = offset after our last sync
local dressed = {} -- [buf] = true once shown with our options, which Neovim remembers per buffer
local signature_cache = ''

-- nil until a diff has been opened: requiring codediff earlier may download its native library
local function session(tab)
  if installed then
    return require('codediff.ui.lifecycle').get_session(tab or api.nvim_get_current_tabpage())
  end
end

local function valid(win)
  return win ~= nil and api.nvim_win_is_valid(win)
end

local function classify(s)
  if not s or s.layout == 'inline' or s.merge or valid(s.result_win) then
    return
  end
  local a = valid(s.original_win) and s.original_win or nil
  local b = valid(s.modified_win) and s.modified_win or nil
  if a and b and a ~= b then
    return 'split', { a, b }
  end
  local win = a or b
  if win then
    return 'single', { win }
  end
end

local function panes()
  local kind, wins = classify(session())
  if kind == 'split' then
    return wins[1], wins[2]
  end
end

local function height(win, opts)
  return api.nvim_win_text_height(win, opts)
end

local function line_rows(win, t)
  return height(win, { start_row = t, end_row = t, start_vcol = 0 }).all
end

local function view(win)
  return api.nvim_win_call(win, vim.fn.winsaveview)
end

-- how many screen rows are scrolled out above the window
local function offset(win)
  local v = view(win)
  local t = v.topline - 1
  if not layout[win] or not layout[win].before[t] then
    return 0
  end
  local off = layout[win].before[t] - v.topfill
  if v.skipcol > 0 then
    off = off + height(win, { start_row = t, end_row = t, start_vcol = 0, end_vcol = v.skipcol }).all
  end
  return off
end

-- first line whose text ends below screen row `off`
local function line_at(win, off)
  local l = layout[win]
  local lo, hi = 0, #l.before
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if l.before[mid] + l.rows[mid] > off then
      hi = mid
    else
      lo = mid + 1
    end
  end
  return lo
end

local function set_offset(win, off)
  local l = layout[win]
  local buf = api.nvim_win_get_buf(win)
  local t = line_at(win, off)
  local before = l.before[t]
  local wh = api.nvim_win_get_height(win)
  local topfill, skipcol = 0, 0
  if off < before then
    topfill = math.min(before - off, wh - 1)
  else
    local n = math.min(off - before, l.rows[t] - 1)
    if n > 0 then
      -- largest column with n rows before it, measured the way offset() reads it back
      -- (the end_vcol that max_height returns was one row too far on some wrapped lines)
      local lo_col, hi_col = 1, l.rows[t] * api.nvim_win_get_width(win)
      while lo_col < hi_col do
        local mid = math.ceil((lo_col + hi_col) / 2)
        if height(win, { start_row = t, end_row = t, start_vcol = 0, end_vcol = mid }).all <= n then
          lo_col = mid
        else
          hi_col = mid - 1
        end
      end
      skipcol = lo_col
    end
  end

  -- keep the cursor on a line that fits inside the new view, or Neovim scrolls back to it
  local v = view(win)
  local function starting_in(from, to) -- lines lying wholly in [from, to): Neovim scrolls to show all of a cursor line
    local first = line_at(win, from)
    if first <= #l.before and l.before[first] < from then
      first = first + 1
    end
    local n = first
    while n <= #l.before and l.before[n] + l.rows[n] <= to do
      n = n + 1
    end
    if n > first then
      return first + 1, n
    end
  end
  local lo, hi = starting_in(off, off + wh)
  local lnum, col = math.max(lo or t + 1, math.min(v.lnum, hi or t + 1)), 0
  if lnum == v.lnum then
    col = v.col
  end
  if lnum - 1 == t and skipcol > 0 then -- one line fills the window: the cursor must be past skipcol
    local line = api.nvim_buf_get_lines(buf, t, t + 1, false)[1]
    col = math.max(0, math.min(#line - 1, skipcol + api.nvim_win_get_width(win)))
  end
  api.nvim_win_call(win, function()
    vim.fn.winrestview { topline = t + 1, topfill = topfill, skipcol = skipcol, lnum = lnum, col = col, leftcol = 0, coladd = 0 }
  end)
end

-- the cached grids still describe what the two windows show
local function ready(a, b)
  for _, w in ipairs { a, b } do
    if not layout[w] or layout[w].buf ~= api.nvim_win_get_buf(w) then
      return false
    end
  end
  return true
end

-- codediff's gm holds the panes at different offsets for as long as this group exists
local function aligning()
  return (pcall(api.nvim_get_autocmds, { group = 'codediff_move_align_' .. api.nvim_get_current_tabpage() }))
end

local function sync(src)
  local a, b = panes()
  if not a or not ready(a, b) then
    return
  end
  local dst = src == a and b or a
  local off = offset(src)
  -- rows below the last line cannot be scrolled to, so stop both panes where the shorter one stops
  local max = math.huge
  for _, w in ipairs { a, b } do
    local n = #layout[w].before
    max = math.min(max, layout[w].before[n] + layout[w].rows[n] - 1)
  end
  -- the pane being scrolled may go on until its own last row shows, or the end of a tall last block is unreachable
  local n = #layout[src].before
  local stop = math.max(max, layout[src].before[n] + layout[src].rows[n] - api.nvim_win_get_height(src))
  -- never move the cursor of someone typing at the end of the file
  if off > stop and not vim.fn.mode():find '^i' then
    off = stop
    set_offset(src, off)
  end
  local to = math.min(off, max)
  if offset(dst) ~= to then
    set_offset(dst, to)
  end
  last[src], last[dst] = offset(src), offset(dst)
end

local function on_scroll()
  local a, b = panes()
  if not a or not ready(a, b) or aligning() then
    return
  end
  local order = api.nvim_get_current_win() == b and { b, a } or { a, b }
  for _, w in ipairs(order) do
    if offset(w) ~= last[w] then
      return sync(w)
    end
  end
end

-- unwrapped grid of one pane: every virtual row, buffer line and closed fold, in screen order
local function grid(win)
  local buf = api.nvim_win_get_buf(win)
  local above, below = {}, {}
  for _, m in ipairs(api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true, type = 'virt_lines' })) do
    local d = m[4]
    if d.virt_lines and d.ns_id ~= ns then
      local t = d.virt_lines_above and above or below
      t[m[2]] = (t[m[2]] or 0) + #d.virt_lines
    end
  end
  local items = {}
  api.nvim_win_call(win, function()
    local l, count = 0, api.nvim_buf_line_count(buf)
    while l < count do
      local fold_end = vim.fn.foldclosedend(l + 1) -- Neovim hides the virtual lines of folded lines
      if fold_end > 0 then
        items[#items + 1] = { line = l, last = fold_end - 1, h = 1, fold = true }
        l = fold_end
      else
        for _ = 1, above[l] or 0 do
          items[#items + 1] = { line = l, above = true, virtual = true, h = 1 }
        end
        items[#items + 1] = { line = l, h = line_rows(win, l) }
        for _ = 1, below[l] or 0 do
          items[#items + 1] = { line = l, virtual = true, h = 1 }
        end
        l = l + 1
      end
    end
  end)
  return items, buf
end

local function pad(a, b)
  local ga, abuf = grid(a)
  local gb, bbuf = grid(b)
  local pads = { [abuf] = {}, [bbuf] = {} }
  for k = 1, math.max(#ga, #gb) do
    local x, y = ga[k], gb[k]
    local d = (x and x.h or 0) - (y and y.h or 0)
    local short, buf, g = x, abuf, ga
    if d > 0 then
      short, buf, g = y, bbuf, gb
    end
    local anchor = short or g[#g]
    -- shortcut: nothing can be padded onto a closed fold; only matters when the panes' fold states differ
    if d ~= 0 and not anchor.fold then
      local key = anchor.line * 2 + (anchor.above and 0 or 1)
      pads[buf][key] = (pads[buf][key] or 0) + math.abs(d)
    end
  end
  for buf, list in pairs(pads) do
    for key, n in pairs(list) do
      local lines = {}
      for i = 1, n do
        lines[i] = {}
      end
      api.nvim_buf_set_extmark(buf, ns, math.floor(key / 2), 0, { virt_lines = lines, virt_lines_above = key % 2 == 0, priority = 1 })
    end
  end
  for w, items in pairs { [a] = ga, [b] = gb } do
    local before, rows = {}, {}
    local buf = api.nvim_win_get_buf(w)
    local own, row = pads[buf], 0
    for _, item in ipairs(items) do
      local l = item.line
      if item.virtual then
        row = row + 1
      elseif item.fold then
        for i = l, item.last do
          before[i], rows[i] = row, 1
        end
        row = row + 1
      else
        row = row + (own[l * 2] or 0)
        before[l], rows[l] = row, item.h
        row = row + item.h + (own[l * 2 + 1] or 0)
      end
    end
    layout[w] = { buf = buf, before = before, rows = rows }
  end
end

local function clear_padding()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end
end

local function release(win, nowrap)
  if valid(win) then
    local set = require('codediff.core.compat').set_win_local
    set(win, 'smoothscroll', false)
    set(win, 'linebreak', false)
    set(win, 'scrolloff', -1)
    if nowrap then
      set(win, 'wrap', false)
    end
  end
  touched[win], layout[win] = nil, nil
end

local function signature()
  local s = session()
  if not s then
    return ''
  end
  local kind, wins = classify(s)
  if not kind then
    return s.layout or ''
  end
  local parts = { kind }
  for _, w in ipairs(wins) do
    local buf = api.nvim_win_get_buf(w)
    vim.list_extend(parts, { height(w, {}).all, api.nvim_win_get_width(w), buf, api.nvim_buf_get_changedtick(buf) })
  end
  return table.concat(parts, ' ')
end

local function apply()
  clear_padding()
  local s = session()
  local kind, wins = classify(s)
  if not kind then
    for win in pairs(touched) do
      release(win, s ~= nil)
    end
    signature_cache = signature()
    return
  end

  for win in pairs(touched) do
    if not vim.tbl_contains(wins, win) then
      release(win, false)
    end
  end
  local set = require('codediff.core.compat').set_win_local
  for _, w in ipairs(wins) do
    touched[w] = true
    dressed[api.nvim_win_get_buf(w)] = true
    set(w, 'wrap', true)
    set(w, 'linebreak', true)
    set(w, 'smoothscroll', true)
    if kind == 'split' then
      set(w, 'scrolloff', 0) -- with a margin Neovim moves the view we set whenever no line starts inside it
      set(w, 'scrollbind', false)
    else
      set(w, 'scrolloff', -1)
    end
  end
  if kind == 'split' then
    local a, b = wins[1], wins[2]
    pad(a, b)
    last = {}
    if not aligning() then
      sync(api.nvim_get_current_win() == a and a or b)
    end
  end
  signature_cache = signature()
end

local pending = false
local function schedule_apply()
  if not pending then
    pending = true
    vim.schedule(function()
      pending = false
      apply()
    end)
  end
end

local function install()
  if installed then
    return
  end
  installed = true

  -- every codediff path that forces nowrap goes through here
  local compat = require 'codediff.core.compat'
  local set_win_local = compat.set_win_local
  compat.set_win_local = function(win, name, value)
    if name == 'wrap' and value == false then
      local s = session(api.nvim_win_get_tabpage(win))
      if classify(s) and (win == s.original_win or win == s.modified_win) then
        value = true
      end
    end
    return set_win_local(win, name, value)
  end

  -- native scrollbind is turned on only here
  local render = require 'codediff.ui.view.render'
  local establish = render.establish_scrollbind
  render.establish_scrollbind = function(a, b, ...)
    establish(a, b, ...)
    set_win_local(a, 'scrollbind', false)
    set_win_local(b, 'scrollbind', false)
    schedule_apply()
  end

  -- codediff's and review.nvim's redraws change the rows to pad
  for mod, fn in pairs { ['codediff.ui.core'] = 'render_diff', ['review.marks'] = 'refresh' } do
    local m = require(mod)
    local orig = m[fn]
    m[fn] = function(...)
      local r = orig(...)
      schedule_apply()
      return r
    end
  end
end

local group = api.nvim_create_augroup('diffwrap', { clear = true })
local function on(event, callback, pattern)
  api.nvim_create_autocmd(event, { group = group, pattern = pattern, callback = callback })
end

on('User', function()
  install()
  schedule_apply()
end, 'CodeDiffOpen')
on('User', schedule_apply, { 'CodeDiffFileSelect', 'CodeDiffVirtualFileLoaded', 'CodeDiffClose' })
on({ 'WinResized', 'VimResized', 'TabEnter' }, schedule_apply)
on('WinScrolled', on_scroll)
on('BufWinEnter', function(ev)
  local win = api.nvim_get_current_win()
  if dressed[ev.buf] and not touched[win] then
    local set = require('codediff.core.compat').set_win_local
    set(win, 'smoothscroll', false)
    set(win, 'linebreak', false)
    set(win, 'scrolloff', -1)
  end
end)
-- not scheduled: nothing may leak into the tab being entered (also covers q and :tabclose)
on('TabLeave', function()
  clear_padding()
  for win in pairs(touched) do
    release(win, false)
  end
  signature_cache = ''
end)
-- folds, gc, t and working-tree edits fire none of the events above
on('SafeState', function()
  if signature() ~= signature_cache then
    schedule_apply()
  end
end)

return { offset = offset }

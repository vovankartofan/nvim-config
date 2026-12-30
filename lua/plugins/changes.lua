-- "change i/N" (and "file j/M" in diffs) on the statusline, and in diffs a text minimap with the changes marked, in a
-- narrow split (the "strip"). A split and not a float, which would hide wrapped text.
-- Relies on internals of codediff (4.*).

local api = vim.api
local ns = api.nvim_create_namespace 'changes'
local WIDTH = 12
local HL = { add = 'ChangesAdd', change = 'ChangesChange', delete = 'ChangesDelete' }
local STEP = 3 -- characters per minimap dot

local installed = false
local strips = {} -- [tab] = { win, buf, key = what its lines were built from }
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

local function conflict(s)
  return s.merge or valid(s.result_win)
end

-- changes of the side shown in `src` (default: the current window), as { first, last, type }, and that window
local function changes(src)
  local win = src or api.nvim_get_current_win()
  local s = session(api.nvim_win_get_tabpage(win))
  local list = {}
  if s then
    if conflict(s) then
      return
    end
    local side = 'modified'
    if s.layout ~= 'inline' and win == s.original_win or not valid(s.modified_win) then
      side = 'original'
    end
    win = s[side .. '_win']
    if not valid(win) then
      return
    end
    -- a whole added or deleted file has no changes to count
    for _, m in ipairs(not s.single_side and (s.stored_diff_result or {}).changes or {}) do
      local first = m[side].start_line
      list[#list + 1] = {
        first = first,
        last = math.max(first, m[side].end_line - 1),
        type = m.original.start_line == m.original.end_line and 'add' or m.modified.start_line == m.modified.end_line and 'delete' or 'change',
      }
    end
  else
    local buf = api.nvim_win_get_buf(win)
    if vim.bo[buf].buftype ~= '' then
      return
    end
    for _, h in ipairs(require('gitsigns').get_hunks(buf) or {}) do
      local first = math.max(1, h.added.start)
      list[#list + 1] = { first = first, last = math.max(first, h.added.start + h.added.count - 1), type = h.type }
    end
  end
  return list, win
end

local function status()
  local out = {}
  local list, win = changes()
  if list and #list > 0 then
    local line, count, i = api.nvim_win_get_cursor(win)[1], api.nvim_buf_line_count(api.nvim_win_get_buf(win)), 0
    for _, c in ipairs(list) do
      if math.min(c.first, count) <= line then
        i = i + 1
      end
    end
    out[1] = ('change %d/%d'):format(i, #list)
  end
  local s = session()
  local panel = s and not conflict(s) and s.panel
  if panel and panel.name == 'explorer' and panel.view then
    local files = require('codediff.ui.explorer.tree').get_all_files(panel.view.tree)
    for j, f in ipairs(files) do
      if f.data.path == panel.view.data.current_file_path and f.data.group == panel.view.data.current_file_group then
        out[#out + 1] = ('file %d/%d'):format(j, #files)
        break
      end
    end
  end
  return table.concat(out, '  ')
end

local function is_strip(win)
  return vim.bo[api.nvim_win_get_buf(win)].filetype == 'changestrip'
end

-- the diff window the minimap describes, or nil when the tab should have none
local function target(tab)
  local s = session(tab)
  if s and not conflict(s) then
    return valid(s.modified_win) and s.modified_win or valid(s.original_win) and s.original_win or nil
  end
end

-- still showing our buffer: `:edit!` and friends get past 'winfixbuf', and that window is then the user's
local function owned(strip)
  return strip ~= nil and valid(strip.win) and api.nvim_win_get_buf(strip.win) == strip.buf
end

-- turns the strip's window into an ordinary one
local function release(win)
  api.nvim_win_call(win, function()
    vim.cmd 'setlocal winfixbuf& winfixwidth& number< relativenumber< cursorline< signcolumn< list< wrap< foldcolumn< statuscolumn< fillchars< winhighlight<'
  end)
end

local function close(tab)
  local strip = strips[tab]
  strips[tab] = nil
  if not (strip and valid(strip.win)) then
    return
  end
  -- `:windo bd` or `:edit!` can put another buffer in it
  if not owned(strip) then
    return release(strip.win)
  end
  local normal = vim.tbl_filter(function(w)
    return api.nvim_win_get_config(w).relative == ''
  end, api.nvim_tabpage_list_wins(api.nvim_win_get_tabpage(strip.win)))
  if #normal > 1 or #api.nvim_list_tabpages() > 1 then
    pcall(api.nvim_win_close, strip.win, true)
  else
    -- nothing else is left (`:bd` of a file both diff panes show): go to the last used buffer, as Neovim would
    release(strip.win)
    local bufs = vim.fn.getbufinfo { buflisted = 1 }
    table.sort(bufs, function(x, y)
      return x.lastused > y.lastused
    end)
    if bufs[1] then
      api.nvim_win_set_buf(strip.win, bufs[1].bufnr)
    else
      api.nvim_win_call(strip.win, vim.cmd.enew)
    end
  end
end

local function open(tab, src)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'changestrip'
  local ok, win = pcall(api.nvim_open_win, buf, false, {
    split = 'right',
    win = src,
    width = WIDTH,
    style = 'minimal',
    focusable = false,
  })
  if not ok then -- no room
    api.nvim_buf_delete(buf, { force = true })
    return
  end
  vim.wo[win].winfixwidth = true
  vim.wo[win].winfixbuf = true
  vim.wo[win].wrap = false
  vim.wo[win].scrollbind = false
  strips[tab] = { win = win, buf = buf }
end

-- the text as braille, one dot per STEP characters: word gaps and indentation show, so it reads as tiny text.
-- `rows` lines are sampled into dot rows 1 and 3 of each character, which leaves a gap between lines.
local function encode(text, rows)
  local out, n = {}, #text
  for top = 0, rows - 1, 2 do
    local cells = { ' ' }
    local pair = {}
    for k = 0, math.min(1, rows - 1 - top) do
      pair[k + 1] = text[math.floor((top + k) * n / rows) + 1]:sub(1, (WIDTH - 1) * 2 * STEP):gsub('\t', '    ')
    end
    for col = 0, WIDTH - 2 do
      local dots = 0
      for k, line in ipairs(pair) do
        for side = 0, 1 do
          if line:find('^%S', (col * 2 + side) * STEP + 1) then
            dots = dots + (k == 1 and { 1, 8 } or { 4, 32 })[side + 1]
          end
        end
      end
      cells[#cells + 1] = dots == 0 and ' ' or vim.fn.nr2char(0x2800 + dots)
    end
    out[#out + 1] = table.concat(cells)
  end
  return out
end

-- backgrounds for changed rows: the sign colour mixed into the normal background
local function shade()
  local bg = api.nvim_get_hl(0, { name = 'Normal', link = false }).bg or 0
  for kind, name in pairs(HL) do
    local fg = api.nvim_get_hl(0, { name = 'GitSigns' .. kind:sub(1, 1):upper() .. kind:sub(2), link = false }).fg or 0x808080
    local mixed = 0
    for _, unit in ipairs { 0x10000, 0x100, 1 } do
      mixed = mixed + math.floor(math.floor(fg / unit) % 256 * 0.4 + math.floor(bg / unit) % 256 * 0.6) * unit
    end
    api.nvim_set_hl(0, name, { bg = mixed })
  end
end

local function render(tab)
  local strip = strips[tab]
  local src = target(tab)
  if not (owned(strip) and src) then
    return
  end
  -- `:windo diffthis` reaches the strip too
  if vim.wo[strip.win].diff then
    api.nvim_win_call(strip.win, function()
      vim.cmd 'diffoff'
    end)
  end
  -- Neovim widens a strip it lands in, winfixwidth or not
  if api.nvim_win_get_width(strip.win) ~= WIDTH then
    api.nvim_win_set_width(strip.win, WIDTH)
  end
  local list = changes(src) or {}
  local buf = strip.buf
  local sbuf = api.nvim_win_get_buf(src)
  local n, h = api.nvim_buf_line_count(sbuf), api.nvim_win_get_height(strip.win)
  local key = ('%d %d %d'):format(sbuf, api.nvim_buf_get_changedtick(sbuf), h)
  if strip.key ~= key then
    local lines = encode(api.nvim_buf_get_lines(sbuf, 0, -1, false), math.min(n, h * 2))
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modified = false -- or `:windo update` fails on it
    strip.key = key
  end

  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  -- one map character is 2 source rows high
  shade()
  local r, max = math.min(n, h * 2), api.nvim_buf_line_count(buf) - 1
  local function row(l)
    return math.min(max, math.floor(math.floor(r / n * (math.min(l, n) - 1)) / 2))
  end
  local function line_hl(from, to, hl, priority)
    for i = row(from), row(to) do
      api.nvim_buf_set_extmark(buf, ns, i, 0, { line_hl_group = hl, priority = priority })
    end
  end
  line_hl(vim.fn.line('w0', src), vim.fn.line('w$', src), 'CursorLine', 10)
  local cursor = api.nvim_win_get_cursor(src)[1]
  line_hl(cursor, cursor, 'Visual', 20)

  local s = session(tab)
  if s and s.single_side then
    list = { { first = 1, last = n, type = s.single_side == 'modified' and 'add' or 'delete' } }
  end
  for _, c in ipairs(list) do
    line_hl(c.first, c.last, HL[c.type] or HL.change, 15)
  end
end

local function signature()
  local tab = api.nvim_get_current_tabpage()
  local src = target(tab)
  local strip = strips[tab]
  local alive = owned(strip)
  local parts = { tab, tostring(alive), api.nvim_get_current_win() }
  if alive then
    vim.list_extend(parts, { api.nvim_win_get_width(strip.win), tostring(vim.wo[strip.win].diff) })
  end
  if src then
    local buf = api.nvim_win_get_buf(src)
    local s = session(tab)
    vim.list_extend(parts, {
      src,
      buf,
      api.nvim_buf_get_changedtick(buf),
      vim.fn.line('w0', src),
      vim.fn.line('w$', src),
      api.nvim_win_get_cursor(src)[1],
      api.nvim_win_get_height(src),
      alive and api.nvim_win_get_height(strip.win) or 0,
      s and s.single_side or '-',
    })
    for _, c in ipairs(changes(src) or {}) do
      vim.list_extend(parts, { c.first, c.last, c.type })
    end
  end
  return table.concat(parts, ' ')
end

local function sync()
  local tab = api.nvim_get_current_tabpage()
  local src = target(tab)
  -- closing a window can land in the strip without WinEnter (neo-tree does)
  if src and is_strip(api.nvim_get_current_win()) then
    api.nvim_set_current_win(src)
  end
  local strip = strips[tab]
  if strip and not (owned(strip) and src) then
    close(tab)
  end
  if src and not strips[tab] then
    require('codediff.ui.layout').arrange(tab) -- wrapped below: opens the strip
  end
  render(tab)
end

local function install()
  if installed then
    return
  end
  installed = true

  -- codediff's arrange gives a foreign split's columns to the wrong windows: take ours out while it runs
  local layout = require 'codediff.ui.layout'
  local arrange = layout.arrange
  layout.arrange = function(tab, opts)
    close(tab)
    arrange(tab, opts)
    local src = target(tab)
    if not src then
      return
    end
    open(tab, src)
    local s = session(tab)
    -- again, to make the panes equal; with one pane a second call would shrink the explorer
    if not s.single_pane and valid(s.original_win) and valid(s.modified_win) and s.original_win ~= s.modified_win then
      arrange(tab, opts)
    end
    render(tab)
  end

  -- cross-file ]c: wrap inside the file when there is no other file to go to
  local navigation = require 'codediff.ui.view.navigation'
  for _, name in ipairs { 'next_file', 'prev_file' } do
    local orig = navigation[name]
    navigation[name] = function(...)
      local tab = api.nvim_get_current_tabpage()
      local lifecycle = require 'codediff.ui.lifecycle'
      local panel = lifecycle.get_panel(tab)
      local view = panel and panel.view
      if view then
        local s = lifecycle.get_session(tab)
        local one_file = panel.name == 'explorer' and #require('codediff.ui.explorer.tree').get_all_files(view.tree) < 2
        -- in the history of one file the "next file" is another commit; only ]c / [c set a landing, so ]f still goes
        if one_file or panel.name == 'history' and view.is_single_file_mode and s.pending_cursor_landing then
          s.pending_cursor_landing = nil
          return false
        end
      end
      return orig(...)
    end
  end
end

local group = api.nvim_create_augroup('changes', { clear = true })
local function on(event, callback, pattern)
  api.nvim_create_autocmd(event, { group = group, pattern = pattern, callback = callback })
end

on('User', install, 'CodeDiffOpen')
on(
  'User',
  vim.schedule_wrap(function()
    vim.cmd 'redrawstatus'
  end),
  { 'GitSignsUpdate', 'CodeDiffFileSelect' }
)

local pending = false
on('SafeState', function()
  if pending or vim.fn.getcmdwintype() ~= '' then
    return
  end
  local now = signature()
  if now ~= signature_cache then
    signature_cache, pending = now, true
    vim.schedule(function()
      pending = false
      sync()
    end)
  end
end)

-- the last two keys, to tell <C-w>w (cycle past the strip) from a move to the right or a click (stay put)
local keys = { '', '' }
vim.on_key(function(key)
  keys = { keys[2], key }
end, ns)

-- focusable = false does not stop <C-w> commands or a click
on('WinEnter', function()
  if not is_strip(api.nvim_get_current_win()) then
    return
  end
  local cycle = keys[1] == vim.keycode '<C-w>' and ({ w = 'w', W = 'W', [vim.keycode '<C-w>'] = 'w' })[keys[2]]
  vim.schedule(function()
    local win = api.nvim_get_current_win()
    if not is_strip(win) then
      return
    end
    local back = vim.fn.win_getid(vim.fn.winnr '#')
    if cycle then
      vim.cmd('wincmd ' .. cycle)
    else
      -- by way of the file window, so that the previous window is not the strip
      local src = target(api.nvim_get_current_tabpage())
      if src then
        api.nvim_set_current_win(src)
      end
      if valid(back) and back ~= win then
        api.nvim_set_current_win(back)
      end
    end
  end)
end)

-- :q on the last pane must still close the view; if the quit is refused the next SafeState reopens the strip
on('QuitPre', function()
  if not is_strip(api.nvim_get_current_win()) then
    close(api.nvim_get_current_tabpage())
  end
end)

local location = MiniStatusline.section_location
MiniStatusline.section_location = function(args)
  local s = status()
  return s ~= '' and s .. ' │ ' .. location(args) or location(args)
end

return {
  status = status,
  strip = function()
    local strip = strips[api.nvim_get_current_tabpage()]
    return owned(strip) and strip.win or nil
  end,
}

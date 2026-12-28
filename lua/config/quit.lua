-- Quit all: with unsaved buffers, ask in a floating window instead of failing with E37.
local M = {}

local function unsaved()
  return vim.tbl_filter(function(buf)
    local bt = vim.bo[buf].buftype
    return vim.bo[buf].modified and (bt == '' or bt == 'acwrite')
  end, vim.api.nvim_list_bufs())
end

-- false when a buffer was not written, so nothing is lost by quitting
local function save(buffers)
  for _, buf in ipairs(buffers) do
    local args = {}
    if vim.api.nvim_buf_get_name(buf) == '' then
      vim.api.nvim_set_current_buf(buf)
      vim.cmd 'redraw'
      local name = vim.fn.input('Save [No Name] as: ', '', 'file')
      if name == '' then
        return false
      end
      args = { name }
    end
    local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
      vim.cmd.write { args = args }
    end)
    if not ok then
      vim.notify(err, vim.log.levels.ERROR)
      return false
    end
  end
  return true
end

function M.quit_all()
  local buffers = unsaved()
  if #buffers == 0 then
    vim.cmd 'quitall'
    return
  end

  local lines = { ' Unsaved changes:' }
  for _, buf in ipairs(buffers) do
    local name = vim.api.nvim_buf_get_name(buf)
    lines[#lines + 1] = '   ' .. (name == '' and '[No Name]' or vim.fn.fnamemodify(name, ':~:.'))
  end
  vim.list_extend(lines, { '', ' [S]ave   [D]iscard   [C]ancel ' })
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line) + 1)
  end

  local float = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(float, 0, -1, false, lines)
  vim.bo[float].modifiable = false
  vim.bo[float].bufhidden = 'wipe'
  local win = vim.api.nvim_open_win(float, true, {
    relative = 'editor',
    width = width,
    height = #lines,
    row = math.floor((vim.o.lines - #lines) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    style = 'minimal',
    border = 'rounded',
    title = ' Quit ',
  })

  local function on(keys, action)
    for _, key in ipairs(keys) do
      vim.keymap.set('n', key, function()
        vim.api.nvim_win_close(win, true)
        action()
      end, { buffer = float, nowait = true })
    end
  end
  on({ 's', 'S' }, function()
    if save(buffers) then
      vim.cmd 'quitall'
    end
  end)
  on({ 'd', 'D' }, function()
    vim.cmd 'quitall!'
  end)
  on({ 'c', 'C', 'q', '<Esc>' }, function() end)
end

return M

local M = {}

local overseer = require 'overseer'
overseer.setup { dap = true, task_list = { direction = 'bottom' } }

local function join(root, dir)
  if vim.fn.isabsolutepath(dir) == 1 then
    return dir
  end
  return vim.fs.normalize(root .. '/' .. dir)
end

local function vscode_build_dir(root)
  local file = root .. '/.vscode/settings.json'
  if vim.fn.filereadable(file) == 0 then
    return nil
  end
  local ok, settings = pcall(vim.json.decode, table.concat(vim.fn.readfile(file), '\n'), { skip_comments = true })
  if not ok or type(settings) ~= 'table' or type(settings['cmake.buildDirectory']) ~= 'string' then
    return nil
  end
  local dir = settings['cmake.buildDirectory']
    :gsub('%${workspaceFolder}', function()
      return root
    end)
    :gsub('%${workspaceFolderBasename}', function()
      return vim.fs.basename(root)
    end)
  if dir:find('${', 1, true) then
    vim.notify(('cmake.buildDirectory %q uses an unsupported variable, using the default'):format(dir), vim.log.levels.WARN)
    return nil
  end
  return dir
end

function M.cmake_build_dir(root)
  local dir = vim.g.cmake_build_dir
  if type(dir) ~= 'string' or dir == '' then
    dir = vscode_build_dir(root) or 'build'
  end
  return join(root, dir)
end

local function build()
  overseer.run_task { tags = { 'BUILD' }, first = false }
end

local function restart_last()
  local tasks = overseer.list_tasks {
    status = { overseer.STATUS.SUCCESS, overseer.STATUS.FAILURE, overseer.STATUS.CANCELED },
    sort = require('overseer.task_list').sort_finished_recently,
  }
  if vim.tbl_isempty(tasks) then
    vim.notify('No tasks found', vim.log.levels.WARN)
    return
  end
  overseer.run_action(tasks[1], 'restart')
end

vim.keymap.set('n', '<M-B>', build, { desc = 'Run build task' })
vim.keymap.set('n', '<leader>tb', build, { desc = 'Run build task' })
vim.keymap.set('n', '<leader>tr', '<Cmd>OverseerRun<CR>', { desc = 'Run task' })
vim.keymap.set('n', '<leader>tt', '<Cmd>OverseerToggle<CR>', { desc = 'Toggle task list' })
vim.keymap.set('n', '<leader>tl', restart_last, { desc = 'Restart last task' })

return M

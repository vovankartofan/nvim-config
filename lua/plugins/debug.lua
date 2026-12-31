local dap = require 'dap'

dap.adapters.codelldb = {
  type = 'server',
  port = '${port}',
  executable = { command = 'codelldb', args = { '--port', '${port}' } },
}
dap.adapters.lldb = dap.adapters.codelldb

dap.adapters['pwa-node'] = {
  type = 'server',
  host = 'localhost',
  port = '${port}',
  executable = { command = 'js-debug-adapter', args = { '${port}' } },
}
dap.adapters.node = function(cb, config)
  if config.type == 'node' then
    config.type = 'pwa-node'
  end
  cb(dap.adapters['pwa-node'])
end

dap.adapters.python = { type = 'executable', command = 'debugpy-adapter' }
dap.adapters.debugpy = dap.adapters.python

dap.adapters.bash = { type = 'executable', command = 'bash-debug-adapter' }

local c_config = {
  {
    type = 'codelldb',
    request = 'launch',
    name = 'Launch executable',
    program = function()
      return vim.fn.input('Executable: ', vim.fn.getcwd() .. '/', 'file')
    end,
    cwd = '${workspaceFolder}',
  },
}
dap.configurations.c = c_config
dap.configurations.cpp = c_config

dap.configurations.python = {
  { type = 'python', request = 'launch', name = 'Launch file', program = '${file}' },
}

local js_config = {
  { type = 'pwa-node', request = 'launch', name = 'Launch file', program = '${file}', cwd = '${workspaceFolder}' },
}
dap.configurations.javascript = js_config
dap.configurations.typescript = js_config

local bashdb = vim.fn.expand '$MASON/opt/bashdb'
dap.configurations.sh = {
  {
    type = 'bash',
    request = 'launch',
    name = 'Launch file',
    showDebugOutput = true,
    pathBashdb = bashdb .. '/bashdb',
    pathBashdbLib = bashdb,
    trace = true,
    file = '${file}',
    program = '${file}',
    cwd = '${workspaceFolder}',
    pathCat = 'cat',
    pathBash = '/bin/bash',
    pathMkfifo = 'mkfifo',
    pathPkill = 'pkill',
    args = {},
    argsString = '',
    env = {},
    terminalKind = 'integrated',
  },
}
if vim.fn.has 'win32' == 1 then
  -- Git's own tools: `bash` on PATH may be WSL's. <Git>/cmd/git.exe -> <Git>
  local root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.exepath 'git')))
  -- shortcut: untested; Git for Windows has no pkill; revisit on a real machine
  local sh = dap.configurations.sh[1]
  sh.pathBash, sh.pathCat, sh.pathMkfifo = root .. '/bin/bash.exe', root .. '/usr/bin/cat.exe', root .. '/usr/bin/mkfifo.exe'
end

require('dap-view').setup { auto_toggle = true }

vim.fn.sign_define('DapBreakpoint', { text = '', texthl = 'DapBreakpoint' })
vim.fn.sign_define('DapBreakpointCondition', { text = '', texthl = 'DapBreakpointCondition' })
vim.fn.sign_define('DapBreakpointRejected', { text = ' ', texthl = 'DapBreakpointRejected' })
vim.fn.sign_define('DapLogPoint', { text = ' ', texthl = 'DapLogPoint' })
vim.fn.sign_define('DapStopped', { text = ' ', texthl = 'DapStopped' })

dap.listeners.before.launch.user = function()
  pcall(vim.cmd, 'Neotree close')
end

local map = vim.keymap.set
map('n', '<F5>', dap.continue, { desc = 'Debug: start/continue' })
map('n', '<S-F5>', dap.terminate, { desc = 'Debug: stop' })
map('n', '<F9>', dap.toggle_breakpoint, { desc = 'Debug: toggle breakpoint' })
map('n', '<F10>', dap.step_over, { desc = 'Debug: step over' })
map('n', '<F11>', dap.step_into, { desc = 'Debug: step into' })
map('n', '<S-F11>', dap.step_out, { desc = 'Debug: step out' })
-- some terminals and multiplexers send Shift+F5 and Shift+F11 as F17 and F23
map('n', '<F17>', dap.terminate, { desc = 'Debug: stop' })
map('n', '<F23>', dap.step_out, { desc = 'Debug: step out' })
map('n', '<leader>db', dap.toggle_breakpoint, { desc = 'Toggle breakpoint' })
map('n', '<leader>dB', function()
  dap.set_breakpoint(vim.fn.input 'Breakpoint condition: ')
end, { desc = 'Conditional breakpoint' })
map('n', '<leader>dc', dap.continue, { desc = 'Continue' })
map('n', '<leader>dt', dap.terminate, { desc = 'Terminate' })
map('n', '<leader>dv', '<Cmd>DapViewToggle<CR>', { desc = 'Toggle debug view' })
map('n', '<leader>dw', '<Cmd>DapViewWatch<CR>', { desc = 'Watch expression' })

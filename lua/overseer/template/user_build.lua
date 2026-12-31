local function cmake_root(dir)
  local found = vim.fs.find('CMakeLists.txt', { upward = true, path = dir, limit = math.huge, stop = vim.env.HOME, type = 'file' })
  if #found > 0 then
    return vim.fs.dirname(found[#found])
  end
end

local function components()
  return { { 'on_output_quickfix', open_on_exit = 'failure', items_only = true }, 'default' }
end

-- no `sh`: it is not there on Windows
local function cmake_commands(root)
  local bdir = require('plugins.tasks').cmake_build_dir(root)
  local configure = { 'cmake', '-S', root, '-B', bdir, '-DCMAKE_EXPORT_COMPILE_COMMANDS=ON' }
  -- always configures first: a restarted task reuses this command, even after the build dir is deleted.
  -- A string runs in nvim's shell, and `&&` works in both sh and cmd.exe.
  local R, B = vim.fn.shellescape(root), vim.fn.shellescape(bdir)
  local build = ('cmake -S %s -B %s -DCMAKE_EXPORT_COMPILE_COMMANDS=ON && cmake --build %s'):format(R, B, B)
  return { configure = configure, build = build, clean = { 'cmake', '--build', bdir, '--target', 'clean' } }
end

local function cmake_task(name, tags, root, kind)
  return {
    name = name,
    tags = tags,
    builder = function()
      return { cmd = cmake_commands(root)[kind], cwd = root, components = components() }
    end,
  }
end

return {
  cache_key = function(opts)
    local root = cmake_root(opts.dir)
    if root then
      return root .. '/CMakeLists.txt'
    end
    return vim.fs.find('Makefile', { path = opts.dir, type = 'file' })[1]
  end,
  generator = function(opts)
    local root = cmake_root(opts.dir)
    if root then
      return {
        cmake_task('cmake build', { 'BUILD' }, root, 'build'),
        cmake_task('cmake configure', nil, root, 'configure'),
        cmake_task('cmake clean', { 'CLEAN' }, root, 'clean'),
      }
    end
    if vim.fn.filereadable(opts.dir .. '/Makefile') == 1 then
      return {
        {
          name = 'make',
          tags = { 'BUILD' },
          builder = function()
            return { cmd = { 'make' }, cwd = opts.dir, components = components() }
          end,
        },
      }
    end
    return 'No CMakeLists.txt or Makefile'
  end,
}

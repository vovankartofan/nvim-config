local function cmake_root(dir)
  local found = vim.fs.find('CMakeLists.txt', { upward = true, path = dir, limit = math.huge, stop = vim.env.HOME, type = 'file' })
  if #found > 0 then
    return vim.fs.dirname(found[#found])
  end
end

local function components()
  return { { 'on_output_quickfix', open_on_exit = 'failure', items_only = true }, 'default' }
end

local function cmake_commands(root)
  local bdir = require('plugins.tasks').cmake_build_dir(root)
  local R, B = vim.fn.shellescape(root), vim.fn.shellescape(bdir)
  local configure = ('cmake -S %s -B %s -DCMAKE_EXPORT_COMPILE_COMMANDS=ON'):format(R, B)
  return {
    configure = configure,
    build = ('{ test -f %s || %s; } && cmake --build %s'):format(vim.fn.shellescape(bdir .. '/CMakeCache.txt'), configure, B),
    clean = ('cmake --build %s --target clean'):format(B),
  }
end

local function cmake_task(name, tags, root, kind)
  return {
    name = name,
    tags = tags,
    builder = function()
      return { cmd = { 'sh', '-c', cmake_commands(root)[kind] }, cwd = root, components = components() }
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

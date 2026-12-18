require('mason').setup()
require 'config.tools'

vim.lsp.config('lua_ls', {
  on_init = function(client)
    if client.workspace_folders then
      local path = client.workspace_folders[1].name
      if path ~= vim.fn.stdpath 'config' and (vim.uv.fs_stat(path .. '/.luarc.json') or vim.uv.fs_stat(path .. '/.luarc.jsonc')) then
        return
      end
    end
    client.config.settings.Lua = vim.tbl_deep_extend('force', client.config.settings.Lua, {
      runtime = { version = 'LuaJIT', path = { 'lua/?.lua', 'lua/?/init.lua' } },
      workspace = { checkThirdParty = false, library = { vim.env.VIMRUNTIME } },
    })
  end,
  settings = { Lua = {} },
})

local ts_filtered_messages = {
  ['This may be converted to an async function.'] = true,
  ["'_Assertion' is declared but never used."] = true,
  ["'__Assertion' is declared but never used."] = true,
  ["The signature '(data: string): string' of 'atob' is deprecated."] = true,
  ["The signature '(data: string): string' of 'btoa' is deprecated."] = true,
}

vim.lsp.config('ts_ls', {
  handlers = {
    ['textDocument/publishDiagnostics'] = function(err, params, ctx)
      if params and params.diagnostics then
        params.diagnostics = vim.tbl_filter(function(d)
          return not ts_filtered_messages[d.message]
        end, params.diagnostics)
      end
      return vim.lsp.diagnostic.on_publish_diagnostics(err, params, ctx)
    end,
  },
})

vim.lsp.enable {
  'lua_ls',
  'ts_ls',
  'clangd',
  'neocmake',
  'basedpyright',
  'ruff',
  'jsonls',
  'yamlls',
  'marksman',
  'bashls',
  'html',
  'cssls',
}

vim.api.nvim_create_autocmd('LspAttach', {
  group = vim.api.nvim_create_augroup('user.lsp', { clear = true }),
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if not client then
      return
    end
    if client:supports_method 'textDocument/completion' then
      vim.lsp.completion.enable(true, client.id, ev.buf)
    end
    if client.name == 'ruff' then
      client.server_capabilities.hoverProvider = false
    end
    local function map(mode, lhs, rhs, desc)
      vim.keymap.set(mode, lhs, rhs, { buffer = ev.buf, desc = desc })
    end
    map('n', '<F2>', vim.lsp.buf.rename, 'Rename symbol')
    map('n', '<F12>', vim.lsp.buf.definition, 'Go to definition')
    map('n', 'gd', vim.lsp.buf.definition, 'Go to definition')
    map({ 'n', 'x' }, '<leader>ca', vim.lsp.buf.code_action, 'Code action')
  end,
})

local function pum()
  return vim.fn.pumvisible() == 1
end

vim.keymap.set('i', '<Tab>', function()
  if pum() then
    return '<C-n>'
  elseif vim.snippet.active { direction = 1 } then
    return '<Cmd>lua vim.snippet.jump(1)<CR>'
  end
  return '<Tab>'
end, { expr = true, desc = 'Next completion item / snippet field' })

vim.keymap.set('i', '<S-Tab>', function()
  if pum() then
    return '<C-p>'
  elseif vim.snippet.active { direction = -1 } then
    return '<Cmd>lua vim.snippet.jump(-1)<CR>'
  end
  return '<S-Tab>'
end, { expr = true, desc = 'Previous completion item / snippet field' })

vim.keymap.set('i', '<CR>', function()
  if pum() and vim.fn.complete_info({ 'selected' }).selected ~= -1 then
    return '<C-y>'
  end
  return require('mini.pairs').cr()
end, { expr = true, desc = 'Accept completion' })

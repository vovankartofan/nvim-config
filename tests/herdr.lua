-- Self-check of the herdr wiring against a fake herdr. From the repo root, config loaded:
--   nvim --headless -c 'lua dofile("tests/herdr.lua")' -c qa
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, 'p')
local stub, log = dir .. '/herdr', dir .. '/log'
vim.fn.writefile({
  '#!/bin/sh',
  ('echo "$*" | tr "\\n" " " >> %s; echo >> %s'):format(log, log),
  ('cat "%s/$1-$2.json" 2>/dev/null'):format(dir),
  'exit 0', -- commands with no canned reply succeed
}, stub)
vim.fn.setfperm(stub, 'rwx------')

local function reply(cmd, result)
  vim.fn.writefile({ vim.json.encode { result = result } }, dir .. '/' .. cmd .. '.json')
end

local function logged()
  local text = vim.fn.filereadable(log) == 1 and table.concat(vim.fn.readfile(log), '\n') or ''
  vim.fn.delete(log)
  return text
end

local function has(text, part)
  return text:find(part, 1, true) ~= nil
end

local function check()
  vim.env.HERDR_ENV, vim.env.HERDR_BIN_PATH = '1', stub
  vim.env.HERDR_WORKSPACE_ID, vim.env.HERDR_TAB_ID, vim.env.HERDR_PANE_ID = 'w1', 'w1:t1', 'w1:p1'
  package.loaded['plugins.agent'] = nil
  local agent = require 'plugins.agent'

  local editor = { tab_id = 'w1:t1', label = 'editor' }
  reply('tab-list', { tabs = { editor } })
  reply('tab-create', { tab = { tab_id = 'w1:t2' }, root_pane = { pane_id = 'w1:p2' } })
  require('claudecode.terminal').ensure_visible()
  local out = logged()
  assert(out:find 'tab create [^\n]*%-%-label claude' and has(out, '--no-focus') and has(out, '--env '), out)
  assert(out:find 'pane run w1:p2 [^\n]*; exit', out)

  reply('tab-list', { tabs = { editor, { tab_id = 'w1:t2', label = 'claude' } } })
  for _, focused in ipairs { false, true } do
    reply('workspace-get', { workspace = { focused = focused } })
    vim.api.nvim_exec_autocmds('User', { pattern = 'ClaudeCodeDiffOpened' })
    out = logged()
    assert(has(out, 'tab focus w1:t1') == focused, out)
  end

  -- nvim's pane was moved: the current tab wins over HERDR_TAB_ID
  reply('pane-get', { pane = { workspace_id = 'w1', tab_id = 'w1:t3' } })
  vim.api.nvim_exec_autocmds('User', { pattern = 'ClaudeCodeDiffOpened' })
  out = logged()
  assert(has(out, 'tab focus w1:t3'), out)

  local pane = { pane_id = 'w1:p2', tab_id = 'w1:t2' }
  reply('pane-list', { panes = { pane } })
  local notify, warned = vim.notify, ''
  vim.notify = function(msg)
    warned = warned .. msg
  end
  vim.cmd 'ClaudeCodeFocus'
  vim.notify = notify
  assert(has(warned, 'not detected'), warned)
  logged()
  vim.fn.setreg('+', '')
  agent.paste 'a\nb'
  out = logged()
  assert(not has(out, 'send-text'), out)
  assert(vim.fn.getreg '+' == 'a\nb', 'clipboard: ' .. vim.fn.getreg '+')

  pane.agent = 'claude'
  reply('pane-list', { panes = { pane } })
  agent.paste 'a\nb'
  out = logged()
  assert(has(out, 'pane send-text w1:p2 \27[200~a b\27[201~') and has(out, 'tab focus w1:t2'), out)
end

local clipboard = vim.fn.getreg '+'
local ok, err = pcall(check)
vim.fn.setreg('+', clipboard)
vim.fn.delete(dir, 'rf')
if not ok then
  io.stderr:write(tostring(err) .. '\n')
  vim.cmd.cquit()
end
print 'herdr ok'

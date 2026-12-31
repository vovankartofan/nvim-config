-- herdr CLI wrapper. Requires nothing: herdr/toggle.lua loads it with `nvim -l`.
local M = {}

-- returns the reply's `result`, or nil and the error message
function M.call(...)
  local cmd = { vim.env.HERDR_BIN_PATH or 'herdr', ... }
  -- pcall: spawning throws, e.g. on a too long argument list
  local ok, r = pcall(function()
    return vim.system(cmd, { text = true }):wait()
  end)
  if not ok then
    return nil, tostring(r)
  end
  if r.code ~= 0 then
    local msg = vim.trim(r.stderr or '')
    msg = msg ~= '' and msg or vim.trim(r.stdout or '')
    local parsed, reply = pcall(vim.json.decode, msg)
    local e = parsed and type(reply) == 'table' and reply.error
    return nil, type(e) == 'table' and ('%s: %s'):format(e.code, e.message) or msg
  end
  local decoded_ok, decoded = pcall(vim.json.decode, r.stdout or '')
  return decoded_ok and type(decoded) == 'table' and decoded.result or {}
end

function M.tab(workspace, label)
  local result = M.call('tab', 'list', '--workspace', workspace)
  for _, tab in ipairs(result and result.tabs or {}) do
    if tab.label == label then
      return tab
    end
  end
end

return M

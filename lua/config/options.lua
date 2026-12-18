assert(vim.g.mapleader == ' ', 'set vim.g.mapleader in init.lua before requiring config.options')

local o = vim.o

o.number = true
o.mouse = 'a'
o.showmode = false
o.clipboard = 'unnamedplus'
o.breakindent = true
o.undofile = true
o.ignorecase = true
o.smartcase = true
o.signcolumn = 'yes'
o.updatetime = 250
o.timeoutlen = 300
o.splitright = true
o.splitbelow = true
o.list = true
vim.opt.listchars = { tab = '» ', trail = '·', nbsp = '␣' }
o.inccommand = 'split'
o.cursorline = true
o.scrolloff = 10
o.tabstop = 4
o.shiftwidth = 4
o.laststatus = 3
o.cmdheight = 1

o.winborder = 'rounded'
o.exrc = true
o.sessionoptions = 'buffers,curdir,folds,globals,help,tabpages,winsize'
o.autocomplete = true
o.complete = 'o,.,w,b'
o.completeopt = 'menuone,noselect,popup,fuzzy'
o.autoread = true
o.foldlevelstart = 99

vim.diagnostic.config {
  severity_sort = true,
  virtual_text = { current_line = true },
  float = { source = true },
}

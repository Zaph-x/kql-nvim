-- Filetype plugin for KQL files
-- Sets buffer-local options for .kql and .csl files

if vim.b.did_ftplugin then
  return
end
vim.b.did_ftplugin = true

-- Buffer-local options
vim.bo.commentstring = "// %s"
vim.bo.comments = "://,s:/*,m:*,e:*/"
vim.bo.tabstop = 4
vim.bo.shiftwidth = 4
vim.bo.expandtab = true
vim.bo.smartindent = true

-- Set omnifunc for completion
vim.bo.omnifunc = "v:lua.require'kql.completion'.omnifunc"

-- Set up undo for ftplugin
vim.b.undo_ftplugin = table.concat({
  "setlocal commentstring<",
  "setlocal comments<",
  "setlocal tabstop<",
  "setlocal shiftwidth<",
  "setlocal expandtab<",
  "setlocal smartindent<",
  "setlocal omnifunc<",
}, " | ")

-- Trigger kql.nvim buffer setup if the plugin is loaded
local ok, kql = pcall(require, "kql")
if ok and kql.setup_buffer then
  kql.setup_buffer()
end

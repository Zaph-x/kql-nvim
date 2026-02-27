-- kql-nvim plugin bootstrap
-- This file is auto-loaded by Neovim's plugin system

-- Prevent double-loading
if vim.g.loaded_kql_nvim then
  return
end
vim.g.loaded_kql_nvim = true

-- Don't do anything here - user must call require("kql").setup() explicitly
-- This ensures lazy-loading works correctly with plugin managers

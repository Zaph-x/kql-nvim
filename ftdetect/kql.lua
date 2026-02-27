vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile" }, {
  pattern = { "*.kql", "*.csl" },
  callback = function()
    vim.bo.filetype = "kql"
  end,
})

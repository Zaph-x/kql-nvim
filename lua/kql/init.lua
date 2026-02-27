-- kql-nvim: KQL syntax highlighting and completion for Neovim
-- Main setup and configuration module
local workspace = require("kql.workspace")
local commands = require("kql.commands")

local M = {}

-- Default configuration
M._config = {
  -- Auto-connect to a workspace on setup (nil = don't auto-connect)
  workspace_id = nil,

  -- Cache TTL in seconds (default 30 minutes)
  cache_ttl = 30 * 60,

  -- Enable completion (omnifunc, triggered manually with <C-x><C-o>)
  completion = true,

  -- Show function signatures in completion menu
  show_signatures = true,

  -- Key mappings (set to false to disable)
  keymaps = {
    -- Trigger completion manually
    complete = "<C-Space>",
    -- Show info about item under cursor
    hover = "K",
  },
}

--- Merge user config with defaults
---@param user_config? table
local function merge_config(user_config)
  if not user_config then
    return
  end
  for key, value in pairs(user_config) do
    if key == "keymaps" and type(value) == "table" then
      for k, v in pairs(value) do
        M._config.keymaps[k] = v
      end
    else
      M._config[key] = value
    end
  end
end

--- Set up buffer-local settings for KQL files
function M.setup_buffer()
  -- Set omnifunc
  if M._config.completion then
    vim.bo.omnifunc = "v:lua.require'kql.completion'.omnifunc"
  end

  -- Set up key mappings
  local keymaps = M._config.keymaps
  if keymaps then
    local buf = vim.api.nvim_get_current_buf()

    if keymaps.complete then
      vim.keymap.set("i", keymaps.complete, function()
        vim.api.nvim_feedkeys(
          vim.api.nvim_replace_termcodes("<C-x><C-o>", true, false, true),
          "n", false
        )
      end, { buffer = buf, desc = "KQL: Trigger completion" })
    end

    if keymaps.hover then
      vim.keymap.set("n", keymaps.hover, function()
        local word = vim.fn.expand("<cword>")
        local schema = require("kql.schema")
        local desc = schema.get_table_description(word)
        if desc then
          vim.lsp.util.open_floating_preview(
            { word .. ": " .. desc },
            "markdown",
            { border = "rounded" }
          )
          return
        end
        if workspace.is_connected() then
          desc = workspace.get_table_description(word)
          if desc and desc ~= "" then
            vim.lsp.util.open_floating_preview(
              { word .. ": " .. desc },
              "markdown",
              { border = "rounded" }
            )
            return
          end
        end
      end, { buffer = buf, desc = "KQL: Hover info" })
    end
  end
end

--- Main setup function - call from your init.lua
---@param opts? table Configuration options
function M.setup(opts)
  merge_config(opts)

  -- Configure workspace cache TTL
  workspace._cache_ttl = M._config.cache_ttl

  -- Register commands (global)
  commands.register()

  -- Set up autocommand for KQL buffers
  vim.api.nvim_create_autocmd("FileType", {
    pattern = "kql",
    callback = function()
      M.setup_buffer()
    end,
  })

  -- Auto-connect if workspace_id is configured
  if M._config.workspace_id then
    vim.defer_fn(function()
      workspace.connect(M._config.workspace_id)
    end, 100)
  end
end

return M

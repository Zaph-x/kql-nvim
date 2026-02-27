-- kql-nvim: KQL syntax highlighting and completion for Neovim
-- Main setup and configuration module
local workspace = require("kql.workspace")
local utils = require("kql.utils")

local M = {}

-- Default configuration
M._config = {
  -- Auto-connect to a workspace on setup (nil = don't auto-connect)
  workspace_id = nil,

  -- Cache TTL in seconds (default 30 minutes)
  cache_ttl = 30 * 60,

  -- Enable completion (omnifunc)
  completion = true,

  -- Trigger completion automatically on typing
  auto_complete = true,

  -- Minimum characters before triggering auto-completion
  min_chars = 2,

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

--- Register user commands
local function register_commands()
  vim.api.nvim_create_user_command("KqlConnect", function(opts)
    local ws_id = opts.args
    if ws_id == "" then
      ws_id = vim.fn.input("Workspace ID: ")
    end
    if ws_id and ws_id ~= "" then
      workspace.connect(ws_id)
    end
  end, {
    nargs = "?",
    desc = "Connect to a Log Analytics workspace",
  })

  vim.api.nvim_create_user_command("KqlDisconnect", function()
    workspace.disconnect()
  end, {
    desc = "Disconnect from the current Log Analytics workspace",
  })

  vim.api.nvim_create_user_command("KqlRefresh", function()
    workspace.refresh()
  end, {
    desc = "Refresh workspace metadata cache",
  })

  vim.api.nvim_create_user_command("KqlStatus", function()
    if workspace.is_connected() then
      local ws_id = workspace.get_workspace_id()
      local names = workspace.get_table_names()
      local count = names and #names or 0
      utils.info(string.format("Connected to %s (%d tables)", ws_id, count))
    else
      utils.info("Not connected to any workspace (using built-in schema)")
    end
  end, {
    desc = "Show current KQL workspace connection status",
  })

  vim.api.nvim_create_user_command("KqlTables", function()
    local tables = {}

    -- Workspace tables
    if workspace.is_connected() then
      local names = workspace.get_table_names()
      if names then
        for _, name in ipairs(names) do
          table.insert(tables, name .. " [workspace]")
        end
      end
    end

    -- Built-in tables
    local schema = require("kql.schema")
    for _, name in ipairs(schema.get_table_names()) do
      table.insert(tables, name .. " [built-in]")
    end

    -- Show in a floating window or quickfix
    if #tables == 0 then
      utils.info("No tables available")
      return
    end

    vim.fn.setqflist({}, " ", {
      title = "KQL Tables",
      items = vim.tbl_map(function(t)
        return { text = t }
      end, tables),
    })
    vim.cmd("copen")
  end, {
    desc = "List all available KQL tables",
  })

  vim.api.nvim_create_user_command("KqlSchema", function(opts)
    local table_name = opts.args
    if table_name == "" then
      table_name = vim.fn.expand("<cword>")
    end

    if not table_name or table_name == "" then
      utils.warn("No table name specified. Usage: :KqlSchema TableName")
      return
    end

    local columns = nil
    local source = "built-in"

    -- Try workspace first
    if workspace.is_connected() then
      columns = workspace.get_columns(table_name)
      if columns and #columns > 0 then
        source = "workspace"
      end
    end

    -- Fallback to built-in
    if not columns or #columns == 0 then
      local schema = require("kql.schema")
      columns = schema.get_columns(table_name)
      source = "built-in"
    end

    if not columns or #columns == 0 then
      utils.warn("No schema found for table: " .. table_name)
      return
    end

    -- Format and display in a scratch buffer
    local lines = {
      string.format("Schema for %s (%s):", table_name, source),
      string.rep("─", 60),
      string.format("  %-35s %-12s %s", "Column", "Type", "Description"),
      string.rep("─", 60),
    }
    for _, col in ipairs(columns) do
      table.insert(lines, string.format(
        "  %-35s %-12s %s",
        col.name,
        col.type or "?",
        col.description or ""
      ))
    end

    -- Open in a floating window
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].filetype = "kql-schema"

    local width = math.min(90, vim.o.columns - 4)
    local height = math.min(#lines + 1, vim.o.lines - 4)
    vim.api.nvim_open_win(buf, true, {
      relative = "editor",
      width = width,
      height = height,
      col = math.floor((vim.o.columns - width) / 2),
      row = math.floor((vim.o.lines - height) / 2),
      style = "minimal",
      border = "rounded",
      title = " " .. table_name .. " ",
      title_pos = "center",
    })

    -- Close on q or <Esc>
    vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = buf, silent = true })
    vim.keymap.set("n", "<Esc>", "<cmd>close<CR>", { buffer = buf, silent = true })
  end, {
    nargs = "?",
    desc = "Show schema for a KQL table",
  })

  -- Run a KQL query against the connected workspace
  vim.api.nvim_create_user_command("KqlRun", function(opts)
    if not workspace.is_connected() then
      utils.error("Not connected to a workspace. Use :KqlConnect first.")
      return
    end

    local query = opts.args
    if query == "" then
      -- Use visual selection or entire buffer
      local mode = vim.fn.mode()
      if mode == "v" or mode == "V" then
        local start_pos = vim.fn.getpos("'<")
        local end_pos = vim.fn.getpos("'>")
        local lines = vim.api.nvim_buf_get_lines(0, start_pos[2] - 1, end_pos[2], false)
        query = table.concat(lines, "\n")
      else
        local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
        query = table.concat(lines, "\n")
      end
    end

    if query == "" then
      utils.warn("No query to run")
      return
    end

    local ws_id = workspace.get_workspace_id()
    utils.info("Running query...")

    utils.async_cmd({
      "az", "monitor", "log-analytics", "query",
      "--workspace", ws_id,
      "--analytics-query", query,
      "-o", "json",
    }, function(code, stdout, stderr)
      if code ~= 0 then
        utils.error("Query failed: " .. (stderr or "unknown error"))
        return
      end

      local data, parse_err = utils.json_decode(stdout)
      if parse_err then
        utils.error("Failed to parse results: " .. parse_err)
        return
      end

      if not data or #data == 0 then
        utils.info("Query returned no results")
        return
      end

      -- Format results in a scratch buffer
      local result_lines = {}

      -- Get column names from first row
      local cols = {}
      for key, _ in pairs(data[1]) do
        table.insert(cols, key)
      end
      table.sort(cols)

      -- Header
      table.insert(result_lines, table.concat(cols, "\t"))
      table.insert(result_lines, string.rep("─", 80))

      -- Rows
      for _, row in ipairs(data) do
        local values = {}
        for _, col in ipairs(cols) do
          table.insert(values, tostring(row[col] or ""))
        end
        table.insert(result_lines, table.concat(values, "\t"))
      end

      table.insert(result_lines, "")
      table.insert(result_lines, string.format("-- %d rows returned", #data))

      -- Display in split
      vim.cmd("botright new")
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, result_lines)
      vim.bo[buf].modifiable = false
      vim.bo[buf].buftype = "nofile"
      vim.bo[buf].bufhidden = "wipe"
      vim.bo[buf].swapfile = false
      vim.api.nvim_buf_set_name(buf, "[KQL Results]")

      vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = buf, silent = true })
    end)
  end, {
    nargs = "*",
    desc = "Run a KQL query against the connected workspace",
    range = true,
  })
end

--- Set up buffer-local settings for KQL files
function M.setup_buffer()
  local completion = require("kql.completion")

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
        -- Check if it's a table name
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
        -- Check workspace tables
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

  -- Auto-completion trigger
  if M._config.auto_complete and M._config.completion then
    local min_chars = M._config.min_chars
    vim.api.nvim_create_autocmd("TextChangedI", {
      buffer = vim.api.nvim_get_current_buf(),
      callback = function()
        -- Don't trigger if popup menu is already visible
        if vim.fn.pumvisible() == 1 then
          return
        end

        local word, _ = utils.get_word_before_cursor()
        if #word >= min_chars then
          vim.api.nvim_feedkeys(
            vim.api.nvim_replace_termcodes("<C-x><C-o>", true, false, true),
            "n", false
          )
        end
      end,
    })
  end
end

--- Main setup function - call from your init.lua
---@param opts? table Configuration options
function M.setup(opts)
  merge_config(opts)

  -- Configure workspace cache TTL
  workspace._cache_ttl = M._config.cache_ttl

  -- Register commands (global)
  register_commands()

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

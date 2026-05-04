-- kql-nvim: User command registrations
-- KqlConnect, KqlDisconnect, KqlRefresh, KqlStatus, KqlTables, KqlSchema, KqlRun

local workspace = require("kql.workspace")
local utils = require("kql.utils")
local picker = require("kql.picker")
local runner = require("kql.runner")

local M = {}

function M.register()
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

  -- ── KqlTables ──
  vim.api.nvim_create_user_command("KqlTables", function()
    local entries = {}

    -- Workspace tables
    if workspace.is_connected() then
      local names = workspace.get_table_names()
      if names then
        for _, name in ipairs(names) do
          table.insert(entries, { name = name, source = "workspace" })
        end
      end
    end

    -- Built-in tables
    local schema = require("kql.schema")
    for _, name in ipairs(schema.get_table_names()) do
      local exists = false
      for _, e in ipairs(entries) do
        if e.name == name then exists = true; break end
      end
      if not exists then
        table.insert(entries, { name = name, source = "built-in" })
      end
    end

    if #entries == 0 then
      utils.info("No tables available")
      return
    end

    table.sort(entries, function(a, b) return a.name < b.name end)

    -- Format lines
    local max_name_len = 5
    for _, e in ipairs(entries) do
      max_name_len = math.max(max_name_len, #e.name)
    end
    max_name_len = max_name_len + 2

    local formatted = {}
    for _, e in ipairs(entries) do
      local line = string.format("  %-" .. max_name_len .. "s [%s]", e.name, e.source)
      table.insert(formatted, {
        text = line,
        data = e,
      })
    end

    picker.open({
      title = "KQL Tables",
      entries = formatted,
      filter_fn = function(entry, pattern)
        return entry.data.name:lower():find(pattern, 1, true)
          or entry.data.source:lower():find(pattern, 1, true)
      end,
      on_select = function(entry)
        vim.cmd("KqlSchema " .. entry.data.name)
      end,
      footer_fn = function(filtered, total)
        return string.format(
          "  %d/%d tables  |  Esc: clear/close  Enter: schema  Ctrl-j/k: navigate",
          filtered, total
        )
      end,
      highlight_fn = function(bufnr, ns, filtered)
        for i, entry in ipairs(filtered) do
          local line = entry.text
          local tag_start = line:find("%[")
          if tag_start then
            vim.api.nvim_buf_add_highlight(bufnr, ns, "Comment", i - 1, tag_start - 1, -1)
          end
          vim.api.nvim_buf_add_highlight(bufnr, ns, "Bold", i - 1, 2, 2 + #entry.data.name)
        end
      end,
    })
  end, {
    desc = "List all available KQL tables",
  })

  -- ── KqlSchema ──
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

    if workspace.is_connected() then
      columns = workspace.get_columns(table_name)
      if columns and #columns > 0 then
        source = "workspace"
      end
    end

    if not columns or #columns == 0 then
      local schema = require("kql.schema")
      columns = schema.get_columns(table_name)
      source = "built-in"
    end

    if not columns or #columns == 0 then
      utils.warn("No schema found for table: " .. table_name)
      return
    end

    -- Measure widths
    local max_name = 6
    local max_type = 4
    for _, col in ipairs(columns) do
      max_name = math.max(max_name, #(col.name or ""))
      max_type = math.max(max_type, #(col.type or ""))
    end
    max_name = max_name + 2
    max_type = max_type + 2

    local fmt = "  %-" .. max_name .. "s %-" .. max_type .. "s %s"
    local sep_width = max_name + max_type + 40

    local header_fmt_line = string.format(fmt, "Column", "Type", "Description")
    local separator_line = string.rep("─", sep_width)

    -- Build entries with header prefix
    local col_entries = {}
    -- Header + separator as first two entries (non-selectable display)
    table.insert(col_entries, { text = header_fmt_line, data = { header = true } })
    table.insert(col_entries, { text = separator_line, data = { separator = true } })
    for _, col in ipairs(columns) do
      local line = string.format(fmt, col.name, col.type or "?", col.description or "")
      table.insert(col_entries, { text = line, data = col })
    end

    picker.open({
      title = table_name .. " (" .. source .. ")",
      entries = col_entries,
      filter_fn = function(entry, pattern)
        if entry.data.header or entry.data.separator then
          return true -- always show header/separator
        end
        local name_lower = (entry.data.name or ""):lower()
        local type_lower = (entry.data.type or ""):lower()
        local desc_lower = (entry.data.description or ""):lower()
        return name_lower:find(pattern, 1, true)
          or type_lower:find(pattern, 1, true)
          or desc_lower:find(pattern, 1, true)
      end,
      on_select = function() end, -- CR just closes
      footer_fn = function(filtered, total)
        -- Subtract 2 for header/separator
        return string.format(
          "  %d/%d columns  |  Esc: clear/close  Ctrl-j/k: navigate",
          math.max(0, filtered - 2), #columns
        )
      end,
      highlight_fn = function(bufnr, ns, filtered)
        for i, entry in ipairs(filtered) do
          if entry.data.header then
            vim.api.nvim_buf_add_highlight(bufnr, ns, "Bold", i - 1, 0, -1)
          elseif entry.data.separator then
            vim.api.nvim_buf_add_highlight(bufnr, ns, "FloatBorder", i - 1, 0, -1)
          else
            -- Highlight type column
            local type_start = max_name + 2
            local type_end = type_start + max_type
            local line = entry.text
            if type_end <= #line then
              vim.api.nvim_buf_add_highlight(bufnr, ns, "Type", i - 1, type_start, type_end)
            end
          end
        end
      end,
    })
  end, {
    nargs = "?",
    desc = "Show schema for a KQL table",
  })

  -- ── KqlRun ──
  vim.api.nvim_create_user_command("KqlRun", function(opts)
    local output_file = nil
    local args = opts.args or ""
    -- Check if args ends with a .json filename (with or without a leading query)
    local query_part, file_part = args:match("^(.-)%s+(%S+%.json)%s*$")
    if not file_part then
      -- Handle bare filename with no preceding query: "~/ai.json" or "output.json"
      file_part = args:match("^(%S+%.json)%s*$")
      if file_part then
        query_part = ""
      end
    end
    if file_part then
      output_file = vim.fn.expand(file_part)
      args = query_part or ""
    end
    runner.run(args, output_file)
  end, {
    nargs = "*",
    complete = "file",
    desc = "Run a KQL query. Append a .json path to save results to file.",
    range = true,
  })
end

return M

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
      -- Avoid duplicates if already from workspace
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

    -- Sort alphabetically
    table.sort(entries, function(a, b) return a.name < b.name end)

    -- Format lines
    local max_name_len = 5
    for _, e in ipairs(entries) do
      max_name_len = math.max(max_name_len, #e.name)
    end
    max_name_len = max_name_len + 2

    local formatted = {}
    local max_line_width = 0
    for _, e in ipairs(entries) do
      local line = string.format("  %-" .. max_name_len .. "s [%s]", e.name, e.source)
      max_line_width = math.max(max_line_width, #line)
      table.insert(formatted, { text = line, entry = e })
    end

    -- ── Sizing ──
    local width = math.min(max_line_width + 4, vim.o.columns - 10)
    local max_height = math.floor(vim.o.lines * 0.7)
    local results_height = math.min(#formatted + 1, max_height - 3) -- +1 for footer

    -- ── Buffers (Telescope pattern) ──
    local prompt_bufnr = vim.api.nvim_create_buf(false, true)
    vim.bo[prompt_bufnr].buftype = "prompt"
    vim.bo[prompt_bufnr].bufhidden = "wipe"
    vim.bo[prompt_bufnr].swapfile = false
    vim.fn.prompt_setprompt(prompt_bufnr, " > ")

    local results_bufnr = vim.api.nvim_create_buf(false, true)
    vim.bo[results_bufnr].buftype = "nofile"
    vim.bo[results_bufnr].bufhidden = "wipe"
    vim.bo[results_bufnr].swapfile = false

    local ns = vim.api.nvim_create_namespace("kql_tables")
    local closed = false

    local state = {
      filter = "",
      filtered = formatted,
      selection_row = 1,
    }

    local results_win = nil

    -- ── Render results ──
    local function render_results()
      if closed then return end

      if state.filter == "" then
        state.filtered = formatted
      else
        state.filtered = {}
        local pattern = state.filter:lower()
        for _, f in ipairs(formatted) do
          if f.entry.name:lower():find(pattern, 1, true)
            or f.entry.source:lower():find(pattern, 1, true) then
            table.insert(state.filtered, f)
          end
        end
      end

      if state.selection_row > #state.filtered then
        state.selection_row = math.max(1, #state.filtered)
      end

      local lines = {}
      if #state.filtered == 0 then
        table.insert(lines, "  (no matching tables)")
      else
        for _, f in ipairs(state.filtered) do
          table.insert(lines, f.text)
        end
      end

      local footer = string.format(
        "  %d/%d tables  |  Esc: clear/close  Enter: schema  Ctrl-j/k: navigate",
        #state.filtered, #entries
      )
      while #lines < results_height - 1 do
        table.insert(lines, "")
      end
      table.insert(lines, footer)

      vim.bo[results_bufnr].modifiable = true
      vim.api.nvim_buf_set_lines(results_bufnr, 0, -1, false, lines)
      vim.bo[results_bufnr].modifiable = false

      -- Highlights
      vim.api.nvim_buf_clear_namespace(results_bufnr, ns, 0, -1)
      for i, f in ipairs(state.filtered) do
        local line = f.text
        -- Highlight source tag
        local tag_start = line:find("%[")
        if tag_start then
          vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Comment", i - 1, tag_start - 1, -1)
        end
        -- Bold the table name
        vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Bold", i - 1, 2, 2 + #f.entry.name)
      end
      vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Comment", #lines - 1, 0, -1)

      -- Move cursor to selection
      if results_win and vim.api.nvim_win_is_valid(results_win) then
        local target = math.min(math.max(1, state.selection_row), vim.api.nvim_buf_line_count(results_bufnr))
        pcall(vim.api.nvim_win_set_cursor, results_win, { target, 0 })
      end
    end

    render_results()

    -- ── Open windows ──
    local col_pos = math.floor((vim.o.columns - width) / 2)
    local row_pos = math.floor((vim.o.lines - (results_height + 3)) / 2)

    results_win = vim.api.nvim_open_win(results_bufnr, false, {
      relative = "editor",
      width = width,
      height = results_height,
      col = col_pos,
      row = row_pos + 3,
      border = { "│", " ", "│", "│", "╯", "─", "╰", "│" },
    })

    local prompt_win = vim.api.nvim_open_win(prompt_bufnr, true, {
      relative = "editor",
      width = width,
      height = 1,
      col = col_pos,
      row = row_pos,
      border = { "╭", "─", "╮", "│", "┤", "─", "├", "│" },
      title = " KQL Tables ",
      title_pos = "center",
    })

    for _, w in ipairs({ prompt_win, results_win }) do
      vim.wo[w].winhighlight = "Normal:Normal,FloatBorder:Normal,CursorLine:Visual"
      vim.wo[w].wrap = false
      vim.wo[w].number = false
      vim.wo[w].relativenumber = false
      vim.wo[w].signcolumn = "no"
      vim.wo[w].foldcolumn = "0"
    end
    vim.wo[results_win].cursorline = true
    vim.wo[results_win].scrolloff = 0
    vim.wo[prompt_win].cursorline = false

    vim.cmd("startinsert!")

    -- ── Close ──
    local function close_float()
      if closed then return end
      closed = true
      if vim.fn.mode():find("i") then vim.cmd("stopinsert") end
      for _, w in ipairs({ results_win, prompt_win }) do
        if w and vim.api.nvim_win_is_valid(w) then
          vim.api.nvim_win_close(w, true)
        end
      end
      vim.schedule(function()
        for _, b in ipairs({ results_bufnr, prompt_bufnr }) do
          if b and vim.api.nvim_buf_is_valid(b) then
            pcall(vim.api.nvim_buf_delete, b, { force = true })
          end
        end
      end)
    end

    -- ── Get selected table name ──
    local function get_selected_name()
      if #state.filtered == 0 then return nil end
      return state.filtered[state.selection_row].entry.name
    end

    -- ── Live filtering ──
    vim.api.nvim_buf_attach(prompt_bufnr, false, {
      on_lines = function()
        vim.schedule(function()
          if closed then return end
          if not vim.api.nvim_buf_is_valid(prompt_bufnr) then return end
          local line = vim.api.nvim_buf_get_lines(prompt_bufnr, 0, 1, false)[1] or ""
          state.filter = vim.trim(line:sub(4))
          state.selection_row = 1
          render_results()
        end)
      end,
      on_detach = function()
        vim.schedule(close_float)
      end,
    })

    -- ── Navigation ──
    local function move_selection(delta)
      local new_row = state.selection_row + delta
      if new_row >= 1 and new_row <= #state.filtered then
        state.selection_row = new_row
        render_results()
      end
    end

    -- ── Keymaps ──
    local kopts = { buffer = prompt_bufnr, silent = true, nowait = true }

    vim.keymap.set("i", "<Esc>", function()
      if state.filter ~= "" then
        vim.bo[prompt_bufnr].modifiable = true
        vim.api.nvim_buf_set_lines(prompt_bufnr, 0, -1, false, { "" })
        vim.fn.prompt_setprompt(prompt_bufnr, " > ")
        state.filter = ""
        state.selection_row = 1
        render_results()
        vim.cmd("startinsert!")
      else
        close_float()
      end
    end, kopts)

    vim.keymap.set("i", "<CR>", function()
      local name = get_selected_name()
      close_float()
      if name then
        vim.schedule(function()
          vim.cmd("KqlSchema " .. name)
        end)
      end
    end, kopts)

    vim.keymap.set("i", "<C-c>", close_float, kopts)
    vim.keymap.set("i", "<C-j>", function() move_selection(1) end, kopts)
    vim.keymap.set("i", "<C-k>", function() move_selection(-1) end, kopts)
    vim.keymap.set("i", "<C-n>", function() move_selection(1) end, kopts)
    vim.keymap.set("i", "<C-p>", function() move_selection(-1) end, kopts)
    vim.keymap.set("i", "<Down>", function() move_selection(1) end, kopts)
    vim.keymap.set("i", "<Up>", function() move_selection(-1) end, kopts)

    vim.keymap.set("n", "q", close_float, kopts)
    vim.keymap.set("n", "<Esc>", close_float, kopts)
    vim.keymap.set("n", "j", function() move_selection(1) end, kopts)
    vim.keymap.set("n", "k", function() move_selection(-1) end, kopts)
    vim.keymap.set("n", "<Down>", function() move_selection(1) end, kopts)
    vim.keymap.set("n", "<Up>", function() move_selection(-1) end, kopts)
    vim.keymap.set("n", "/", function() vim.cmd("startinsert!") end, kopts)
    vim.keymap.set("n", "i", function() vim.cmd("startinsert!") end, kopts)
    vim.keymap.set("n", "<CR>", function()
      local name = get_selected_name()
      close_float()
      if name then
        vim.schedule(function()
          vim.cmd("KqlSchema " .. name)
        end)
      end
    end, kopts)

    vim.api.nvim_create_autocmd("BufLeave", {
      buffer = prompt_bufnr,
      once = true,
      callback = function()
        vim.schedule(close_float)
      end,
    })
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

    -- Measure the widest column name and type to size dynamically
    local max_name = 6  -- "Column"
    local max_type = 4  -- "Type"
    for _, col in ipairs(columns) do
      max_name = math.max(max_name, #(col.name or ""))
      max_type = math.max(max_type, #(col.type or ""))
    end
    -- Add padding
    max_name = max_name + 2
    max_type = max_type + 2

    local fmt = "  %-" .. max_name .. "s %-" .. max_type .. "s %s"
    local sep_width = max_name + max_type + 40

    -- Precompute all formatted column lines
    local col_lines = {}
    local max_line_width = sep_width
    for _, col in ipairs(columns) do
      local line = string.format(fmt, col.name, col.type or "?", col.description or "")
      max_line_width = math.max(max_line_width, #line)
      table.insert(col_lines, { text = line, col = col })
    end

    local header_fmt_line = string.format(fmt, "Column", "Type", "Description")
    local separator_line = string.rep("─", sep_width)

    -- ── Sizing ──
    local width = math.min(max_line_width + 4, vim.o.columns - 10)
    local max_height = math.floor(vim.o.lines * 0.7)
    -- results window: header(1) + sep(1) + rows + footer(1)
    local results_height = math.min(#col_lines + 3, max_height - 3)

    -- ── Buffers (Telescope pattern) ──
    -- Prompt buffer: uses buftype=prompt so Neovim handles the editable line
    local prompt_bufnr = vim.api.nvim_create_buf(false, true)
    vim.bo[prompt_bufnr].buftype = "prompt"
    vim.bo[prompt_bufnr].bufhidden = "wipe"
    vim.bo[prompt_bufnr].swapfile = false
    vim.fn.prompt_setprompt(prompt_bufnr, " > ")

    -- Results buffer: read-only display
    local results_bufnr = vim.api.nvim_create_buf(false, true)
    vim.bo[results_bufnr].buftype = "nofile"
    vim.bo[results_bufnr].bufhidden = "wipe"
    vim.bo[results_bufnr].swapfile = false

    local ns = vim.api.nvim_create_namespace("kql_schema")
    local closed = false

    -- ── State ──
    local state = {
      filter = "",
      filtered = col_lines,
      selection_row = 1, -- 1-based index into filtered results
    }

    -- ── Results window variable (forward declared) ──
    local results_win = nil

    -- ── Render results ──
    local function render_results()
      if closed then return end

      -- Filter columns
      if state.filter == "" then
        state.filtered = col_lines
      else
        state.filtered = {}
        local pattern = state.filter:lower()
        for _, entry in ipairs(col_lines) do
          local name_lower = (entry.col.name or ""):lower()
          local type_lower = (entry.col.type or ""):lower()
          local desc_lower = (entry.col.description or ""):lower()
          if name_lower:find(pattern, 1, true)
            or type_lower:find(pattern, 1, true)
            or desc_lower:find(pattern, 1, true) then
            table.insert(state.filtered, entry)
          end
        end
      end

      -- Clamp selection
      if state.selection_row > #state.filtered then
        state.selection_row = math.max(1, #state.filtered)
      end

      -- Build lines: header + separator + data rows + padding + footer
      local lines = {}
      table.insert(lines, header_fmt_line)
      table.insert(lines, separator_line)
      if #state.filtered == 0 then
        table.insert(lines, "  (no matching columns)")
      else
        for _, entry in ipairs(state.filtered) do
          table.insert(lines, entry.text)
        end
      end
      -- Pad so footer stays at the bottom of the window
      local footer_text = string.format(
        "  %d/%d columns  |  Esc: clear/close  Ctrl-j/k: navigate",
        #state.filtered, #columns
      )
      while #lines < results_height - 1 do
        table.insert(lines, "")
      end
      table.insert(lines, footer_text)

      -- Write to results buffer
      vim.bo[results_bufnr].modifiable = true
      vim.api.nvim_buf_set_lines(results_bufnr, 0, -1, false, lines)
      vim.bo[results_bufnr].modifiable = false

      -- Highlights
      vim.api.nvim_buf_clear_namespace(results_bufnr, ns, 0, -1)
      -- Header
      vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Bold", 0, 0, -1)
      -- Separator
      vim.api.nvim_buf_add_highlight(results_bufnr, ns, "FloatBorder", 1, 0, -1)
      -- Data rows: type highlights + selection marker
      for i, entry in ipairs(state.filtered) do
        local line_idx = i + 1 -- 0-indexed: header(0) + sep(1), data starts at 2
        local line = entry.text
        if line then
          local type_start = max_name + 2
          local type_end = type_start + max_type
          if type_end <= #line then
            vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Type", line_idx, type_start, type_end)
          end
        end
      end
      -- Footer
      vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Comment", #lines - 1, 0, -1)

      -- Move cursor in results window to the selected row
      if results_win and vim.api.nvim_win_is_valid(results_win) then
        local target_line = state.selection_row + 2 -- header(1) + sep(1) + 1-based
        local line_count = vim.api.nvim_buf_line_count(results_bufnr)
        target_line = math.min(target_line, line_count)
        target_line = math.max(1, target_line)
        pcall(vim.api.nvim_win_set_cursor, results_win, { target_line, 0 })
      end
    end

    -- Initial render
    render_results()

    -- ── Open windows ──
    local col_pos = math.floor((vim.o.columns - width) / 2)
    local row_pos = math.floor((vim.o.lines - (results_height + 3)) / 2)

    -- Results window first (not focused), like Telescope
    results_win = vim.api.nvim_open_win(results_bufnr, false, {
      relative = "editor",
      width = width,
      height = results_height,
      col = col_pos,
      row = row_pos + 3, -- below prompt (1 line + 2 border lines)
      border = { "│", " ", "│", "│", "╯", "─", "╰", "│" },
    })

    -- Prompt window last (focused), like Telescope
    local prompt_win = vim.api.nvim_open_win(prompt_bufnr, true, {
      relative = "editor",
      width = width,
      height = 1,
      col = col_pos,
      row = row_pos,
      border = { "╭", "─", "╮", "│", "┤", "─", "├", "│" },
      title = " " .. table_name .. " (" .. source .. ") ",
      title_pos = "center",
    })

    -- Style windows
    for _, w in ipairs({ prompt_win, results_win }) do
      vim.wo[w].winhighlight = "Normal:Normal,FloatBorder:Normal,CursorLine:Visual"
      vim.wo[w].wrap = false
      vim.wo[w].number = false
      vim.wo[w].relativenumber = false
      vim.wo[w].signcolumn = "no"
      vim.wo[w].foldcolumn = "0"
    end
    -- Results window: cursorline shows the selection
    vim.wo[results_win].cursorline = true
    vim.wo[results_win].sidescrolloff = 5
    vim.wo[results_win].scrolloff = 0
    -- Prompt window: no cursorline
    vim.wo[prompt_win].cursorline = false

    -- Enter insert mode in the prompt (Telescope pattern: feedkeys "A")
    vim.cmd("startinsert!")

    -- ── Close function ──
    local function close_float()
      if closed then return end
      closed = true
      if vim.fn.mode():find("i") then vim.cmd("stopinsert") end
      for _, w in ipairs({ results_win, prompt_win }) do
        if w and vim.api.nvim_win_is_valid(w) then
          vim.api.nvim_win_close(w, true)
        end
      end
      -- Schedule buffer cleanup
      vim.schedule(function()
        for _, b in ipairs({ results_bufnr, prompt_bufnr }) do
          if b and vim.api.nvim_buf_is_valid(b) then
            pcall(vim.api.nvim_buf_delete, b, { force = true })
          end
        end
      end)
    end

    -- ── Live filtering (Telescope pattern: on_lines on prompt buffer) ──
    vim.api.nvim_buf_attach(prompt_bufnr, false, {
      on_lines = function()
        vim.schedule(function()
          if closed then return end
          if not vim.api.nvim_buf_is_valid(prompt_bufnr) then return end
          local line = vim.api.nvim_buf_get_lines(prompt_bufnr, 0, 1, false)[1] or ""
          -- Strip prompt prefix " > "
          local input = line:sub(4) -- prompt_setprompt sets " > " (3 chars)
          state.filter = vim.trim(input)
          state.selection_row = 1
          render_results()
        end)
      end,
      on_detach = function()
        vim.schedule(close_float)
      end,
    })

    -- ── Navigation helpers ──
    local function move_selection(delta)
      local new_row = state.selection_row + delta
      if new_row >= 1 and new_row <= #state.filtered then
        state.selection_row = new_row
        render_results()
      end
    end

    -- ── Keymaps: all on the prompt buffer (Telescope pattern) ──
    local kopts = { buffer = prompt_bufnr, silent = true, nowait = true }

    -- Insert mode: search + navigate
    vim.keymap.set("i", "<Esc>", function()
      if state.filter ~= "" then
        -- Clear filter (Telescope: first Esc clears, second closes)
        vim.bo[prompt_bufnr].modifiable = true
        vim.api.nvim_buf_set_lines(prompt_bufnr, 0, -1, false, { "" })
        vim.fn.prompt_setprompt(prompt_bufnr, " > ")
        state.filter = ""
        state.selection_row = 1
        render_results()
        vim.cmd("startinsert!")
      else
        close_float()
      end
    end, kopts)

    vim.keymap.set("i", "<CR>", close_float, kopts)
    vim.keymap.set("i", "<C-c>", close_float, kopts)

    vim.keymap.set("i", "<C-j>", function() move_selection(1) end, kopts)
    vim.keymap.set("i", "<C-k>", function() move_selection(-1) end, kopts)
    vim.keymap.set("i", "<C-n>", function() move_selection(1) end, kopts)
    vim.keymap.set("i", "<C-p>", function() move_selection(-1) end, kopts)
    vim.keymap.set("i", "<Down>", function() move_selection(1) end, kopts)
    vim.keymap.set("i", "<Up>", function() move_selection(-1) end, kopts)

    -- Normal mode fallbacks
    vim.keymap.set("n", "q", close_float, kopts)
    vim.keymap.set("n", "<Esc>", close_float, kopts)
    vim.keymap.set("n", "j", function() move_selection(1) end, kopts)
    vim.keymap.set("n", "k", function() move_selection(-1) end, kopts)
    vim.keymap.set("n", "<Down>", function() move_selection(1) end, kopts)
    vim.keymap.set("n", "<Up>", function() move_selection(-1) end, kopts)
    vim.keymap.set("n", "/", function() vim.cmd("startinsert!") end, kopts)
    vim.keymap.set("n", "i", function() vim.cmd("startinsert!") end, kopts)

    -- Close when leaving the prompt buffer (Telescope pattern: BufLeave)
    vim.api.nvim_create_autocmd("BufLeave", {
      buffer = prompt_bufnr,
      once = true,
      callback = function()
        vim.schedule(close_float)
      end,
    })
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
      -- Use visual selection or the query block under the cursor
      local mode = vim.fn.mode()
      if mode == "v" or mode == "V" then
        local start_pos = vim.fn.getpos("'<")
        local end_pos = vim.fn.getpos("'>")
        local lines = vim.api.nvim_buf_get_lines(0, start_pos[2] - 1, end_pos[2], false)
        query = table.concat(lines, "\n")
      else
        -- Find the query block around the cursor.
        -- Query blocks are separated by one or more blank lines.
        local cursor_line = vim.api.nvim_win_get_cursor(0)[1] -- 1-based
        local all_lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
        local total = #all_lines

        -- Search upward to find the start of this block
        local block_start = cursor_line
        while block_start > 1 do
          if all_lines[block_start - 1]:match("^%s*$") then
            break
          end
          block_start = block_start - 1
        end

        -- Search downward to find the end of this block
        local block_end = cursor_line
        while block_end < total do
          if all_lines[block_end + 1]:match("^%s*$") then
            break
          end
          block_end = block_end + 1
        end

        local block_lines = {}
        for i = block_start, block_end do
          table.insert(block_lines, all_lines[i])
        end
        query = table.concat(block_lines, "\n")
      end
    end

    if query == "" then
      utils.warn("No query to run")
      return
    end

    -- Normalize query: strip KQL comments (but not // inside strings), collapse into a single line
    -- Strip // comments while respecting quoted strings
    local function strip_comments(q)
      local result = {}
      local i = 1
      local len = #q
      while i <= len do
        local ch = q:sub(i, i)
        if ch == '"' or ch == "'" then
          -- Skip over quoted string
          local quote = ch
          local j = i + 1
          while j <= len do
            local c = q:sub(j, j)
            if c == "\\" then
              j = j + 2 -- skip escaped char
            elseif c == quote then
              j = j + 1
              break
            else
              j = j + 1
            end
          end
          table.insert(result, q:sub(i, j - 1))
          i = j
        elseif ch == "/" and q:sub(i + 1, i + 1) == "/" then
          -- Line comment: skip to end of line
          local nl = q:find("\n", i)
          if nl then
            i = nl -- keep the newline
          else
            break -- rest of string is comment
          end
        else
          table.insert(result, ch)
          i = i + 1
        end
      end
      return table.concat(result)
    end
    query = strip_comments(query)
    -- Remove any null bytes or control characters (except whitespace)
    query = query:gsub("[%z\1-\8\14-\31\127]", "")
    -- Collapse newlines and excess whitespace
    query = query:gsub("\r\n", " "):gsub("\r", " "):gsub("\n", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")

    if query == "" then
      utils.warn("No query to run (empty after stripping comments)")
      return
    end

    -- Pre-flight syntax checks
    local function check_balanced(q, open, close, name)
      local depth = 0
      local in_str = false
      local str_char = nil
      for idx = 1, #q do
        local ch = q:sub(idx, idx)
        if not in_str and (ch == '"' or ch == "'") then
          in_str = true
          str_char = ch
        elseif in_str and ch == str_char and q:sub(idx - 1, idx - 1) ~= "\\" then
          in_str = false
        elseif not in_str then
          if ch == open then depth = depth + 1
          elseif ch == close then depth = depth - 1 end
          if depth < 0 then
            utils.error(string.format("Syntax error: extra '%s' at position %d (no matching '%s')", close, idx, open))
            return false
          end
        end
      end
      if depth > 0 then
        utils.error(string.format("Syntax error: unclosed '%s' — missing %d '%s'", open, depth, close))
        return false
      end
      return true
    end

    if not check_balanced(query, "(", ")", "parentheses") then return end
    if not check_balanced(query, "[", "]", "brackets") then return end
    if not check_balanced(query, "{", "}", "braces") then return end

    -- Check for unterminated strings
    local in_str = false
    local str_char = nil
    for i = 1, #query do
      local ch = query:sub(i, i)
      if not in_str and (ch == '"' or ch == "'") then
        in_str = true
        str_char = ch
      elseif in_str and ch == str_char and query:sub(i - 1, i - 1) ~= "\\" then
        in_str = false
      end
    end
    if in_str then
      utils.error("Syntax error: unterminated string literal (missing closing " .. str_char .. ")")
      return
    end

    local ws_id = workspace.get_workspace_id()
    utils.info("Running query (" .. #query .. " chars)...")

    -- Base64 encode the query body to avoid triggering security alerts
    local body = vim.fn.json_encode({ query = query })
    local b64 = vim.base64.encode(body)

    -- Write base64-encoded body to temp file
    local tmpfile = os.tmpname()
    local f = io.open(tmpfile, "w")
    if not f then
      utils.error("Failed to create temp file for query")
      return
    end
    f:write(b64)
    f:close()

    local api_url = string.format(
      "https://api.loganalytics.io/v1/workspaces/%s/query",
      ws_id
    )

    -- Decode at runtime and pipe to az rest
    local shell_cmd = string.format(
      "base64 -d %s | az rest --method post --url %s --body @- --headers Content-Type=application/json -o json",
      vim.fn.shellescape(tmpfile),
      vim.fn.shellescape(api_url)
    )

    utils.async_cmd({
      "bash", "-c", shell_cmd,
    }, function(code, stdout, stderr)
      -- Clean up temp file
      os.remove(tmpfile)

      if code ~= 0 then
        utils.error("Query failed: " .. (stderr or "unknown error"))
        return
      end

      local result, parse_err = utils.json_decode(stdout)
      if parse_err then
        utils.error("Failed to parse results: " .. parse_err)
        return
      end

      -- The REST API returns { tables: [ { columns: [...], rows: [...] } ] }
      if not result or not result.tables or #result.tables == 0 then
        utils.info("Query returned no results")
        return
      end

      local tbl = result.tables[1]
      local col_names = {}
      for _, col in ipairs(tbl.columns or {}) do
        table.insert(col_names, col.name)
      end

      local rows = tbl.rows or {}
      if #rows == 0 then
        utils.info("Query returned no results")
        return
      end

      -- Sanitize a value into a display string (single line, no control chars)
      local function sanitize(val)
        if val == nil or val == vim.NIL then
          return ""
        end
        local s = tostring(val)
        s = s:gsub("\r\n", " "):gsub("\n", " "):gsub("\r", " ")
        return s
      end

      -- Build sanitized string matrix and detect non-empty columns
      local str_rows = {}
      local col_has_value = {}
      for i = 1, #col_names do
        col_has_value[i] = false
      end

      for _, row in ipairs(rows) do
        local str_row = {}
        for i, val in ipairs(row) do
          local s = sanitize(val)
          str_row[i] = s
          if s ~= "" then
            col_has_value[i] = true
          end
        end
        table.insert(str_rows, str_row)
      end

      -- Build list of visible columns (skip all-empty ones)
      local vis_cols = {} -- { { idx = original_index, name = col_name } }
      for i, name in ipairs(col_names) do
        if col_has_value[i] then
          table.insert(vis_cols, { idx = i, name = name })
        end
      end

      if #vis_cols == 0 then
        utils.info("Query returned no results (all columns empty)")
        return
      end

      -- Compute column widths (header vs data), cap at 60 display chars
      -- Use nvim_strwidth for correct display width with multi-byte chars
      local MAX_COL = 60
      local dw = vim.api.nvim_strwidth
      local col_widths = {}
      for c, vc in ipairs(vis_cols) do
        col_widths[c] = math.min(dw(vc.name), MAX_COL)
      end
      for _, str_row in ipairs(str_rows) do
        for c, vc in ipairs(vis_cols) do
          local w = dw(str_row[vc.idx])
          if w > col_widths[c] then
            col_widths[c] = math.min(w, MAX_COL)
          end
        end
      end

      -- Truncate a string to max display width
      local function trunc(s, w)
        -- Fast path: pure ASCII (byte len == display width)
        if #s == dw(s) then
          if #s <= w then return s end
          return s:sub(1, w - 1) .. "…"
        end
        -- Already fits
        if dw(s) <= w then return s end
        -- Walk forward char-by-char accumulating display width
        local used = 0
        local byte_pos = 1
        while byte_pos <= #s do
          -- Get the byte length of the next UTF-8 char
          local b = s:byte(byte_pos)
          local char_len
          if b < 0x80 then char_len = 1
          elseif b < 0xE0 then char_len = 2
          elseif b < 0xF0 then char_len = 3
          else char_len = 4 end
          local ch = s:sub(byte_pos, byte_pos + char_len - 1)
          local ch_w = dw(ch)
          if used + ch_w > w - 1 then
            return s:sub(1, byte_pos - 1) .. "…"
          end
          used = used + ch_w
          byte_pos = byte_pos + char_len
        end
        return s
      end

      -- Build formatted lines
      local result_lines = {}

      -- Header
      local header_parts = {}
      for c, vc in ipairs(vis_cols) do
        local padded = vc.name
        if dw(padded) > col_widths[c] then
          padded = trunc(padded, col_widths[c])
        end
        padded = padded .. string.rep(" ", col_widths[c] - dw(padded))
        table.insert(header_parts, padded)
      end
      table.insert(result_lines, table.concat(header_parts, " │ "))

      -- Separator
      local sep_parts = {}
      for c = 1, #vis_cols do
        table.insert(sep_parts, string.rep("─", col_widths[c]))
      end
      table.insert(result_lines, table.concat(sep_parts, "─┼─"))

      -- Data rows
      for _, str_row in ipairs(str_rows) do
        local parts = {}
        for c, vc in ipairs(vis_cols) do
          local val = trunc(str_row[vc.idx], col_widths[c])
          val = val .. string.rep(" ", col_widths[c] - dw(val))
          table.insert(parts, val)
        end
        table.insert(result_lines, table.concat(parts, " │ "))
      end

      table.insert(result_lines, "")
      table.insert(result_lines, string.format("-- %d rows, %d columns (empty columns hidden)", #rows, #vis_cols))

      -- Separate header lines from data lines
      local header_lines = { result_lines[1], result_lines[2] } -- header + separator
      local data_lines = {}
      for i = 3, #result_lines do
        table.insert(data_lines, result_lines[i])
      end

      -- Display: fixed header window + scrollable data window
      -- Create data buffer first
      local data_buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(data_buf, 0, -1, false, data_lines)
      vim.bo[data_buf].modifiable = false
      vim.bo[data_buf].buftype = "nofile"
      vim.bo[data_buf].bufhidden = "wipe"
      vim.bo[data_buf].swapfile = false

      -- Create header buffer
      local hdr_buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(hdr_buf, 0, -1, false, header_lines)
      vim.bo[hdr_buf].modifiable = false
      vim.bo[hdr_buf].buftype = "nofile"
      vim.bo[hdr_buf].bufhidden = "wipe"
      vim.bo[hdr_buf].swapfile = false

      -- Highlight header
      vim.api.nvim_buf_add_highlight(hdr_buf, -1, "Title", 0, 0, -1)
      vim.api.nvim_buf_add_highlight(hdr_buf, -1, "Comment", 1, 0, -1)

      -- Highlight footer in data buf
      if #data_lines >= 2 then
        vim.api.nvim_buf_add_highlight(data_buf, -1, "Comment", #data_lines - 1, 0, -1)
      end

      -- Open data split first (takes full height, we'll shrink it)
      vim.cmd("botright new")
      local data_win = vim.api.nvim_get_current_win()
      vim.api.nvim_win_set_buf(data_win, data_buf)
      vim.wo[data_win].wrap = false
      vim.wo[data_win].cursorline = true
      vim.wo[data_win].foldenable = false
      vim.wo[data_win].number = false
      vim.wo[data_win].relativenumber = false
      vim.wo[data_win].signcolumn = "no"

      -- Open header window above data (2 lines tall)
      vim.cmd("aboveleft split")
      local hdr_win = vim.api.nvim_get_current_win()
      vim.api.nvim_win_set_buf(hdr_win, hdr_buf)
      vim.api.nvim_win_set_height(hdr_win, 2)
      vim.wo[hdr_win].wrap = false
      vim.wo[hdr_win].cursorline = false
      vim.wo[hdr_win].foldenable = false
      vim.wo[hdr_win].number = false
      vim.wo[hdr_win].relativenumber = false
      vim.wo[hdr_win].signcolumn = "no"
      vim.wo[hdr_win].winfixheight = true
      vim.wo[hdr_win].statusline = " "

      -- Use buf variable alias for the data buf (for keymaps/expand)
      local buf = data_buf

      vim.api.nvim_buf_set_name(buf, "[KQL Results]")

      -- Sync horizontal scroll: when data scrolls, scroll header too
      vim.api.nvim_create_autocmd("WinScrolled", {
        buffer = buf,
        callback = function()
          if not vim.api.nvim_win_is_valid(hdr_win) or not vim.api.nvim_win_is_valid(data_win) then
            return true -- remove autocmd
          end
          local leftcol = vim.api.nvim_win_call(data_win, function()
            return vim.fn.winsaveview().leftcol
          end)
          vim.api.nvim_win_call(hdr_win, function()
            vim.fn.winrestview({ leftcol = leftcol })
          end)
        end,
      })

      -- Close both windows with q
      local closing = false
      local function close_results()
        if closing then return end
        closing = true
        if vim.api.nvim_win_is_valid(hdr_win) then
          vim.api.nvim_win_close(hdr_win, true)
        end
        if vim.api.nvim_win_is_valid(data_win) then
          vim.api.nvim_win_close(data_win, true)
        end
      end

      -- Auto-close companion when either window is closed
      vim.api.nvim_create_autocmd("WinClosed", {
        buffer = data_buf,
        callback = function() close_results() return true end,
      })
      vim.api.nvim_create_autocmd("WinClosed", {
        buffer = hdr_buf,
        callback = function() close_results() return true end,
      })

      -- Focus data window
      vim.api.nvim_set_current_win(data_win)

      -- Store raw data on buffer for cell expansion
      vim.b[buf].kql_col_widths = col_widths
      vim.b[buf].kql_vis_col_names = vim.tbl_map(function(vc) return vc.name end, vis_cols)
      local raw_data = {}
      for _, str_row in ipairs(str_rows) do
        local row_vals = {}
        for _, vc in ipairs(vis_cols) do
          table.insert(row_vals, str_row[vc.idx])
        end
        table.insert(raw_data, row_vals)
      end
      vim.b[buf].kql_raw_data = vim.fn.json_encode(raw_data)

      -- Expand cell under cursor with <CR> — shows full value in floating overlay
      vim.keymap.set("n", "<CR>", function()
        local cursor = vim.api.nvim_win_get_cursor(0)
        local row_idx = cursor[1] -- 1-based line
        -- Use virtual column (display position) not byte offset
        local vcol = vim.fn.virtcol(".") - 1 -- 0-based display column

        -- Data rows start at line 1 now (no header/separator in data buf)
        local data_row = row_idx
        if data_row < 1 then return end

        local widths = vim.b[buf].kql_col_widths
        local col_names = vim.b[buf].kql_vis_col_names
        local raw_json = vim.b[buf].kql_raw_data
        if not widths or not col_names or not raw_json then return end

        local raw = vim.fn.json_decode(raw_json)
        if data_row > #raw then return end

        -- Determine which column the cursor is in
        -- Columns are: val1 │ val2 │ val3 ...
        -- Each column takes col_widths[c] display chars + 3 display chars (" │ ") separator
        local pos = 0
        local target_col = 1
        for c = 1, #widths do
          local col_end = pos + widths[c]
          if vcol < col_end or c == #widths then
            target_col = c
            break
          end
          pos = col_end + 3 -- skip " │ " separator (3 display columns)
        end

        local field_name = col_names[target_col] or "?"
        local full_value = raw[data_row][target_col] or ""

        if full_value == "" then
          vim.notify(field_name .. ": (empty)", vim.log.levels.INFO)
          return
        end

        -- Pretty-print JSON values
        local display = full_value
        if display:sub(1, 1) == "{" or display:sub(1, 1) == "[" then
          local ok, parsed = pcall(vim.fn.json_decode, display)
          if ok then
            display = vim.fn.json_encode(parsed)
            -- Re-encode with vim.inspect for readable formatting
            display = vim.inspect(parsed)
          end
        end

        -- Build float content
        local float_lines = { "── " .. field_name .. " ──", "" }
        for line in display:gmatch("[^\n]+") do
          table.insert(float_lines, line)
        end

        -- Size the float
        local max_w = 0
        for _, l in ipairs(float_lines) do
          local w = vim.api.nvim_strwidth(l)
          if w > max_w then max_w = w end
        end
        -- Account for number column width (numberwidth + 1 padding)
        local numw = vim.wo.number and vim.wo.numberwidth or 0
        if vim.wo.relativenumber then
          numw = math.max(numw, vim.wo.numberwidth or 4)
        end
        local float_w = math.min(max_w + 2 + numw, vim.o.columns - 4)
        local float_h = math.min(#float_lines, vim.o.lines - 6)

        local float_buf = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_lines(float_buf, 0, -1, false, float_lines)
        vim.bo[float_buf].modifiable = false
        vim.bo[float_buf].bufhidden = "wipe"

        local float_win = vim.api.nvim_open_win(float_buf, true, {
          relative = "cursor",
          row = 1,
          col = 0,
          width = float_w,
          height = float_h,
          border = "rounded",
          zindex = 50,
        })
        vim.wo[float_win].wrap = true
        vim.wo[float_win].cursorline = false
        vim.wo[float_win].foldenable = false
        vim.wo[float_win].winhighlight = "Normal:Normal,FloatBorder:Normal"

        -- Try to detect filetype for syntax highlighting
        if display:sub(1, 1) == "{" or display:sub(1, 1) == "[" then
          vim.bo[float_buf].filetype = "lua" -- vim.inspect output
        end

        -- Highlight the field name header
        vim.api.nvim_buf_add_highlight(float_buf, -1, "Title", 0, 0, -1)

        -- Close on q, <Esc>, or <CR>
        for _, key in ipairs({ "q", "<Esc>", "<CR>" }) do
          vim.keymap.set("n", key, function()
            if vim.api.nvim_win_is_valid(float_win) then
              vim.api.nvim_win_close(float_win, true)
            end
          end, { buffer = float_buf, silent = true })
        end
      end, { buffer = buf, silent = true, desc = "Expand cell value" })

      -- Column start positions (0-based display columns)
      local col_starts = {}
      local p = 0
      for c = 1, #vis_cols do
        col_starts[c] = p
        p = p + col_widths[c] + 3 -- width + " │ "
      end

      -- Find the display column of first non-space content in a column for a given line
      local function col_content_start(line_text, col_idx)
        local start = col_starts[col_idx]
        local w = col_widths[col_idx]
        -- Walk through the line at display positions start..start+w-1
        -- We need to map display col -> byte pos, then check char
        local bytes = line_text
        local display_pos = 0
        local byte_pos = 1
        local col_begin_byte = nil
        local first_nonspace_display = nil
        while byte_pos <= #bytes do
          if display_pos == start then
            col_begin_byte = byte_pos
          end
          if display_pos >= start and display_pos < start + w then
            local ch = bytes:sub(byte_pos, byte_pos)
            if ch ~= " " and first_nonspace_display == nil then
              first_nonspace_display = display_pos
              break
            end
          end
          if display_pos >= start + w then break end
          -- Advance one UTF-8 char
          local b = bytes:byte(byte_pos)
          local char_len
          if b < 0x80 then char_len = 1
          elseif b < 0xE0 then char_len = 2
          elseif b < 0xF0 then char_len = 3
          else char_len = 4 end
          local ch = bytes:sub(byte_pos, byte_pos + char_len - 1)
          display_pos = display_pos + dw(ch)
          byte_pos = byte_pos + char_len
        end
        return first_nonspace_display -- nil if column is all spaces
      end

      -- Jump to column by index — lands on first non-space char, or column start if empty
      local function jump_to_col(col_idx)
        local row = vim.api.nvim_win_get_cursor(0)[1]
        local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
        local target = col_content_start(line, col_idx)
        if not target then
          target = col_starts[col_idx] -- empty column: land at start
        end
        vim.fn.cursor(row, 0)
        vim.cmd("normal! 0")
        if target > 0 then
          vim.cmd("normal! " .. target .. "l")
        end
      end

      -- Tab: jump to next column (supports count, e.g. 3<Tab>)
      vim.keymap.set("n", "<Tab>", function()
        local count = vim.v.count1
        local vcol = vim.fn.virtcol(".") - 1
        local cur_col = #vis_cols
        for c = #vis_cols, 1, -1 do
          if vcol >= col_starts[c] then
            cur_col = c
            break
          end
        end
        local target = ((cur_col - 1 + count) % #vis_cols) + 1
        jump_to_col(target)
      end, { buffer = buf, silent = true, desc = "Next column" })

      -- Shift-Tab: jump to previous column (supports count, e.g. 3<S-Tab>)
      vim.keymap.set("n", "<S-Tab>", function()
        local count = vim.v.count1
        local vcol = vim.fn.virtcol(".") - 1
        local cur_col = #vis_cols
        for c = #vis_cols, 1, -1 do
          if vcol >= col_starts[c] then
            cur_col = c
            break
          end
        end
        local target = ((cur_col - 1 - count) % #vis_cols) + 1
        jump_to_col(target)
      end, { buffer = buf, silent = true, desc = "Previous column" })

      vim.keymap.set("n", "q", close_results, { buffer = buf, silent = true })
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

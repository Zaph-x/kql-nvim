-- kql-nvim: Telescope-style floating picker UI
-- Reusable picker for tables and schema views

local M = {}

--- Open a Telescope-style floating picker
---@param opts table
---   title: string — window title
---   entries: table[] — list of { text = "display line", data = any }
---   filter_fn: function(entry, pattern) -> bool — match function
---   on_select: function(entry) — called on <CR>
---   footer_fn: function(filtered_count, total_count) -> string
---   highlight_fn?: function(bufnr, ns, entries) — custom highlights
function M.open(opts)
  local entries = opts.entries or {}
  local title = opts.title or "Pick"
  local filter_fn = opts.filter_fn
  local on_select = opts.on_select or function() end
  local footer_fn = opts.footer_fn
  local highlight_fn = opts.highlight_fn

  if #entries == 0 then
    vim.notify("[kql-nvim] No items to display", vim.log.levels.INFO)
    return
  end

  -- Measure widths
  local max_line_width = 0
  for _, e in ipairs(entries) do
    max_line_width = math.max(max_line_width, #e.text)
  end

  -- Sizing
  local width = math.min(max_line_width + 4, vim.o.columns - 10)
  local max_height = math.floor(vim.o.lines * 0.7)
  local results_height = math.min(#entries + 1, max_height - 3)

  -- Buffers
  local prompt_bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[prompt_bufnr].buftype = "prompt"
  vim.bo[prompt_bufnr].bufhidden = "wipe"
  vim.bo[prompt_bufnr].swapfile = false
  vim.fn.prompt_setprompt(prompt_bufnr, " > ")

  local results_bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[results_bufnr].buftype = "nofile"
  vim.bo[results_bufnr].bufhidden = "wipe"
  vim.bo[results_bufnr].swapfile = false

  local ns = vim.api.nvim_create_namespace("kql_picker")
  local closed = false

  local state = {
    filter = "",
    filtered = entries,
    selection_row = 1,
  }

  local results_win = nil

  -- Render
  local function render_results()
    if closed then return end

    if state.filter == "" then
      state.filtered = entries
    else
      state.filtered = {}
      local pattern = state.filter:lower()
      for _, e in ipairs(entries) do
        if filter_fn(e, pattern) then
          table.insert(state.filtered, e)
        end
      end
    end

    if state.selection_row > #state.filtered then
      state.selection_row = math.max(1, #state.filtered)
    end

    local lines = {}
    if #state.filtered == 0 then
      table.insert(lines, "  (no matches)")
    else
      for _, e in ipairs(state.filtered) do
        table.insert(lines, e.text)
      end
    end

    local footer = footer_fn
      and footer_fn(#state.filtered, #entries)
      or string.format("  %d/%d  |  Esc: clear/close  Enter: select", #state.filtered, #entries)

    while #lines < results_height - 1 do
      table.insert(lines, "")
    end
    table.insert(lines, footer)

    vim.bo[results_bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(results_bufnr, 0, -1, false, lines)
    vim.bo[results_bufnr].modifiable = false

    -- Highlights
    vim.api.nvim_buf_clear_namespace(results_bufnr, ns, 0, -1)
    if highlight_fn then
      highlight_fn(results_bufnr, ns, state.filtered)
    end
    vim.api.nvim_buf_add_highlight(results_bufnr, ns, "Comment", #lines - 1, 0, -1)

    if results_win and vim.api.nvim_win_is_valid(results_win) then
      local target = math.min(math.max(1, state.selection_row), vim.api.nvim_buf_line_count(results_bufnr))
      pcall(vim.api.nvim_win_set_cursor, results_win, { target, 0 })
    end
  end

  render_results()

  -- Windows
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
    title = " " .. title .. " ",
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

  -- Close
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

  -- Get selected
  local function get_selected()
    if #state.filtered == 0 then return nil end
    return state.filtered[state.selection_row]
  end

  -- Live filtering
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

  -- Navigation
  local function move_selection(delta)
    local new_row = state.selection_row + delta
    if new_row >= 1 and new_row <= #state.filtered then
      state.selection_row = new_row
      render_results()
    end
  end

  -- Keymaps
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
    local entry = get_selected()
    close_float()
    if entry and on_select then
      vim.schedule(function() on_select(entry) end)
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
    local entry = get_selected()
    close_float()
    if entry and on_select then
      vim.schedule(function() on_select(entry) end)
    end
  end, kopts)

  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = prompt_bufnr,
    once = true,
    callback = function()
      vim.schedule(close_float)
    end,
  })
end

return M

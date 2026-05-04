-- kql-nvim: Query results display
-- Sticky header, cell expand, column navigation

local M = {}

--- Display query results in a split with sticky header
---@param col_names string[] Column names from the API
---@param rows table[][] Raw row data from the API
function M.show(col_names, rows)
  local dw = vim.api.nvim_strwidth

  -- Sanitize a value into a display string
  local function sanitize(val)
    if val == nil or val == vim.NIL then return "" end
    local s = tostring(val)
    s = s:gsub("\r\n", " "):gsub("\n", " "):gsub("\r", " ")
    return s
  end

  -- Build sanitized string matrix and detect non-empty columns
  local str_rows = {}
  local col_has_value = {}
  for i = 1, #col_names do col_has_value[i] = false end

  for _, row in ipairs(rows) do
    local str_row = {}
    for i, val in ipairs(row) do
      local s = sanitize(val)
      str_row[i] = s
      if s ~= "" then col_has_value[i] = true end
    end
    table.insert(str_rows, str_row)
  end

  -- Build list of visible columns (skip all-empty ones)
  local vis_cols = {}
  for i, name in ipairs(col_names) do
    if col_has_value[i] then
      table.insert(vis_cols, { idx = i, name = name })
    end
  end

  if #vis_cols == 0 then
    vim.notify("[kql-nvim] Query returned no results (all columns empty)", vim.log.levels.INFO)
    return
  end

  -- Compute column widths, cap at 60 display chars
  local MAX_COL = 60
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
    if #s == dw(s) then
      if #s <= w then return s end
      return s:sub(1, w - 1) .. "…"
    end
    if dw(s) <= w then return s end
    local used = 0
    local byte_pos = 1
    while byte_pos <= #s do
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
  -- Header
  local header_parts = {}
  for c, vc in ipairs(vis_cols) do
    local padded = vc.name
    if dw(padded) > col_widths[c] then padded = trunc(padded, col_widths[c]) end
    padded = padded .. string.rep(" ", col_widths[c] - dw(padded))
    table.insert(header_parts, padded)
  end
  local header_line = table.concat(header_parts, " │ ")

  -- Separator
  local sep_parts = {}
  for c = 1, #vis_cols do
    table.insert(sep_parts, string.rep("─", col_widths[c]))
  end
  local sep_line = table.concat(sep_parts, "─┼─")

  -- Data rows
  local data_lines = {}
  for _, str_row in ipairs(str_rows) do
    local parts = {}
    for c, vc in ipairs(vis_cols) do
      local val = trunc(str_row[vc.idx], col_widths[c])
      val = val .. string.rep(" ", col_widths[c] - dw(val))
      table.insert(parts, val)
    end
    table.insert(data_lines, table.concat(parts, " │ "))
  end
  table.insert(data_lines, "")
  table.insert(data_lines, string.format("-- %d rows, %d columns (empty columns hidden)", #rows, #vis_cols))

  local header_lines = { header_line, sep_line }

  -- Create data buffer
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

  -- Open data split (use split, not new, to avoid orphaned empty buffer in tabline)
  vim.cmd("botright split")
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

  vim.api.nvim_buf_set_name(data_buf, "[KQL Results]")

  -- Sync horizontal scroll
  vim.api.nvim_create_autocmd("WinScrolled", {
    buffer = data_buf,
    callback = function()
      if not vim.api.nvim_win_is_valid(hdr_win) or not vim.api.nvim_win_is_valid(data_win) then
        return true
      end
      local leftcol = vim.api.nvim_win_call(data_win, function()
        return vim.fn.winsaveview().leftcol
      end)
      vim.api.nvim_win_call(hdr_win, function()
        vim.fn.winrestview({ leftcol = leftcol })
      end)
    end,
  })

  -- Close both windows
  local closing = false
  local function close_results()
    if closing then return end
    closing = true
    if vim.api.nvim_win_is_valid(hdr_win) then vim.api.nvim_win_close(hdr_win, true) end
    if vim.api.nvim_win_is_valid(data_win) then vim.api.nvim_win_close(data_win, true) end
  end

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

  -- Store raw data for cell expansion
  vim.b[data_buf].kql_col_widths = col_widths
  vim.b[data_buf].kql_vis_col_names = vim.tbl_map(function(vc) return vc.name end, vis_cols)
  local raw_data = {}
  for _, str_row in ipairs(str_rows) do
    local row_vals = {}
    for _, vc in ipairs(vis_cols) do
      table.insert(row_vals, str_row[vc.idx])
    end
    table.insert(raw_data, row_vals)
  end
  vim.b[data_buf].kql_raw_data = vim.fn.json_encode(raw_data)

  -- ── Cell expand with <CR> ──
  vim.keymap.set("n", "<CR>", function()
    local row_idx = vim.api.nvim_win_get_cursor(0)[1]
    local vcol = vim.fn.virtcol(".") - 1

    local data_row = row_idx
    if data_row < 1 then return end

    local widths = vim.b[data_buf].kql_col_widths
    local cnames = vim.b[data_buf].kql_vis_col_names
    local raw_json = vim.b[data_buf].kql_raw_data
    if not widths or not cnames or not raw_json then return end

    local raw = vim.fn.json_decode(raw_json)
    if data_row > #raw then return end

    -- Find column under cursor
    local pos = 0
    local target_col = 1
    for c = 1, #widths do
      local col_end = pos + widths[c]
      if vcol < col_end or c == #widths then
        target_col = c
        break
      end
      pos = col_end + 3
    end

    local field_name = cnames[target_col] or "?"
    local full_value = raw[data_row][target_col] or ""

    if full_value == "" then
      vim.notify(field_name .. ": (empty)", vim.log.levels.INFO)
      return
    end

    -- Pretty-print JSON values
    local display = full_value
    if display:sub(1, 1) == "{" or display:sub(1, 1) == "[" then
      local ok, parsed = pcall(vim.fn.json_decode, display)
      if ok then display = vim.inspect(parsed) end
    end

    -- Build float content
    local float_lines = { "── " .. field_name .. " ──", "" }
    for line in display:gmatch("[^\n]+") do
      table.insert(float_lines, line)
    end

    -- Size the float
    local max_w = 0
    for _, l in ipairs(float_lines) do
      local w = dw(l)
      if w > max_w then max_w = w end
    end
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
      row = 1, col = 0,
      width = float_w, height = float_h,
      border = "rounded",
      zindex = 50,
    })
    vim.wo[float_win].wrap = true
    vim.wo[float_win].cursorline = false
    vim.wo[float_win].foldenable = false
    vim.wo[float_win].winhighlight = "Normal:Normal,FloatBorder:Normal"

    if display:sub(1, 1) == "{" or display:sub(1, 1) == "[" then
      vim.bo[float_buf].filetype = "lua"
    end

    vim.api.nvim_buf_add_highlight(float_buf, -1, "Title", 0, 0, -1)

    for _, key in ipairs({ "q", "<Esc>", "<CR>" }) do
      vim.keymap.set("n", key, function()
        if vim.api.nvim_win_is_valid(float_win) then
          vim.api.nvim_win_close(float_win, true)
        end
      end, { buffer = float_buf, silent = true })
    end
  end, { buffer = data_buf, silent = true, desc = "Expand cell value" })

  -- ── Column navigation ──
  local col_starts = {}
  local p = 0
  for c = 1, #vis_cols do
    col_starts[c] = p
    p = p + col_widths[c] + 3
  end

  local function col_content_start(line_text, col_idx)
    local start = col_starts[col_idx]
    local w = col_widths[col_idx]
    local display_pos = 0
    local byte_pos = 1
    while byte_pos <= #line_text do
      if display_pos >= start and display_pos < start + w then
        local ch = line_text:sub(byte_pos, byte_pos)
        if ch ~= " " then return display_pos end
      end
      if display_pos >= start + w then break end
      local b = line_text:byte(byte_pos)
      local char_len
      if b < 0x80 then char_len = 1
      elseif b < 0xE0 then char_len = 2
      elseif b < 0xF0 then char_len = 3
      else char_len = 4 end
      local ch = line_text:sub(byte_pos, byte_pos + char_len - 1)
      display_pos = display_pos + dw(ch)
      byte_pos = byte_pos + char_len
    end
    return nil
  end

  local function jump_to_col(col_idx)
    local row = vim.api.nvim_win_get_cursor(0)[1]
    local line = vim.api.nvim_buf_get_lines(data_buf, row - 1, row, false)[1] or ""
    local target = col_content_start(line, col_idx) or col_starts[col_idx]
    vim.fn.cursor(row, 0)
    vim.cmd("normal! 0")
    if target > 0 then vim.cmd("normal! " .. target .. "l") end
  end

  -- Tab / Shift-Tab with count support
  vim.keymap.set("n", "<Tab>", function()
    local count = vim.v.count1
    local vcol = vim.fn.virtcol(".") - 1
    local cur_col = #vis_cols
    for c = #vis_cols, 1, -1 do
      if vcol >= col_starts[c] then cur_col = c; break end
    end
    jump_to_col(((cur_col - 1 + count) % #vis_cols) + 1)
  end, { buffer = data_buf, silent = true, desc = "Next column" })

  vim.keymap.set("n", "<S-Tab>", function()
    local count = vim.v.count1
    local vcol = vim.fn.virtcol(".") - 1
    local cur_col = #vis_cols
    for c = #vis_cols, 1, -1 do
      if vcol >= col_starts[c] then cur_col = c; break end
    end
    jump_to_col(((cur_col - 1 - count) % #vis_cols) + 1)
  end, { buffer = data_buf, silent = true, desc = "Previous column" })

  vim.keymap.set("n", "q", close_results, { buffer = data_buf, silent = true })
end

return M

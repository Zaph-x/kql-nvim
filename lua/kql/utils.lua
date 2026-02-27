-- Utility functions for kql-nvim
local M = {}

--- Log a message at a given level
---@param msg string
---@param level integer vim.log.levels.*
function M.log(msg, level)
  vim.notify("[kql-nvim] " .. msg, level or vim.log.levels.INFO)
end

--- Log an info message
---@param msg string
function M.info(msg)
  M.log(msg, vim.log.levels.INFO)
end

--- Log a warning message
---@param msg string
function M.warn(msg)
  M.log(msg, vim.log.levels.WARN)
end

--- Log an error message
---@param msg string
function M.error(msg)
  M.log(msg, vim.log.levels.ERROR)
end

--- Run a shell command asynchronously and call callback with result
---@param cmd string[] command and arguments
---@param callback fun(code: integer, stdout: string, stderr: string)
function M.async_cmd(cmd, callback)
  local stdout_chunks = {}
  local stderr_chunks = {}

  local stdout = vim.loop.new_pipe(false)
  local stderr = vim.loop.new_pipe(false)

  local handle
  handle = vim.loop.spawn(cmd[1], {
    args = vim.list_slice(cmd, 2),
    stdio = { nil, stdout, stderr },
  }, function(code, _signal)
    stdout:read_stop()
    stderr:read_stop()
    stdout:close()
    stderr:close()
    if handle then
      handle:close()
    end
    vim.schedule(function()
      callback(code, table.concat(stdout_chunks), table.concat(stderr_chunks))
    end)
  end)

  if not handle then
    vim.schedule(function()
      callback(-1, "", "Failed to spawn: " .. cmd[1])
    end)
    return
  end

  stdout:read_start(function(err, data)
    if err then
      return
    end
    if data then
      table.insert(stdout_chunks, data)
    end
  end)

  stderr:read_start(function(err, data)
    if err then
      return
    end
    if data then
      table.insert(stderr_chunks, data)
    end
  end)
end

--- Run a shell command synchronously and return stdout
---@param cmd string[] command and arguments
---@param timeout? integer timeout in ms (default 15000)
---@return string|nil stdout, string|nil error
function M.sync_cmd(cmd, timeout)
  timeout = timeout or 15000
  local result = vim.system(cmd, { text = true }):wait(timeout)
  if result.code ~= 0 then
    return nil, (result.stderr or "Command failed with code " .. result.code)
  end
  return result.stdout, nil
end

--- Parse JSON string safely
---@param str string
---@return table|nil parsed, string|nil error
function M.json_decode(str)
  local ok, result = pcall(vim.json.decode, str)
  if ok then
    return result, nil
  end
  return nil, tostring(result)
end

--- Check if a command is available in PATH
---@param cmd string
---@return boolean
function M.command_exists(cmd)
  return vim.fn.executable(cmd) == 1
end

--- Get the word under/before cursor (for completion context)
---@return string word, integer start_col (0-indexed)
function M.get_word_before_cursor()
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2] -- 0-indexed byte offset
  local before = line:sub(1, col)

  -- Match word characters (including hyphens for operators like mv-expand)
  local word = before:match("[%w_%-]*$") or ""
  local start_col = col - #word
  return word, start_col
end

--- Get the text of the current line up to the cursor
---@return string
function M.get_line_before_cursor()
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2]
  return line:sub(1, col)
end

--- Get the full text of the current buffer
---@return string
function M.get_buffer_text()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  return table.concat(lines, "\n")
end

--- Determine the "context" of the cursor position for smarter completions
--- Returns a table with context type and relevant info
---@return table context { type = string, table_name? = string }
function M.get_completion_context()
  local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local cursor_line = cursor[1] -- 1-indexed
  local cursor_col = cursor[2]  -- 0-indexed

  -- Build the text up to cursor position
  local text_parts = {}
  for i = 1, cursor_line - 1 do
    table.insert(text_parts, lines[i])
  end
  if lines[cursor_line] then
    table.insert(text_parts, lines[cursor_line]:sub(1, cursor_col))
  end
  local text = table.concat(text_parts, "\n")

  -- Remove comments and strings for analysis
  local cleaned = text:gsub("//[^\n]*", ""):gsub("/%*.-%*/", "")

  -- Check if we're right after a pipe (suggesting tabular operators)
  local after_pipe = cleaned:match("|%s*[%w_%-]*$")
  if after_pipe then
    return { type = "operator" }
  end

  -- Check if we're after "| render" (suggesting chart types)
  if cleaned:match("|%s*render%s+[%w]*$") then
    return { type = "render" }
  end

  -- Check if we're after "summarize ... by" or in a summarize context
  if cleaned:match("|%s*summarize%s+.*$") then
    return { type = "aggregation" }
  end

  -- Check if we're after a table name and pipe (suggesting columns)
  -- Walk backwards through pipes to find the source table
  local table_name = M.find_source_table(cleaned)
  if table_name then
    -- Check if we're in a position where column names make sense
    local last_operator = cleaned:match("|%s*(%w[%w-]*)%s+")
    if last_operator then
      local col_operators = {
        where = true, project = true, extend = true,
        summarize = true, sort = true, order = true,
        ["project-away"] = true, ["project-keep"] = true,
        ["project-rename"] = true, ["project-reorder"] = true,
      }
      if col_operators[last_operator] then
        return { type = "column", table_name = table_name }
      end
    end
  end

  -- Check if at start of line or statement (suggesting table names)
  local trimmed = cleaned:match("[^\n]*$") or ""
  trimmed = trimmed:match("^%s*(.-)%s*$")
  if trimmed == "" or trimmed:match("^let%s+%w+%s*=%s*$") then
    return { type = "table" }
  end

  -- Check if we're after "join ... (" suggesting tables
  if cleaned:match("join%s+[^|]*%(%s*$") or cleaned:match("join%s+%w*$") then
    return { type = "table" }
  end

  -- Check if we're after "union" suggesting tables
  if cleaned:match("union%s+[%w,_ ]*$") then
    return { type = "table" }
  end

  -- Default: suggest everything
  return { type = "general", table_name = table_name }
end

--- Walk the query backwards to find the source table name
---@param text string query text up to cursor
---@return string|nil table_name
function M.find_source_table(text)
  -- Split by pipes and find the first segment (should contain table reference)
  -- Handle multi-line: normalize to single line
  local normalized = text:gsub("\n", " ")

  -- Look for let bindings: let T = TableName; T | ...
  -- For now, find the first identifier that looks like a table name
  -- A table name appears at the start of a query expression (after let = or at beginning)

  -- Try to find: TableName | ... (the very first table reference)
  local first_table = normalized:match("^%s*(%u[%w_]+)%s*[|\n]")
  if first_table then
    return first_table
  end

  -- Try after let: let x = TableName
  first_table = normalized:match("let%s+%w+%s*=%s*(%u[%w_]+)")
  if first_table then
    return first_table
  end

  -- Try: ... | join (TableName ...
  -- This is for sub-queries; take the most recent table ref
  local last_table = nil
  for match in normalized:gmatch("(%u[%w_]+)%s*|") do
    last_table = match
  end

  return last_table
end

--- Debounce a function call
---@param fn function
---@param ms integer
---@return function
function M.debounce(fn, ms)
  local timer = vim.loop.new_timer()
  return function(...)
    local args = { ... }
    timer:stop()
    timer:start(ms, 0, vim.schedule_wrap(function()
      fn(unpack(args))
    end))
  end
end

return M

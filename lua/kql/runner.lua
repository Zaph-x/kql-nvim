-- kql-nvim: Query execution engine
-- Extract query, strip comments, syntax checks, base64 encode, az rest

local workspace = require("kql.workspace")
local utils = require("kql.utils")
local results = require("kql.results")

local M = {}

--- Strip // comments while respecting quoted strings
---@param q string
---@return string
local function strip_comments(q)
  local result = {}
  local i = 1
  local len = #q
  while i <= len do
    local ch = q:sub(i, i)
    if ch == '"' or ch == "'" then
      local quote = ch
      local j = i + 1
      while j <= len do
        local c = q:sub(j, j)
        if c == "\\" then
          j = j + 2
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
      local nl = q:find("\n", i)
      if nl then
        i = nl
      else
        break
      end
    else
      table.insert(result, ch)
      i = i + 1
    end
  end
  return table.concat(result)
end

--- Check balanced delimiters in a query string
---@param q string
---@param open string
---@param close string
---@return boolean
local function check_balanced(q, open, close)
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

--- Check for unterminated string literals
---@param q string
---@return boolean
local function check_strings(q)
  local in_str = false
  local str_char = nil
  for i = 1, #q do
    local ch = q:sub(i, i)
    if not in_str and (ch == '"' or ch == "'") then
      in_str = true
      str_char = ch
    elseif in_str and ch == str_char and q:sub(i - 1, i - 1) ~= "\\" then
      in_str = false
    end
  end
  if in_str then
    utils.error("Syntax error: unterminated string literal (missing closing " .. str_char .. ")")
    return false
  end
  return true
end

--- Extract the query text from arguments, visual selection, or cursor block
---@param args string Command arguments
---@return string|nil query The extracted query, or nil if empty
function M.extract_query(args)
  local query = args
  if query == "" then
    local mode = vim.fn.mode()
    if mode == "v" or mode == "V" then
      local start_pos = vim.fn.getpos("'<")
      local end_pos = vim.fn.getpos("'>")
      local lines = vim.api.nvim_buf_get_lines(0, start_pos[2] - 1, end_pos[2], false)
      query = table.concat(lines, "\n")
    else
      -- Find the query block around the cursor (blank-line delimited)
      local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
      local all_lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
      local total = #all_lines

      local block_start = cursor_line
      while block_start > 1 do
        if all_lines[block_start - 1]:match("^%s*$") then break end
        block_start = block_start - 1
      end

      local block_end = cursor_line
      while block_end < total do
        if all_lines[block_end + 1]:match("^%s*$") then break end
        block_end = block_end + 1
      end

      local block_lines = {}
      for i = block_start, block_end do
        table.insert(block_lines, all_lines[i])
      end
      query = table.concat(block_lines, "\n")
    end
  end

  if query == "" then return nil end
  return query
end

--- Normalize a raw query: strip comments, control chars, collapse whitespace
---@param query string
---@return string|nil normalized query, or nil if empty after normalization
function M.normalize(query)
  query = strip_comments(query)
  query = query:gsub("[%z\1-\8\14-\31\127]", "")
  query = query:gsub("\r\n", " "):gsub("\r", " "):gsub("\n", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if query == "" then return nil end
  return query
end

--- Run pre-flight syntax checks on a normalized query
---@param query string
---@return boolean ok
function M.preflight(query)
  if not check_balanced(query, "(", ")", "parentheses") then return false end
  if not check_balanced(query, "[", "]", "brackets") then return false end
  if not check_balanced(query, "{", "}", "braces") then return false end
  if not check_strings(query) then return false end
  return true
end

--- Execute a KQL query against the connected workspace
---@param args string Raw command arguments (may be empty)
---@param output_file string|nil Optional file path to save results as JSON
function M.run(args, output_file)
  if not workspace.is_connected() then
    utils.error("Not connected to a workspace. Use :KqlConnect first.")
    return
  end

  local query = M.extract_query(args)
  if not query then
    utils.warn("No query to run")
    return
  end

  query = M.normalize(query)
  if not query then
    utils.warn("No query to run (empty after stripping comments)")
    return
  end

  if not M.preflight(query) then return end

  local ws_id = workspace.get_workspace_id()
  utils.info("Running query (" .. #query .. " chars)...")

  -- Base64 encode the query body
  local body = vim.fn.json_encode({ query = query })
  local b64 = vim.base64.encode(body)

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

  local shell_cmd = string.format(
    "base64 -d %s | az rest --method post --url %s --body @- --headers Content-Type=application/json -o json",
    vim.fn.shellescape(tmpfile),
    vim.fn.shellescape(api_url)
  )

  utils.async_cmd({
    "bash", "-c", shell_cmd,
  }, function(code, stdout, stderr)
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

    if output_file then
      -- Convert rows to array of objects keyed by column name
      local json_rows = {}
      for _, row in ipairs(rows) do
        local obj = {}
        for i, name in ipairs(col_names) do
          obj[name] = row[i]
        end
        table.insert(json_rows, obj)
      end
      local json_str = vim.fn.json_encode(json_rows)
      local out = io.open(output_file, "w")
      if not out then
        utils.error("Failed to write to " .. output_file)
        return
      end
      out:write(json_str)
      out:close()
      utils.info(string.format("Saved %d rows to %s", #rows, output_file))
    else
      results.show(col_names, rows)
    end
  end)
end

return M

-- Azure Log Analytics workspace integration for kql-nvim
-- Fetches table schemas from a connected workspace via Azure CLI
local utils = require("kql.utils")

local M = {}

-- Cache for workspace metadata
M._cache = {
  tables = nil,     -- { [table_name] = { columns = { {name, type, description} } } }
  last_fetch = 0,   -- timestamp of last successful fetch
  workspace_id = nil,
  fetching = false,
}

-- Default cache TTL: 30 minutes
M._cache_ttl = 30 * 60

--- Check if Azure CLI is available and user is logged in
---@return boolean
function M.check_az_cli()
  if not utils.command_exists("az") then
    return false
  end
  -- Quick check if logged in
  local stdout, err = utils.sync_cmd({ "az", "account", "show", "--query", "id", "-o", "tsv" }, 5000)
  if err or not stdout or stdout:match("^%s*$") then
    return false
  end
  return true
end

--- Fetch workspace metadata using the Log Analytics REST API
--- Uses: az rest --method get --url "https://api.loganalytics.io/v1/workspaces/{id}/metadata"
---@param workspace_id string
---@param callback fun(success: boolean, err?: string)
function M.fetch_metadata(workspace_id, callback)
  if M._cache.fetching then
    callback(false, "Fetch already in progress")
    return
  end

  M._cache.fetching = true
  local url = string.format(
    "https://api.loganalytics.io/v1/workspaces/%s/metadata",
    workspace_id
  )

  utils.async_cmd({
    "az", "rest",
    "--method", "get",
    "--url", url,
    "--resource", "https://api.loganalytics.io",
  }, function(code, stdout, stderr)
    M._cache.fetching = false

    if code ~= 0 then
      -- Fallback: try using the query API to get table names
      utils.warn("Metadata API failed, trying fallback method...")
      M.fetch_metadata_fallback(workspace_id, callback)
      return
    end

    local data, parse_err = utils.json_decode(stdout)
    if parse_err or not data then
      callback(false, "Failed to parse metadata response: " .. (parse_err or "unknown"))
      return
    end

    -- Parse the metadata response
    local tables = {}
    if data.tables then
      for _, tbl in ipairs(data.tables) do
        local columns = {}
        if tbl.columns then
          for _, col in ipairs(tbl.columns) do
            table.insert(columns, {
              name = col.name,
              type = col.type or "string",
              description = col.description or "",
            })
          end
        end
        tables[tbl.name] = {
          description = tbl.description or "",
          columns = columns,
        }
      end
    end

    M._cache.tables = tables
    M._cache.last_fetch = os.time()
    M._cache.workspace_id = workspace_id

    local count = 0
    for _ in pairs(tables) do
      count = count + 1
    end

    utils.info(string.format("Loaded %d tables from workspace", count))
    callback(true)
  end)
end

--- Fallback: fetch table list using az monitor log-analytics query
--- Queries "Usage | distinct DataType" to get table names, then fetches schemas individually
---@param workspace_id string
---@param callback fun(success: boolean, err?: string)
function M.fetch_metadata_fallback(workspace_id, callback)
  -- First, get the list of tables
  utils.async_cmd({
    "az", "monitor", "log-analytics", "query",
    "--workspace", workspace_id,
    "--analytics-query", "Usage | distinct DataType | sort by DataType asc",
    "-o", "json",
  }, function(code, stdout, stderr)
    if code ~= 0 then
      callback(false, "Failed to query workspace: " .. (stderr or "unknown error"))
      return
    end

    local data, parse_err = utils.json_decode(stdout)
    if parse_err or not data then
      callback(false, "Failed to parse table list: " .. (parse_err or "unknown"))
      return
    end

    -- Extract table names
    local table_names = {}
    for _, row in ipairs(data) do
      if row.DataType and row.DataType ~= "" then
        table.insert(table_names, row.DataType)
      end
    end

    if #table_names == 0 then
      callback(false, "No tables found in workspace")
      return
    end

    -- Initialize tables cache
    local tables = {}
    for _, name in ipairs(table_names) do
      tables[name] = { description = "", columns = {} }
    end

    M._cache.tables = tables
    M._cache.last_fetch = os.time()
    M._cache.workspace_id = workspace_id

    utils.info(string.format("Loaded %d table names from workspace (fetching schemas in background...)", #table_names))
    callback(true)

    -- Fetch schemas for each table in the background (rate limited)
    M._fetch_schemas_batch(workspace_id, table_names, 1)
  end)
end

--- Fetch schemas for tables in batches to avoid rate limiting
---@param workspace_id string
---@param table_names string[]
---@param start_idx integer
function M._fetch_schemas_batch(workspace_id, table_names, start_idx)
  if start_idx > #table_names then
    utils.info("All table schemas loaded")
    return
  end

  local batch_size = 3
  local remaining = math.min(batch_size, #table_names - start_idx + 1)
  local completed = 0

  for i = start_idx, math.min(start_idx + batch_size - 1, #table_names) do
    local tbl_name = table_names[i]
    M.fetch_table_schema(workspace_id, tbl_name, function(success, columns)
      if success and columns and M._cache.tables[tbl_name] then
        M._cache.tables[tbl_name].columns = columns
      end
      completed = completed + 1
      if completed >= remaining then
        -- Schedule next batch after a short delay
        vim.defer_fn(function()
          M._fetch_schemas_batch(workspace_id, table_names, start_idx + batch_size)
        end, 500)
      end
    end)
  end
end

--- Fetch schema for a single table
---@param workspace_id string
---@param table_name string
---@param callback fun(success: boolean, columns?: table)
function M.fetch_table_schema(workspace_id, table_name, callback)
  local query = string.format("%s | getschema", table_name)

  utils.async_cmd({
    "az", "monitor", "log-analytics", "query",
    "--workspace", workspace_id,
    "--analytics-query", query,
    "-o", "json",
  }, function(code, stdout, stderr)
    if code ~= 0 then
      callback(false, nil)
      return
    end

    local data, parse_err = utils.json_decode(stdout)
    if parse_err or not data then
      callback(false, nil)
      return
    end

    local columns = {}
    for _, row in ipairs(data) do
      if row.ColumnName then
        table.insert(columns, {
          name = row.ColumnName,
          type = row.DataType or row.ColumnType or "string",
          description = "",
        })
      end
    end

    callback(true, columns)
  end)
end

--- Check if cache is valid
---@return boolean
function M.is_cache_valid()
  if not M._cache.tables then
    return false
  end
  return (os.time() - M._cache.last_fetch) < M._cache_ttl
end

--- Get cached table names (from workspace)
---@return string[]|nil
function M.get_table_names()
  if not M._cache.tables then
    return nil
  end
  local names = {}
  for name, _ in pairs(M._cache.tables) do
    table.insert(names, name)
  end
  table.sort(names)
  return names
end

--- Get cached columns for a table (from workspace)
---@param table_name string
---@return table|nil columns
function M.get_columns(table_name)
  if not M._cache.tables then
    return nil
  end
  local tbl = M._cache.tables[table_name]
  if tbl then
    return tbl.columns
  end
  return nil
end

--- Get table description (from workspace)
---@param table_name string
---@return string|nil
function M.get_table_description(table_name)
  if not M._cache.tables then
    return nil
  end
  local tbl = M._cache.tables[table_name]
  if tbl then
    return tbl.description
  end
  return nil
end

--- Clear the workspace cache
function M.clear_cache()
  M._cache.tables = nil
  M._cache.last_fetch = 0
  M._cache.workspace_id = nil
  utils.info("Workspace cache cleared")
end

--- Connect to a workspace (validates and fetches metadata)
---@param workspace_id string
---@param callback? fun(success: boolean, err?: string)
function M.connect(workspace_id, callback)
  callback = callback or function(success, err)
    if success then
      utils.info("Connected to workspace: " .. workspace_id)
    else
      utils.error("Failed to connect: " .. (err or "unknown"))
    end
  end

  if not M.check_az_cli() then
    callback(false, "Azure CLI not found or not logged in. Run 'az login' first.")
    return
  end

  utils.info("Connecting to workspace " .. workspace_id .. "...")
  M.fetch_metadata(workspace_id, callback)
end

--- Disconnect from workspace
function M.disconnect()
  M.clear_cache()
  utils.info("Disconnected from workspace")
end

--- Check if a workspace is connected
---@return boolean
function M.is_connected()
  return M._cache.tables ~= nil and M._cache.workspace_id ~= nil
end

--- Get the connected workspace ID
---@return string|nil
function M.get_workspace_id()
  return M._cache.workspace_id
end

--- Refresh workspace metadata (re-fetch from API)
---@param callback? fun(success: boolean, err?: string)
function M.refresh(callback)
  if not M._cache.workspace_id then
    local msg = "No workspace connected"
    if callback then
      callback(false, msg)
    else
      utils.warn(msg)
    end
    return
  end

  M.connect(M._cache.workspace_id, callback)
end

return M

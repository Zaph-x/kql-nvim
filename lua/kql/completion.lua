-- Omnifunc completion engine for KQL
local schema = require("kql.schema")
local workspace = require("kql.workspace")
local utils = require("kql.utils")

local M = {}

--- Build a completion item
---@param word string
---@param kind string
---@param menu string
---@param info? string
---@return table
local function item(word, kind, menu, info)
  return {
    word = word,
    kind = kind,
    menu = menu,
    info = info or "",
    icase = 1,
  }
end

--- Get table names from workspace (if connected) or built-in schema
---@return table[] completion items
local function get_table_completions()
  local items = {}

  -- Workspace tables take Priority
  if workspace.is_connected() then
    local names = workspace.get_table_names()
    if names then
      for _, name in ipairs(names) do
        local desc = workspace.get_table_description(name) or ""
        table.insert(items, item(name, "t", "[Table/WS]", desc))
      end
    end
  end

  -- Always include built-in tables (they may not all be in the workspace)
  local seen = {}
  for _, it in ipairs(items) do
    seen[it.word] = true
  end

  for _, name in ipairs(schema.get_table_names()) do
    if not seen[name] then
      local desc = schema.get_table_description(name) or ""
      table.insert(items, item(name, "t", "[Table]", desc))
    end
  end

  return items
end

--- Get column completions for a specific table
---@param table_name string
---@return table[] completion items
local function get_column_completions(table_name)
  local items = {}
  local seen = {}

  -- Try workspace columns first
  if workspace.is_connected() then
    local columns = workspace.get_columns(table_name)
    if columns then
      for _, col in ipairs(columns) do
        if not seen[col.name] then
          seen[col.name] = true
          local info = col.description or ""
          if col.type then
            info = string.format("[%s] %s", col.type, info)
          end
          table.insert(items, item(col.name, "m", "[Col/" .. (col.type or "?") .. "]", info))
        end
      end
    end
  end

  -- Fallback to built-in schema
  local columns = schema.get_columns(table_name)
  if columns then
    for _, col in ipairs(columns) do
      if not seen[col.name] then
        seen[col.name] = true
        local info = col.description or ""
        if col.type then
          info = string.format("[%s] %s", col.type, info)
        end
        table.insert(items, item(col.name, "m", "[Col/" .. (col.type or "?") .. "]", info))
      end
    end
  end

  return items
end

--- Get operator completions
---@return table[]
local function get_operator_completions()
  local items = {}
  for _, op in ipairs(schema.operators) do
    table.insert(items, item(op, "k", "[Operator]"))
  end
  return items
end

--- Get function completions
---@return table[]
local function get_function_completions()
  local items = {}
  for _, fn in ipairs(schema.functions) do
    table.insert(items, item(fn, "f", "[Function]"))
  end
  return items
end

--- Get aggregation function completions
---@return table[]
local function get_aggregation_completions()
  local items = {}
  for _, agg in ipairs(schema.aggregations) do
    table.insert(items, item(agg, "f", "[Aggregation]"))
  end
  return items
end

--- Get render chart type completions
---@return table[]
local function get_render_completions()
  local items = {}
  for _, kind in ipairs(schema.render_kinds) do
    table.insert(items, item(kind, "v", "[Chart]"))
  end
  return items
end

--- Get keyword completions
---@return table[]
local function get_keyword_completions()
  local items = {}
  for _, kw in ipairs(schema.keywords) do
    -- Skip items with special characters for simple completion
    if kw:match("^[%w_]+$") then
      table.insert(items, item(kw, "k", "[Keyword]"))
    end
  end
  return items
end

--- The main omnifunc entry point
--- Called by Vim's completion system
---@param findstart integer
---@param base string
---@return integer|table
function M.omnifunc(findstart, base)
  if findstart == 1 then
    -- Phase 1: Find the start of the completion word
    local _, start_col = utils.get_word_before_cursor()
    return start_col
  end

  -- Phase 2: Return matching completions
  local context = utils.get_completion_context()
  local candidates = {}

  if context.type == "operator" then
    -- After a pipe: suggest tabular operators
    candidates = get_operator_completions()

  elseif context.type == "render" then
    -- After "| render": suggest chart types
    candidates = get_render_completions()

  elseif context.type == "aggregation" then
    -- In summarize context: suggest aggregation functions + columns
    candidates = get_aggregation_completions()
    if context.table_name then
      vim.list_extend(candidates, get_column_completions(context.table_name))
    end

  elseif context.type == "column" then
    -- After where/project/etc: suggest columns + functions
    if context.table_name then
      candidates = get_column_completions(context.table_name)
    end
    vim.list_extend(candidates, get_function_completions())
    vim.list_extend(candidates, get_keyword_completions())

  elseif context.type == "table" then
    -- Start of query or after join/union: suggest table names
    candidates = get_table_completions()

  else
    -- General: suggest everything
    candidates = get_table_completions()
    vim.list_extend(candidates, get_operator_completions())
    vim.list_extend(candidates, get_function_completions())
    vim.list_extend(candidates, get_aggregation_completions())
    vim.list_extend(candidates, get_keyword_completions())
    if context.table_name then
      vim.list_extend(candidates, get_column_completions(context.table_name))
    end
  end

  -- Filter candidates by the base prefix
  if base and base ~= "" then
    local filtered = {}
    local base_lower = base:lower()
    for _, c in ipairs(candidates) do
      if c.word:lower():sub(1, #base_lower) == base_lower then
        table.insert(filtered, c)
      end
    end
    return filtered
  end

  return candidates
end

return M

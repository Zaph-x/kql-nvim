# kql-nvim

KQL (Kusto Query Language) syntax highlighting and intelligent code completion for Neovim.

Works both **offline** (built-in Log Analytics table schemas) and **online** (connected to a live Azure Log Analytics workspace via Azure CLI).

## Features

- **Syntax highlighting** for KQL — operators, functions, strings, comments, time literals, types
- **Omnifunc completion** with context awareness:
  - Table names after `|` `join` `union` or at query start
  - Column names after `where` `project` `extend` `summarize` etc.
  - Tabular operators after `|`
  - Aggregation functions in `summarize` context
  - Chart types after `| render`
  - Scalar functions, keywords, and types everywhere
- **Built-in schemas** for 40+ common Log Analytics tables (SecurityEvent, SigninLogs, AppRequests, ContainerLog, AzureActivity, etc.)
- **Azure workspace integration** — connect to a Log Analytics workspace to fetch real table/column metadata
- **Run queries** directly from Neovim against your connected workspace
- **Schema viewer** — inspect table columns in a floating window

## Requirements

- Neovim >= 0.9.0
- (Optional) [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) for workspace connectivity

## Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "Zaph-x/kql-nvim",
  ft = { "kql" },
  opts = {
    -- Optional: auto-connect to a workspace
    -- workspace_id = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
  },
}
```

### [packer.nvim](https://github.com/wbthomason/packer.nvim)

```lua
use {
  "Zaph-x/kql-nvim",
  config = function()
    require("kql").setup()
  end,
}
```

### [vim-plug](https://github.com/junegunn/vim-plug)

```vim
Plug 'Zaph-x/kql-nvim'
```

Then run `:PlugInstall` and add to your `init.lua`:

```lua
require("kql").setup()
```

### Manual

Clone into your Neovim packages directory:

```bash
git clone https://github.com/Zaph-x/kql-nvim \
  ~/.local/share/nvim/site/pack/plugins/start/kql-nvim
```

## Setup

Add to your `init.lua`:

```lua
require("kql").setup({
  -- Optional Auto-connect to a Log Analytics workspace
  workspace_id = nil,

  -- Cache TTL for workspace metadata (seconds, default: 30 min)
  cache_ttl = 1800,

  -- Enable omnifunc completion
  completion = true,

  -- Trigger completion automatically while typing
  auto_complete = true,

  -- Minimum characters before auto-triggering completion
  min_chars = 2,

  -- Key mappings (set individual keys to false to disable)
  keymaps = {
    complete = "<C-Space>",  -- Manual trigger in insert mode
    hover = "K",             -- Show table info under cursor
  },
})
```

## Usage

### Offline Mode (no workspace)

Open any `.kql` or `.csl` file. You get:

- Full syntax highlighting
- Completion for all built-in tables and their columns
- All KQL operators, functions, and keywords

Trigger completion with `<C-Space>` or start typing (auto-complete).

### Connected Mode (with workspace)

1. Log in to Azure:

   ```bash
   az login
   ```

2. Connect from Neovim:

   ```vim
   :KqlConnect xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
   ```

   Or set `workspace_id` in your setup config for auto-connect.

3. Completion now includes the actual tables and columns from your workspace, merged with built-in definitions.

### Commands

| Command | Description |
|---|---|
| `:KqlConnect [workspace_id]` | Connect to a Log Analytics workspace |
| `:KqlDisconnect` | Disconnect from the workspace |
| `:KqlRefresh` | Refresh cached workspace metadata |
| `:KqlStatus` | Show connection status |
| `:KqlTables` | List all available tables (quickfix) |
| `:KqlSchema [TableName]` | Show column schema for a table (floating window) |
| `:KqlRun [query]` | Run a KQL query (defaults to buffer content) |

### Completion Context

The completion engine is context-aware:

| Context | What's suggested |
|---|---|
| Start of line / after `let x =` | Table names |
| After `\|` | Tabular operators (`where`, `project`, `summarize`, ...) |
| After `\| where`, `\| project`, etc. | Column names + scalar functions |
| After `\| summarize` | Aggregation functions + column names |
| After `\| render` | Chart types (`timechart`, `barchart`, ...) |
| After `join`, `union` | Table names |
| General | Everything |

### Example

```kql
SecurityEvent
| where TimeGenerated > ago(1h)
| where EventID == 4625
| summarize FailedAttempts = count() by TargetAccount, IpAddress
| sort by FailedAttempts desc
| take 10
| render barchart
```

## Built-in Tables

The plugin includes schemas for 40+ common tables:

**Security:** SecurityEvent, CommonSecurityLog, SecurityAlert, SecurityIncident, ThreatIntelligenceIndicator

**Identity:** SigninLogs, AADNonInteractiveUserSignInLogs, AADServicePrincipalSignInLogs, AuditLogs

**App Insights:** AppRequests, AppTraces, AppExceptions, AppDependencies, AppEvents, AppMetrics, AppPageViews, AppPerformanceCounters, AppBrowserTimings

**Infrastructure:** Heartbeat, Perf, Event, InsightsMetrics, Update, VMConnection, Syslog

**Azure Platform:** AzureActivity, AzureDiagnostics, AzureMetrics

**Containers:** ContainerLog, ContainerLogV2, KubeEvents, KubePodInventory, KubeNodeInventory

**M365 Defender:** DeviceEvents, DeviceProcessEvents, DeviceNetworkEvents, DeviceFileEvents, DeviceLogonEvents, OfficeActivity

**Networking:** AzureNetworkAnalytics_CL, AZFWNetworkRule, AZFWApplicationRule

**Other:** Usage, Operation, W3CIISLog, ConfigurationChange, DnsEvents, LAQueryLogs

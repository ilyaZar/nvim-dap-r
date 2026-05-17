# nvim-dap-r

`nvim-dap-r` adds R support to [nvim-dap][1] through [rarr][2].

It is not the debugger. It registers the R adapter, default R configurations,
and a few helper commands. The DAP server and R runtime state live in `rarr`.

## Requirements

- Neovim with [nvim-dap][1]
- [rarr][2] with DAP support
- Optional: [rarr.nvim][3] for its R console workflow
- Optional: [nvim-dap-ui][4] or [nvim-dap-view][6] for debugger panes
- Optional: [nvim-dap-virtual-text][5] for inline values

`rarr.nvim` and `R.nvim` do not install this adapter. Add `nvim-dap-r`
separately when you want R debugging through `nvim-dap`.

## Installation

Install it like any other Neovim plugin:

```lua
{
  "ilyaZar/nvim-dap-r",
  dependencies = {
    "mfussenegger/nvim-dap",
  },
  config = function()
    require("dap-r").setup()
  end,
}
```

For a local development checkout, point your plugin manager at this repository:

```lua
{
  name = "nvim-dap-r",
  dir = vim.fn.expand("~/path/to/nvim-dap-r"),
  dependencies = {
    "mfussenegger/nvim-dap",
  },
  config = function()
    require("dap-r").setup()
  end,
}
```

## Setup

Call `setup` in your Neovim config:

```lua
require("dap-r").setup()
```

This registers two `nvim-dap` configurations for R buffers:

- `Attach to rarr`
- `Launch rarr`

If `rarr.nvim` is installed, `nvim-dap-r` can discover its active `rarr`
console session. Otherwise, `Launch rarr` starts `rarr` and attaches
`nvim-dap`.

## Usage

Use the commands:

```vim
:DapRStart
:DapRAttach
:DapRLaunch
:DapRDebugSource
```

- `:DapRStart` attaches to the active `rarr` session or starts `rarr`
- `:DapRAttach` attaches to an existing `rarr` session
- `:DapRLaunch` starts `rarr` and attaches `nvim-dap`
- `:DapRDebugSource` attaches with the current source file as `program`

The same actions are available from Lua:

```lua
require("dap-r").start()
require("dap-r").attach()
require("dap-r").launch()
require("dap-r").debug_source()
```

After attaching, use regular `nvim-dap` commands:

```lua
require("dap").continue()
require("dap").toggle_breakpoint()
require("dap").step_over()
require("dap").step_into()
require("dap").step_out()
require("dap").terminate()
```

## Keymaps

`nvim-dap-r` does not set global keymaps. It does install guarded R-buffer step
maps by default:

- `c` continues
- `n` steps over
- `s` steps into
- `S` steps out

These maps call `nvim-dap` only while an R DAP session is stopped. Otherwise
they pass the original key back to Vim, so normal search, substitute, and change
commands keep working outside the debugger.

Change or disable them in `setup`:

```lua
require("dap-r").setup({
  debug_keymaps = {
    enabled = true,
    continue = "c",
    step_over = "n",
    step_into = "s",
    step_out = "S",
  },
})
```

Set one key to `false`, or disable the whole group with
`debug_keymaps = false`.

For common breakpoint and start keys, let `nvim-dap-r` create R-buffer maps:

```lua
require("dap-r").setup({
  keymaps = {
    start = "<leader>dc",
    breakpoint = "<leader>db",
  },
})
```

Or call the helper yourself from an R filetype callback:

```lua
require("dap-r").setup_keymaps(bufnr, {
  start = "<leader>dc",
  breakpoint = "<leader>db",
})
```

If you also want `c`, `n`, `s`, and `S` inside `nvim-dap-ui` buffers, map them
there with normal `require("dap").*` calls. Those buffers are owned by
`nvim-dap-ui`, not by `nvim-dap-r`.

## UI Plugins

`nvim-dap-r` does not manage debugger panes, watches, scopes, virtual text, or
the `nvim-dap-ui` control row. Use regular `nvim-dap` UI plugins for that:

- [nvim-dap-ui][4] for scopes, stack frames, watches, breakpoints, and
  REPL/console panes
- [nvim-dap-view][6] as an alternative UI
- [nvim-dap-virtual-text][5] for inline values and stop reasons

The default `nvim-dap-ui` controls are clickable icons, not number keys:

| Icon      | Action         |
| --------- | -------------- |
| `` / `` | continue/pause |
| ``       | step into      |
| ``       | step over      |
| ``       | step out       |
| ``       | step back      |
| ``       | run last       |
| ``       | terminate      |
| ``       | disconnect     |

The icons can vary with your font and `nvim-dap-ui` config. Some actions, such
as step back, also depend on adapter support.

## Configuration

Most users can keep the defaults:

```lua
require("dap-r").setup({
  rarr = {
    command = "rarr",
    args = {},
    mode = "auto",
    host = "127.0.0.1",
    port = nil,
    metadata_path = nil,
  },
  configurations = true,
  filetypes = { "r", "rmd", "quarto", "rnoweb" },
  integrate_rarr_nvim = true,
  commands = true,
  keymaps = false,
  debug_keymaps = {
    enabled = true,
    step_over = "n",
    step_into = "s",
    step_out = "S",
    continue = "c",
  },
  source_window = {
    enabled = true,
    focus_on_stop = true,
    focus_delay_ms = 30,
  },
})
```

Set `source_window = false` if you want to manage `nvim-dap` source window
selection entirely in your own config.

[1]: https://github.com/mfussenegger/nvim-dap
[2]: https://github.com/ilyaZar/rarr
[3]: https://github.com/ilyaZar/rarr.nvim
[4]: https://github.com/rcarriga/nvim-dap-ui
[5]: https://github.com/theHamsta/nvim-dap-virtual-text
[6]: https://github.com/igorlfs/nvim-dap-view

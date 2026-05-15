# nvim-dap-r

An extension for [nvim-dap][1] providing default R configurations and helper
methods to debug R sessions through [rarr][2].

`nvim-dap-r` is not the debugger itself. It registers the R adapter and
configurations with `nvim-dap`; the DAP server and R runtime state live in
`rarr`.


## Installation

- Requires Neovim with [nvim-dap][1]
- Requires [rarr][2] with DAP support
- Optional: [rarr.nvim][3] for the integrated R console workflow
- Recommended: a generic `nvim-dap` UI such as [nvim-dap-ui][4]
  or [nvim-dap-view][6] for debugger panes
- Recommended: [nvim-dap-virtual-text][5] for inline values
- Install like any other Neovim plugin:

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


## Recommended UI Stack

`nvim-dap-r` only registers the R adapter and R configurations. It
does not own debugger panes, watches, scopes, or virtual text.

Debugger UI plugins should integrate through the active `nvim-dap`
session, not through `nvim-dap-r` or `rarr.nvim`. That keeps the R
adapter compatible with the same generic `nvim-dap` extensions used by
other language adapters:

- [nvim-dap-ui][4] for scopes, stack frames, watches, breakpoints,
  and REPL/console panes
- [nvim-dap-view][6] as an alternative `nvim-dap` UI
- [nvim-dap-virtual-text][5] for inline variable values and stop
  reasons

Example lazy.nvim entries:

```lua
{
  "rcarriga/nvim-dap-ui",
  dependencies = {
    "mfussenegger/nvim-dap",
    "nvim-neotest/nvim-nio",
  },
  config = function()
    require("dapui").setup()
  end,
},
{
  "theHamsta/nvim-dap-virtual-text",
  dependencies = { "mfussenegger/nvim-dap" },
  config = function()
    require("nvim-dap-virtual-text").setup()
  end,
},
```


## Usage

Call `setup` in your Neovim config to register the adapter and configurations:

```lua
require("dap-r").setup()
```

Then use `nvim-dap` as usual:

```lua
require("dap").continue()
require("dap").toggle_breakpoint()
require("dap").step_over()
```

Default configurations are registered for R filetypes:

- `Attach to rarr`
- `Launch rarr`

Helper functions:

```lua
require("dap-r").attach()
require("dap-r").launch()
require("dap-r").debug_source()
```

If `rarr.nvim` is installed, an active `rarr` console session can be discovered
automatically. Otherwise, `nvim-dap-r` can start `rarr` for launch-style
debugging.


## Custom Configuration

```lua
require("dap-r").setup({
  rarr = {
    command = "rarr",
    args = {},
    host = "127.0.0.1",
    port = nil,
    metadata_path = nil,
  },
  configurations = true,
  filetypes = { "r", "rmd", "quarto", "rnoweb" },
  integrate_rarr_nvim = true,
})
```


[1]: https://github.com/mfussenegger/nvim-dap
[2]: https://github.com/ilyaZar/rarr
[3]: https://github.com/ilyaZar/rarr.nvim
[4]: https://github.com/rcarriga/nvim-dap-ui
[5]: https://github.com/theHamsta/nvim-dap-virtual-text
[6]: https://github.com/igorlfs/nvim-dap-view

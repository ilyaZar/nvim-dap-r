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
- Recommended: a generic `nvim-dap` UI such as [nvim-dap-ui][4] or
  [nvim-dap-view][6] for debugger panes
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

Installing `rarr.nvim` or `R.nvim` does not install this adapter. If
`pcall(require, "dap-r")` returns `false`, add `nvim-dap-r` to your plugin
manager before testing R debugger attach behavior.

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

## Recommended UI Stack

`nvim-dap-r` registers the R adapter and R configurations. It also sets R-scoped
`nvim-dap` source navigation defaults so stops land in source buffers instead of
debugger UI panes.

It does not own debugger panes, watches, scopes, or virtual text.

Debugger UI plugins should integrate through the active `nvim-dap` session, not
through `nvim-dap-r` or `rarr.nvim`. That keeps the R adapter compatible with
the same generic `nvim-dap` extensions used by other language adapters:

- [nvim-dap-ui][4] for scopes, stack frames, watches, breakpoints, and
  REPL/console panes
- [nvim-dap-view][6] as an alternative `nvim-dap` UI
- [nvim-dap-virtual-text][5] for inline variable values and stop reasons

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

This mirrors the common LazyVim Python flow:

- `<leader>db` sets a normal `nvim-dap` breakpoint
- `<leader>dc` starts or continues a DAP session
- `nvim-dap-ui` opens from generic `nvim-dap` session events

For Python, `nvim-dap-python` registers `debugpy` launch and attach
configurations. For R, `nvim-dap-r` registers the R adapter and discovers or
starts a `rarr` DAP endpoint.

Default configurations are registered for R filetypes:

- `Attach to rarr`
- `Launch rarr`

`setup()` also registers R-specific commands:

- `:DapRStart` attaches to the active rarr session or starts rarr
- `:DapRAttach` is the explicit attach command
- `:DapRLaunch` starts rarr and attaches `nvim-dap`
- `:DapRDebugSource` attaches using the current source file as `program`

Helper functions:

```lua
require("dap-r").start()
require("dap-r").attach()
require("dap-r").launch()
require("dap-r").debug_source()
```

If `rarr.nvim` is installed, an active `rarr` console session can be discovered
automatically. Otherwise, `nvim-dap-r` can start `rarr` for launch-style
debugging.

`nvim-dap-r` follows `nvim-dap` and does not install default global keymaps. Add
buffer-local maps in your Neovim config if you want the R workflow to use the
same keys as Python:

```lua
vim.keymap.set("n", "<leader>dc", function()
  require("dap-r").start()
end, {
  buffer = bufnr,
  desc = "R DAP start",
})
```

Or use the helper from an R filetype callback:

```lua
require("dap-r").setup_keymaps(bufnr, {
  start = "<leader>dc",
  breakpoint = "<leader>db",
})
```

`setup()` installs guarded R-buffer step maps by default:

- `n` steps over
- `s` steps into
- `S` steps out
- `c` continues

These maps are buffer-local and expression-based. They call `nvim-dap` only
while an R DAP session is stopped; otherwise they return the original Vim key so
normal search, substitute, and change commands keep working outside the
debugger. Set `debug_keymaps = false` or set any key to `false` to leave it
unmapped.

## Debugger Controls

R debugging uses the normal `nvim-dap` control surface. `nvim-dap-r` only adds R
discovery and R-scoped helpers; stepping, continuing, stopping, and UI control
buttons are still generic `nvim-dap` actions.

Useful direct commands:

```lua
require("dap").continue()
require("dap").step_into()
require("dap").step_over()
require("dap").step_out()
require("dap").terminate()
require("dap").disconnect()
require("dap").run_last()
```

With the default `nvim-dap-r` R-buffer debug maps, while an R DAP session is
stopped:

| Key | Action    | Command                      |
| --- | --------- | ---------------------------- |
| `c` | continue  | `require("dap").continue()`  |
| `n` | step over | `require("dap").step_over()` |
| `s` | step into | `require("dap").step_into()` |
| `S` | step out  | `require("dap").step_out()`  |

When no stopped R DAP session is active, they return the original Vim key so
normal editing keeps working.

Configure them in your `nvim-dap-r` setup:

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

Disable one key by setting it to `false`, or disable the whole group with
`debug_keymaps = false`.

If you also map `c`, `n`, `s`, and `S` inside `nvim-dap-ui` buffers, that is
regular Neovim configuration rather than `nvim-dap-r` behavior. Those maps
should call the same `require("dap").*` functions shown above.

Example user config:

```lua
vim.api.nvim_create_autocmd("FileType", {
  pattern = {
    "dap-repl",
    "dapui_scopes",
    "dapui_stacks",
    "dapui_breakpoints",
    "dapui_watches",
    "dapui_console",
  },
  callback = function(event)
    local opts = { buffer = event.buf, silent = true }

    vim.keymap.set("n", "c", function()
      require("dap").continue()
    end, vim.tbl_extend("force", opts, { desc = "DAP continue" }))

    vim.keymap.set("n", "n", function()
      require("dap").step_over()
    end, vim.tbl_extend("force", opts, { desc = "DAP step over" }))

    vim.keymap.set("n", "s", function()
      require("dap").step_into()
    end, vim.tbl_extend("force", opts, { desc = "DAP step into" }))

    vim.keymap.set("n", "S", function()
      require("dap").step_out()
    end, vim.tbl_extend("force", opts, { desc = "DAP step out" }))
  end,
})
```

The `nvim-dap-ui` control row is owned by `nvim-dap-ui`. Icon themes can vary,
but the usual left-to-right controls are listed below. These are clickable
controls, not number keys.

| Action         | Icon name        | Glyph     |
| -------------- | ---------------- | --------- |
| continue/pause | `play` / `pause` | `` / `` |
| step into      | `step_into`      | ``       |
| step over      | `step_over`      | ``       |
| step out       | `step_out`       | ``       |
| step back      | `step_back`      | ``       |
| run last       | `run_last`       | ``       |
| terminate      | `terminate`      | ``       |
| disconnect     | `disconnect`     | ``       |

`continue/pause` resumes execution when stopped. `step_back` is adapter
dependent. `run_last` is a restart-like action. `terminate` stops the debug
session. `disconnect` detaches from the debug adapter.

The default `nvim-dap-ui` glyphs for those icon names are Nerd Font icons. They
may render differently depending on your font and terminal, so the action name
is the stable reference.

For R buffers, map `<leader>dc` to `require("dap-r").start()` when you want the
same start-or-continue workflow commonly used for Python:

```lua
vim.keymap.set("n", "<leader>dc", function()
  require("dap-r").start()
end, {
  buffer = bufnr,
  desc = "R DAP start",
})
```

## Custom Configuration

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

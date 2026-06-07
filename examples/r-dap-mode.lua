local mode = vim.env.R_DAP_MODE or "rarr"

if mode ~= "classic" then
  require("dap-r").setup({
    backend = "rarr",
  })
  return
end

require("r").setup({
  external_term = "",
  debug = false,
})

require("dap-r").setup({
  backend = "classic",
  classic = {
    enabled = true,
    auto_start = false,
    watch_console = true,
    console = "r-nvim",
  },
})

local dap = require("dap")
dap.configurations.r = dap.configurations.r or {}
table.insert(dap.configurations.r, {
  type = "r",
  request = "attach",
  name = "Attach to R console",
  backend = "classic",
})

local dap = require("dap")

local function write_result(data)
  local file = assert(io.open(SMOKE_RESULT, "w"))
  file:write(vim.json.encode(data))
  file:write("\n")
  file:close()
end

local function fail(message)
  write_result({
    ok = false,
    message = message,
  })
  vim.cmd("cquit")
end

local function finish_after_step(first_frame, first_cursor)
  local deadline = vim.uv.now() + 5000

  local function poll()
    local session = dap.session()
    local frame = session and session.current_frame
    if frame and frame.line == 1 then
      local cursor = vim.api.nvim_win_get_cursor(0)
      if cursor[1] ~= 1 then
        fail("nvim-dap did not show step-into line: " .. vim.inspect(cursor))
        return
      end

      write_result({
        ok = true,
        source = first_frame.source.path,
        line = first_frame.line,
        cursor = first_cursor,
        step_into = {
          line = frame.line,
          cursor = cursor,
          name = frame.name,
        },
      })

      dap.continue()
      vim.defer_fn(function()
        vim.cmd("qa")
      end, 100)
      return
    end

    if vim.uv.now() > deadline then
      fail("timed out waiting for step-into stop: " .. vim.inspect(frame))
      return
    end

    vim.defer_fn(poll, 50)
  end

  dap.step_into()
  poll()
end

local function finish(frame)
  local source = frame.source or {}
  local cursor = vim.api.nvim_win_get_cursor(0)

  if source.path ~= SMOKE_SOURCE then
    fail("unexpected source path: " .. vim.inspect(source))
    return
  end

  if frame.line ~= 7 then
    fail("unexpected breakpoint line: " .. vim.inspect(frame))
    return
  end

  if cursor[1] ~= 7 then
    fail("nvim-dap did not show breakpoint line: " .. vim.inspect(cursor))
    return
  end

  finish_after_step(frame, cursor)
end

local deadline = vim.uv.now() + 10000
local function wait_for_stop()
  local session = dap.session()
  local frame = session and session.current_frame
  if frame then
    finish(frame)
    return
  end

  if vim.uv.now() > deadline then
    fail("timed out waiting for breakpoint stop")
    return
  end

  vim.defer_fn(wait_for_stop, 50)
end

require("dap-r").setup({
  rarr = {
    metadata_path = SMOKE_METADATA,
    mode = "attach",
  },
  configurations = false,
  integrate_rarr_nvim = false,
})

vim.cmd("edit " .. vim.fn.fnameescape(SMOKE_SOURCE))
vim.bo.filetype = "r"
vim.api.nvim_win_set_cursor(0, { 7, 0 })
dap.set_breakpoint()

dap.run({
  type = "r",
  request = "attach",
  name = "smoke attach to rarr",
})

write_result({
  ready = true,
})

wait_for_stop()

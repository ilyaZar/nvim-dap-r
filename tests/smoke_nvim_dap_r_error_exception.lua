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

local function finish(frame)
  local session = dap.session()
  if not session then
    fail("missing dap session")
    return
  end

  session:request("stackTrace", { threadId = 1 }, function(stack_err, stack_resp)
    if stack_err then
      fail("stackTrace request failed: " .. vim.inspect(stack_err))
      return
    end

    local frames = stack_resp and stack_resp.stackFrames or {}
    local error_frame = nil
    for _, stack_frame in ipairs(frames) do
      if tostring(stack_frame.name):find("error_smoke", 1, true) then
        error_frame = stack_frame
        break
      end
    end

    if not error_frame then
      fail("missing error_smoke stack frame: " .. vim.inspect(frames))
      return
    end

    if not error_frame.source or error_frame.source.path ~= SMOKE_SOURCE then
      fail("unexpected error source frame: " .. vim.inspect(error_frame))
      return
    end

    write_result({
      ok = true,
      stopped = frame,
      stack = frames,
      error_frame = error_frame,
    })

    dap.continue()
    vim.defer_fn(function()
      vim.cmd("qa")
    end, 100)
  end)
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
    fail("timed out waiting for error exception stop")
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

dap.listeners.after.event_initialized["rarr-error-exception-smoke"] = function()
  local session = dap.session()
  if not session then
    fail("missing dap session after initialize")
    return
  end

  session:set_exception_breakpoints({ "error" }, nil, function()
    write_result({
      ready = true,
    })
    wait_for_stop()
  end)
end

dap.run({
  type = "r",
  request = "attach",
  name = "smoke attach to rarr",
})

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

local function complete_after_step(first_frame, first_cursor, variables)
  local deadline = vim.uv.now() + 5000

  local function poll()
    local session = dap.session()
    local frame = session and session.current_frame
    if frame and frame.line == 8 then
      local cursor = vim.api.nvim_win_get_cursor(0)
      if cursor[1] ~= 8 then
        fail("nvim-dap did not show step-over line: " .. vim.inspect(cursor))
        return
      end

      write_result({
        ok = true,
        source = first_frame.source.path,
        line = first_frame.line,
        cursor = first_cursor,
        step_over = {
          line = frame.line,
          cursor = cursor,
        },
        variables = variables,
      })

      dap.continue()
      vim.defer_fn(function()
        vim.cmd("qa")
      end, 100)
      return
    end

    if vim.uv.now() > deadline then
      fail("timed out waiting for step-over stop: " .. vim.inspect(frame))
      return
    end

    vim.defer_fn(poll, 50)
  end

  dap.step_over()
  poll()
end

local function request_locals(session, frame, cursor)
  session:request("scopes", { frameId = frame.id }, function(scope_err, scope_resp)
    if scope_err then
      fail("scopes request failed: " .. vim.inspect(scope_err))
      return
    end

    local locals = nil
    for _, scope in ipairs(scope_resp and scope_resp.scopes or {}) do
      if scope.name == "Locals" then
        locals = scope
        break
      end
    end

    if not locals then
      fail("missing Locals scope: " .. vim.inspect(scope_resp))
      return
    end

    session:request(
      "variables",
      { variablesReference = locals.variablesReference },
      function(variable_err, variable_resp)
        if variable_err then
          fail("variables request failed: " .. vim.inspect(variable_err))
          return
        end

        local variables = variable_resp and variable_resp.variables or {}
        local x = nil
        for _, variable in ipairs(variables) do
          if variable.name == "x" then
            x = variable
            break
          end
        end

        if not x or not tostring(x.value):find("41", 1, true) then
          fail("missing local x at breakpoint: " .. vim.inspect(variables))
          return
        end

        complete_after_step(frame, cursor, variables)
      end
    )
  end)
end

local function finish(frame)
  local source = frame.source or {}
  local cursor = vim.api.nvim_win_get_cursor(0)
  local buffer = vim.api.nvim_buf_get_name(0)

  if source.path ~= SMOKE_SOURCE then
    fail("unexpected source path: " .. vim.inspect(source))
    return
  end

  if frame.line ~= 7 then
    fail("unexpected breakpoint line: " .. vim.inspect(frame))
    return
  end

  if buffer ~= SMOKE_SOURCE then
    fail("nvim-dap did not jump to source buffer: " .. buffer)
    return
  end

  if cursor[1] ~= 7 then
    fail("nvim-dap did not show breakpoint line: " .. vim.inspect(cursor))
    return
  end

  local session = dap.session()
  if not session then
    fail("missing dap session")
    return
  end

  request_locals(session, frame, cursor)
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

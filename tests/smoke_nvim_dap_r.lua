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

local function assert_source_position(frame)
  local source = frame.source or {}
  local cursor = vim.api.nvim_win_get_cursor(0)
  local buffer = vim.api.nvim_buf_get_name(0)

  if source.path ~= SMOKE_SOURCE then
    fail("unexpected source path: " .. vim.inspect(source))
    return
  end

  if frame.line ~= 16 then
    fail("unexpected frame line: " .. vim.inspect(frame))
    return
  end

  if buffer ~= SMOKE_SOURCE then
    fail("nvim-dap did not jump to source buffer: " .. buffer)
    return
  end

  if cursor[1] ~= 16 then
    fail("nvim-dap did not show stop line: " .. vim.inspect(cursor))
    return
  end

  return cursor
end

local request_locals

local function finish(frame)
  local cursor = assert_source_position(frame)
  if not cursor then
    return
  end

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
    local names = {}
    for _, stack_frame in ipairs(frames) do
      table.insert(names, stack_frame.name)
    end

    if #frames < 2 then
      fail("expected nested stack frames: " .. vim.inspect(frames))
      return
    end

    if not table.concat(names, "\n"):find("smoke_outer", 1, true) then
      fail("missing smoke_outer stack frame: " .. vim.inspect(frames))
      return
    end

    request_locals(session, frame, cursor, frames)
  end)
end

request_locals = function(session, frame, cursor, frames)
  session:request("scopes", { frameId = frame.id }, function(scope_err, scope_resp)
    if scope_err then
      fail("scopes request failed: " .. vim.inspect(scope_err))
      return
    end

    local scopes = scope_resp and scope_resp.scopes or {}
    local locals = nil
    for _, scope in ipairs(scopes) do
      if scope.name == "Locals" then
        locals = scope
        break
      end
    end

    if not locals then
      fail("missing Locals scope: " .. vim.inspect(scopes))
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
        local arg = nil
        local active = nil
        for _, variable in ipairs(variables) do
          if variable.name == "x" then
            x = variable
          elseif variable.name == "arg" then
            arg = variable
          elseif variable.name == "active" then
            active = variable
          end
        end

        if not x or not tostring(x.value):find("42", 1, true) then
          fail("missing local x: " .. vim.inspect(variables))
          return
        end
        if not arg or arg.type ~= "promise" then
          fail("function argument was not reported safely: " .. vim.inspect(variables))
          return
        end
        if not active or active.value ~= "<active binding>" then
          fail("active binding was not skipped safely: " .. vim.inspect(variables))
          return
        end

        session:request(
          "evaluate",
          { expression = "x + 1", frameId = frame.id, context = "watch" },
          function(eval_err, eval_resp)
            if eval_err then
              fail("evaluate request failed: " .. vim.inspect(eval_err))
              return
            end
            if not eval_resp or not tostring(eval_resp.result):find("43", 1, true) then
              fail("unexpected evaluation result: " .. vim.inspect(eval_resp))
              return
            end

            write_result({
              ok = true,
              source = frame.source.path,
              line = frame.line,
              cursor = cursor,
              variables = variables,
              evaluate = eval_resp,
              stack = frames,
            })

            dap.continue()
            vim.defer_fn(function()
              vim.cmd("qa")
            end, 100)
          end
        )
      end
    )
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
    fail("timed out waiting for nvim-dap stop")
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

dap.run({
  type = "r",
  request = "attach",
  name = "smoke attach to rarr",
})

write_result({
  ready = true,
})

wait_for_stop()

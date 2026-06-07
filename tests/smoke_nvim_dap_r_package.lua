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

local function frame_summary(frame)
  local source = frame.source or {}
  return {
    id = frame.id,
    name = frame.name,
    source = {
      name = source.name,
      path = source.path,
    },
    line = frame.line,
    column = frame.column,
  }
end

local function frame_summaries(frames)
  local summaries = {}
  for _, frame in ipairs(frames) do
    table.insert(summaries, frame_summary(frame))
  end
  return summaries
end

local function variable_summaries(variables)
  local summaries = {}
  for _, variable in ipairs(variables) do
    table.insert(summaries, {
      name = variable.name,
      type = variable.type,
      value = variable.value,
      variablesReference = variable.variablesReference,
    })
  end
  return summaries
end

local function expect_inner_frame(frame, label)
  local source = frame.source or {}
  if not tostring(frame.name):find("inner_analysis", 1, true) then
    fail(label .. " did not select inner_analysis: " .. vim.inspect(frame))
    return false
  end

  if source.path ~= SMOKE_HELPER_SOURCE then
    fail(label .. " source path was wrong: " .. vim.inspect(frame))
    return false
  end

  if frame.line ~= 22 then
    fail(label .. " line was wrong: " .. vim.inspect(frame))
    return false
  end

  return true
end

local function variable_by_name(variables, name)
  for _, variable in ipairs(variables) do
    if variable.name == name then
      return variable
    end
  end
end

local function frame_by_name(frames, name)
  for _, frame in ipairs(frames) do
    if tostring(frame.name):find(name, 1, true) then
      return frame
    end
  end
end

local function request_frame_variables(session, frame, callback)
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

        callback(variable_resp and variable_resp.variables or {})
      end
    )
  end)
end

local function assert_list_children(session, variable, label, callback)
  if
    type(variable.variablesReference) ~= "number"
    or variable.variablesReference <= 0
  then
    fail(label .. " was not expandable: " .. vim.inspect(variable))
    return
  end

  session:request(
    "variables",
    { variablesReference = variable.variablesReference },
    function(child_err, child_resp)
      if child_err then
        fail(label .. " expansion failed: " .. vim.inspect(child_err))
        return
      end

      local children = child_resp and child_resp.variables or {}
      local child_names = {}
      for _, child in ipairs(children) do
        child_names[child.name] = child
      end

      for _, name in ipairs({ "original", "prepared_value", "label" }) do
        if not child_names[name] then
          fail(label .. " child missing: " .. name .. " in " .. vim.inspect(children))
          return
        end
      end

      callback(children)
    end
  )
end

local function finish_success(data)
  write_result(data)

  dap.continue()
  vim.defer_fn(function()
    vim.cmd("qa")
  end, 100)
end

local function request_locals(session, frame, cursor, frames)
  request_frame_variables(session, frame, function(variables)
    local checkpoint = variable_by_name(variables, "checkpoint_value")
    local payload = variable_by_name(variables, "payload")

    if not checkpoint or checkpoint.value ~= "22" then
      fail("missing checkpoint_value local: " .. vim.inspect(variables))
      return
    end
    if not payload or payload.type ~= "promise" then
      fail("payload argument was not reported safely: " .. vim.inspect(variables))
      return
    end

    assert_list_children(session, payload, "payload", function(children)
      local middle_frame = frame_by_name(frames, "middle_analysis")
      local outer_frame = frame_by_name(frames, "outer_analysis")
      if not middle_frame then
        fail("missing middle_analysis frame: " .. vim.inspect(frames))
        return
      end
      if not outer_frame then
        fail("missing outer_analysis frame: " .. vim.inspect(frames))
        return
      end

      request_frame_variables(session, middle_frame, function(middle_variables)
        local prepared = variable_by_name(middle_variables, "prepared")
        if not prepared then
          fail("missing prepared local: " .. vim.inspect(middle_variables))
          return
        end
        if
          variable_by_name(middle_variables, "checkpoint_value")
          or variable_by_name(middle_variables, "payload")
        then
          fail("middle frame showed inner locals: " .. vim.inspect(middle_variables))
          return
        end

        assert_list_children(session, prepared, "prepared", function(prepared_children)
          request_frame_variables(session, outer_frame, function(outer_variables)
            local outer_prepared = variable_by_name(outer_variables, "prepared")
            if not variable_by_name(outer_variables, "x") then
              fail("missing x in outer frame: " .. vim.inspect(outer_variables))
              return
            end
            if not outer_prepared then
              fail("missing prepared in outer frame: " .. vim.inspect(outer_variables))
              return
            end
            if outer_prepared.value ~= "List of 3" then
              fail("prepared parent preview was verbose: " .. vim.inspect(outer_prepared))
              return
            end
            if
              outer_prepared.value:find("original", 1, true)
              or outer_prepared.value:find("prepared_value", 1, true)
              or outer_prepared.value:find("label", 1, true)
            then
              fail("prepared parent preview duplicated children: " .. outer_prepared.value)
              return
            end

            finish_success({
              ok = true,
              current_frame = frame_summary(frame),
              cursor = cursor,
              stack = frame_summaries(frames),
              variables = variable_summaries(variables),
              payload_children = variable_summaries(children),
              middle_frame = frame_summary(middle_frame),
              middle_variables = variable_summaries(middle_variables),
              prepared_children = variable_summaries(prepared_children),
              outer_frame = frame_summary(outer_frame),
              outer_variables = variable_summaries(outer_variables),
            })
          end)
        end)
      end)
    end)
  end)
end

local function request_stack(session, frame, cursor)
  session:request("stackTrace", { threadId = 1 }, function(stack_err, stack_resp)
    if stack_err then
      fail("stackTrace request failed: " .. vim.inspect(stack_err))
      return
    end

    local frames = stack_resp and stack_resp.stackFrames or {}
    local first = frames[1]
    if not first or not expect_inner_frame(first, "first stack frame") then
      return
    end

    local names = {}
    for _, stack_frame in ipairs(frames) do
      table.insert(names, stack_frame.name)
    end
    local stack_names = table.concat(names, "\n")
    if not stack_names:find("middle_analysis", 1, true) then
      fail("missing middle_analysis stack frame: " .. vim.inspect(frames))
      return
    end
    if not stack_names:find("outer_analysis", 1, true) then
      fail("missing outer_analysis stack frame: " .. vim.inspect(frames))
      return
    end

    request_locals(session, frame, cursor, frames)
  end)
end

local deadline = vim.uv.now() + 10000
local finishing = false
local skipped_initial_browser = false
local wait_for_stop

local function finish(frame)
  local source = frame.source or {}
  if
    not skipped_initial_browser
    and tostring(frame.name):find("inner_analysis", 1, true)
    and source.path == SMOKE_HELPER_SOURCE
    and frame.line == 20
  then
    skipped_initial_browser = true
    dap.continue()
    finishing = false
    vim.defer_fn(wait_for_stop, 100)
    return
  end

  if not expect_inner_frame(frame, "current frame") then
    return
  end

  local cursor = vim.api.nvim_win_get_cursor(0)
  local buffer = vim.api.nvim_buf_get_name(0)
  if buffer ~= SMOKE_HELPER_SOURCE then
    fail("nvim-dap did not jump to helper source buffer: " .. buffer)
    return
  end

  if cursor[1] ~= 22 then
    fail("nvim-dap did not show browser line: " .. vim.inspect(cursor))
    return
  end

  local session = dap.session()
  if not session then
    fail("missing dap session")
    return
  end

  request_stack(session, frame, cursor)
end

wait_for_stop = function()
  local session = dap.session()
  local frame = session and session.current_frame
  if frame then
    if finishing then
      return
    end
    finishing = true
    vim.defer_fn(function()
      local stopped = dap.session()
      finish((stopped and stopped.current_frame) or frame)
    end, 100)
    return
  end

  if vim.uv.now() > deadline then
    fail("timed out waiting for package browser stop")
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

dap.listeners.after.event_stopped["r-package-smoke-ui-steal"] = function(session)
  if not session.config or session.config.type ~= "r" then
    return
  end

  vim.defer_fn(function()
    vim.cmd("edit " .. vim.fn.fnameescape(SMOKE_EXPORTED_SOURCE))
    vim.api.nvim_win_set_cursor(0, { 6, 0 })
  end, 5)
end

vim.cmd("edit " .. vim.fn.fnameescape(SMOKE_EXPORTED_SOURCE))
vim.bo.filetype = "r"

dap.run({
  type = "r",
  request = "attach",
  name = "smoke attach to rarr package",
})

write_result({
  ready = true,
})

wait_for_stop()

---@mod dap-r.classic R.nvim console backend for nvim-dap-r

local M = {}

local uv = vim.uv or vim.loop

local defaults = {
  enabled = true,
  package = "daptadap",
  host = "127.0.0.1",
  port = 0,
  metadata_path = nil,
  auto_start = true,
  watch_console = true,
  console = "r-nvim",
  metadata_timeout_ms = 10000,
}

local state = {
  opts = vim.deepcopy(defaults),
  session = nil,
  helper_running = false,
  dap_listeners = false,
  console = {
    bufnr = nil,
    job_id = nil,
    attached = false,
    prompt_generation = 0,
    last_browser_prompt = nil,
    last_browser_key = nil,
    pump_inflight = false,
    pump_after_continue = false,
    pending = nil,
  },
}

local function joinpath(...)
  return table.concat({ ... }, "/")
end

local function default_metadata_path()
  if vim.env.RNVIM_TMPDIR and vim.env.RNVIM_TMPDIR ~= "" then
    return joinpath(vim.env.RNVIM_TMPDIR, "daptadap.json")
  end

  return joinpath(uv.os_tmpdir(), "daptadap.json")
end

local function read_json(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end

  local content = file:read("*a")
  file:close()

  local ok, decoded = pcall(vim.json.decode, content)
  if not ok or type(decoded) ~= "table" then
    return nil
  end

  return decoded
end

local function process_exists(pid)
  if type(pid) ~= "number" or pid <= 0 then
    return true
  end

  if vim.fn.has("unix") == 1 then
    return vim.fn.isdirectory("/proc/" .. pid) == 1
  end

  return true
end

local function r_string(value)
  return vim.fn.json_encode(value)
end

local function notify_error(message)
  vim.schedule(function()
    vim.notify(message, vim.log.levels.ERROR)
  end)
end

local function raw_send(text)
  local console = state.console
  if not console.job_id then
    return false
  end

  local ok, result = pcall(vim.fn.chansend, console.job_id, text)
  return ok and result ~= 0
end

local function strip_ansi(line)
  line = line:gsub("\r", "")
  line = line:gsub("\27%[[0-9;?]*[ -/]*[@-~]", "")
  return line
end

local function browser_prompt(line)
  return strip_ansi(line):match("^%s*Browse%[%d+%]>%s*$") ~= nil
end

local function flush_pending()
  local pending = state.console.pending
  if not pending then
    return true
  end

  local text = pending.text or ""
  if pending.newline ~= false then
    text = text .. "\n"
  end

  state.console.pending = nil
  state.console.last_browser_key = nil
  return raw_send(text)
end

local function send_browser_pump()
  if state.console.pump_inflight then
    state.console.pump_after_continue = true
    return
  end
  if not state.helper_running then
    return
  end
  if not state.session then
    return
  end

  state.console.pump_inflight = true
  state.console.pump_after_continue = false
  if not raw_send('daptadap::dap_pump("browser")\n') then
    state.console.pump_inflight = false
    notify_error("failed to send daptadap browser pump to R console")
  else
    state.console.last_browser_key = nil
  end
end

local function handle_browser_prompt(bufnr, lnum, line)
  local key = tostring(lnum) .. ":" .. strip_ansi(line)
  if key == state.console.last_browser_key and not state.console.pending then
    return
  end

  state.console.last_browser_key = key
  state.console.prompt_generation = state.console.prompt_generation + 1
  state.console.last_browser_prompt = {
    generation = state.console.prompt_generation,
    bufnr = bufnr,
    lnum = lnum,
  }

  if state.console.pending and state.console.pending.prompt == "browser" then
    vim.schedule(flush_pending)
    return
  end

  send_browser_pump()
end

local function scan_console()
  local bufnr = state.console.bufnr
  if not bufnr or not vim.api.nvim_buf_is_loaded(bufnr) then
    return
  end

  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local first = math.max(0, line_count - 30)
  local lines = vim.api.nvim_buf_get_lines(bufnr, first, line_count, false)
  for index, line in ipairs(lines) do
    if browser_prompt(line) then
      handle_browser_prompt(bufnr, first + index, line)
    end
  end
end

local function attach_console_watcher()
  if not state.opts.watch_console then
    return
  end
  if state.console.attached then
    return
  end

  local bufnr = state.console.bufnr
  local ok = pcall(vim.api.nvim_buf_attach, bufnr, false, {
    on_lines = function()
      vim.schedule(scan_console)
    end,
    on_detach = function()
      state.console.attached = false
      state.console.bufnr = nil
      state.console.job_id = nil
      state.console.pending = nil
      state.console.pump_inflight = false
    end,
  })

  if ok then
    state.console.attached = true
  end
end

local function ensure_console()
  if state.opts.console ~= "r-nvim" then
    error("dap-r classic currently supports only console = 'r-nvim'")
  end
  if vim.g.R_Nvim_status ~= 7 then
    error("R.nvim is not ready; start R and wait for nvimcom first")
  end

  local ok_config, r_config = pcall(require, "r.config")
  if not ok_config then
    error("R.nvim config module is not available")
  end
  local config = r_config.get_config()
  if config.external_term ~= "" then
    error("dap-r classic currently supports only R.nvim built-in terminals")
  end
  if config.debug == true then
    error("dap-r classic requires R.nvim debug = false")
  end

  local ok_term, term = pcall(require, "r.term.builtin")
  if not ok_term or type(term.get_buf_nr) ~= "function" then
    error("R.nvim built-in terminal module is not available")
  end

  local bufnr = term.get_buf_nr()
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    error("R.nvim built-in terminal buffer was not found")
  end

  local job_id = vim.b[bufnr].terminal_job_id
  if not job_id then
    error("R.nvim terminal job id was not found")
  end

  state.console.bufnr = bufnr
  state.console.job_id = job_id
  attach_console_watcher()

  return state.console
end

local function send_r_command(command)
  local ok_send, send = pcall(require, "r.send")
  if not ok_send or type(send.cmd) ~= "function" then
    error("R.nvim send module is not available")
  end
  if not send.cmd(command) then
    error("failed to send command to R.nvim")
  end
end

local function valid_session(session)
  return session
    and session.backend == "classic"
    and session.host
    and session.port
    and process_exists(session.pid)
end

local function metadata_path(opts)
  return opts.metadata_path or state.opts.metadata_path or default_metadata_path()
end

local function resolve_session(opts)
  opts = opts or {}
  if opts.host and opts.port then
    return {
      backend = "classic",
      host = opts.host,
      port = opts.port,
    }
  end

  local session = read_json(metadata_path(opts))
  if valid_session(session) then
    return session
  end

  return nil
end

local function setup_dap_listeners()
  if state.dap_listeners then
    return
  end

  local dap = require("dap")
  local key = "dap-r.classic"

  dap.listeners.after.event_r_console_input[key] = function(session, body)
    if not session or not session.config or session.config.backend ~= "classic" then
      return
    end

    local ok = M.queue_console_input(body.text, {
      id = body.id,
      newline = body.newline ~= false,
      prompt = body.prompt or "browser",
      generation = body.generation,
    })

    session:request("rConsoleInputAck", {
      id = body.id,
      success = ok,
    })
  end

  local function continue_flow(session)
    if session and session.config and session.config.backend ~= "classic" then
      return
    end

    local pump_after_continue = state.console.pump_after_continue
    state.console.pump_inflight = false
    if state.console.pending and state.console.pending.prompt == "browser" then
      vim.schedule(scan_console)
      vim.defer_fn(scan_console, 100)
    elseif pump_after_continue then
      state.console.last_browser_key = nil
      state.console.pump_after_continue = false
      vim.schedule(scan_console)
      vim.defer_fn(scan_console, 100)
    end
  end

  local function clear_flow(session)
    if session and session.config and session.config.backend ~= "classic" then
      return
    end
    state.console.pending = nil
    state.console.pump_inflight = false
    state.console.pump_after_continue = false
  end

  dap.listeners.after.event_continued[key] = continue_flow
  dap.listeners.before.event_terminated[key] = clear_flow
  dap.listeners.before.event_exited[key] = clear_flow

  state.dap_listeners = true
end

function M.setup(opts)
  state.opts = vim.tbl_deep_extend("force", defaults, opts or {})
  setup_dap_listeners()
end

function M.start(opts)
  opts = vim.tbl_deep_extend("force", state.opts, opts or {})
  ensure_console()

  local path = metadata_path(opts)
  os.remove(path)

  local command = table.concat({
    "if (!requireNamespace("
      .. r_string(opts.package)
      .. ", quietly = TRUE)) stop("
      .. r_string(opts.package .. " is not installed")
      .. ")",
    opts.package
      .. "::dap_start(host = "
      .. r_string(opts.host)
      .. ", port = "
      .. tostring(opts.port or 0)
      .. ", path_connection = "
      .. r_string(path)
      .. ", path_workspace = "
      .. r_string(vim.fn.getcwd())
      .. ")",
  }, "; ")

  send_r_command(command)

  local timeout = opts.metadata_timeout_ms or defaults.metadata_timeout_ms
  local ok = vim.wait(timeout, function()
    return valid_session(read_json(path))
  end, 100)
  if not ok then
    error("timed out waiting for daptadap metadata")
  end

  state.session = read_json(path)
  state.helper_running = true
  return state.session
end

function M.adapter(callback, config)
  setup_dap_listeners()
  ensure_console()

  local session = resolve_session(config)
  if not session and state.opts.auto_start ~= false then
    session = M.start(config)
  end
  if not session then
    error("no active daptadap classic DAP session found")
  end

  state.session = session
  state.helper_running = true
  callback({
    type = "server",
    host = session.host,
    port = assert(session.port, "classic DAP session is missing a port"),
    enrich_config = function(dap_config, on_config)
      dap_config.cwd = dap_config.cwd or vim.fn.getcwd()
      local current_file = vim.api.nvim_buf_get_name(0)
      if current_file ~= "" then
        dap_config.program = dap_config.program or current_file
      end
      on_config(dap_config)
    end,
    options = {
      source_filetype = "r",
    },
  })
end

function M.attach(opts)
  local dap = require("dap")
  dap.run(vim.tbl_extend("force", {
    type = "r",
    request = "attach",
    name = "Attach to R console",
    backend = "classic",
  }, opts or {}))
end

function M.debug_source(path, opts)
  opts = opts or {}
  ensure_console()
  if not state.helper_running and state.opts.auto_start ~= false then
    M.start(opts)
  end

  local command = state.opts.package
    .. "::dap_debug_source("
    .. r_string(path)
    .. ", local = "
    .. (opts.local_scope and "TRUE" or "FALSE")
    .. ")"
  send_r_command(command)
end

function M.queue_console_input(text, opts)
  opts = opts or {}
  ensure_console()

  if state.console.pending then
    return false
  end

  state.console.pending = {
    id = opts.id,
    text = text or "",
    newline = opts.newline ~= false,
    prompt = opts.prompt or "browser",
    generation = opts.generation,
  }

  if
    state.console.pending.prompt == "browser"
    and state.console.last_browser_prompt
    and not state.console.pump_inflight
  then
    vim.schedule(flush_pending)
  end

  return true
end

function M.clear_pending_console_input()
  state.console.pending = nil
end

return M

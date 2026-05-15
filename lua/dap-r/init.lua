---@mod dap-r R extension for nvim-dap backed by rarr

local M = {}

local uv = vim.uv or vim.loop

local defaults = {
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
}

local state = {
  opts = vim.deepcopy(defaults),
  current_session = nil,
}

local function load_dap()
  local ok, dap = pcall(require, "dap")
  assert(ok, "nvim-dap is required to use dap-r")
  return dap
end

local function joinpath(...)
  return table.concat({ ... }, "/")
end

local function default_metadata_path()
  if vim.env.RNVIM_TMPDIR and vim.env.RNVIM_TMPDIR ~= "" then
    return joinpath(vim.env.RNVIM_TMPDIR, "rarr-dap-session.json")
  end

  if vim.env.XDG_RUNTIME_DIR and vim.env.XDG_RUNTIME_DIR ~= "" then
    return joinpath(vim.env.XDG_RUNTIME_DIR, "rarr", "dap-session.json")
  end

  return joinpath(uv.os_tmpdir(), "rarr-dap-session.json")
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

local function session_from_rarr_nvim()
  if not state.opts.integrate_rarr_nvim then
    return nil
  end

  local ok, rarr = pcall(require, "rarr")
  if not ok or type(rarr.dap_session) ~= "function" then
    return nil
  end

  local session = rarr.dap_session()
  if type(session) == "table" and session.host and session.port then
    return session
  end

  return nil
end

local function session_from_metadata(path)
  local session = read_json(path)
  if not session or not session.host or not session.port then
    return nil
  end
  if not process_exists(session.pid) then
    return nil
  end

  return session
end

local function resolve_session(opts)
  opts = opts or {}

  if opts.host and opts.port then
    return {
      host = opts.host,
      port = opts.port,
    }
  end

  local rarr = vim.tbl_deep_extend("force", state.opts.rarr, opts.rarr or {})
  if rarr.host and rarr.port then
    return {
      host = rarr.host,
      port = rarr.port,
    }
  end

  local session = session_from_rarr_nvim()
  if session then
    return session
  end

  return session_from_metadata(rarr.metadata_path or default_metadata_path())
end

local function enrich_config(config, on_config)
  config.cwd = config.cwd or vim.fn.getcwd()

  local current_file = vim.api.nvim_buf_get_name(0)
  if current_file ~= "" then
    config.program = config.program or current_file
  end

  on_config(config)
end

local function server_adapter(session)
  return {
    type = "server",
    host = session.host,
    port = assert(session.port, "rarr DAP session is missing a port"),
    enrich_config = enrich_config,
    options = {
      source_filetype = "r",
    },
  }
end

local function start_rarr(callback, config)
  local rarr = vim.tbl_deep_extend("force", state.opts.rarr, config.rarr or {})
  local metadata_path = rarr.metadata_path or vim.fn.tempname() .. "-rarr-dap.json"
  local args = vim.deepcopy(rarr.args or {})

  vim.list_extend(args, {
    "--dap",
    "--dap-host",
    rarr.host or "127.0.0.1",
    "--dap-port",
    tostring(rarr.port or 0),
    "--dap-metadata",
    metadata_path,
  })

  local command = vim.list_extend({ rarr.command }, args)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[bufnr].bufhidden = "wipe"

  local job
  vim.api.nvim_buf_call(bufnr, function()
    job = vim.fn.termopen(command, {
      cwd = config.cwd or vim.fn.getcwd(),
    })
  end)

  if job <= 0 then
    error("failed to start rarr for DAP launch")
  end

  local deadline = uv.now() + 5000
  local function poll()
    local session = session_from_metadata(metadata_path)
    if session then
      session.job = job
      session.bufnr = bufnr
      state.current_session = session
      callback(server_adapter(session))
      return
    end

    if uv.now() > deadline then
      vim.fn.jobstop(job)
      error("timed out waiting for rarr DAP metadata")
    end

    vim.defer_fn(poll, 100)
  end

  poll()
end

local function register_configurations(dap)
  if not state.opts.configurations then
    return
  end

  for _, filetype in ipairs(state.opts.filetypes) do
    dap.configurations[filetype] = dap.configurations[filetype] or {}
    table.insert(dap.configurations[filetype], {
      type = "r",
      request = "attach",
      name = "Attach to rarr",
    })
    table.insert(dap.configurations[filetype], {
      type = "r",
      request = "launch",
      name = "Launch rarr",
    })
  end
end

function M.current_session()
  return state.current_session
end

function M.attach(opts)
  local dap = load_dap()
  local session = resolve_session(opts)
  if not session then
    error("no active rarr DAP session found")
  end

  state.current_session = session
  dap.run(vim.tbl_extend("force", {
    type = "r",
    request = "attach",
    name = "Attach to rarr",
  }, opts or {}))
end

function M.launch(opts)
  local dap = load_dap()
  dap.run(vim.tbl_extend("force", {
    type = "r",
    request = "launch",
    name = "Launch rarr",
  }, opts or {}))
end

function M.debug_source(opts)
  opts = opts or {}
  local current_file = vim.api.nvim_buf_get_name(0)
  local program = opts.program or (current_file ~= "" and current_file or nil)
  if not program then
    error("debug_source requires a file-backed buffer or opts.program")
  end

  return M.attach(vim.tbl_extend("force", {
    program = program,
  }, opts))
end

function M.setup(opts)
  local dap = load_dap()
  state.opts = vim.tbl_deep_extend("force", defaults, opts or {})

  dap.adapters.r = function(callback, config)
    local request = config.request or state.opts.rarr.mode

    if request == "launch" then
      start_rarr(callback, config)
      return
    end

    local session = resolve_session(config)
    if not session and state.opts.rarr.mode == "auto" then
      start_rarr(callback, config)
      return
    end
    if not session then
      error("no active rarr DAP session found")
    end

    state.current_session = session
    callback(server_adapter(session))
  end

  register_configurations(dap)
end

return M

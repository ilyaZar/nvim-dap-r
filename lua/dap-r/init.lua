---@mod dap-r R extension for nvim-dap backed by rarr or R.nvim

local M = {}

local uv = vim.uv or vim.loop

local defaults = {
  backend = "rarr",
  rarr = {
    command = "rarr",
    args = {},
    mode = "auto",
    host = "127.0.0.1",
    port = nil,
    metadata_path = nil,
  },
  classic = {
    enabled = true,
    package = "daptadap",
    host = "127.0.0.1",
    port = 0,
    metadata_path = nil,
    auto_start = true,
    watch_console = true,
    console = "r-nvim",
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
    focus_delay_ms = 30,
  },
}

local state = {
  opts = vim.deepcopy(defaults),
  current_session = nil,
  current_sessions = {
    rarr = nil,
    classic = nil,
  },
  source_window_switchbuf = nil,
  source_window_seen_sessions = setmetatable({}, { __mode = "k" }),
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

local function session_backend(session)
  return (session.config and session.config.backend) or "rarr"
end

local function active_r_session(dap, backend)
  local focused = dap.session and dap.session()
  if
    focused
    and focused.config
    and focused.config.type == "r"
    and (backend == nil or session_backend(focused) == backend)
  then
    return focused
  end

  if type(dap.sessions) ~= "function" then
    return nil
  end

  for _, session in pairs(dap.sessions()) do
    if
      session.config
      and session.config.type == "r"
      and (backend == nil or session_backend(session) == backend)
    then
      return session
    end
  end
end

local function stopped_r_session(dap)
  local session = active_r_session(dap)
  if not session then
    return nil
  end

  if session.stopped_thread_id or session.current_frame then
    return session
  end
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
      state.current_sessions.rarr = session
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

local function ensure_configuration(configs, config)
  for _, existing in ipairs(configs) do
    if
      existing.type == config.type
      and existing.request == config.request
      and existing.name == config.name
    then
      return
    end
  end

  table.insert(configs, config)
end

local function register_configurations(dap)
  if not state.opts.configurations then
    return
  end

  for _, filetype in ipairs(state.opts.filetypes) do
    dap.configurations[filetype] = dap.configurations[filetype] or {}
    ensure_configuration(dap.configurations[filetype], {
      type = "r",
      request = "attach",
      name = "Attach to rarr",
      backend = "rarr",
    })
    ensure_configuration(dap.configurations[filetype], {
      type = "r",
      request = "launch",
      name = "Launch rarr",
      backend = "rarr",
    })
    if state.opts.classic and state.opts.classic.enabled ~= false then
      ensure_configuration(dap.configurations[filetype], {
        type = "r",
        request = "attach",
        name = "Attach to R console",
        backend = "classic",
      })
      ensure_configuration(dap.configurations[filetype], {
        type = "r",
        request = "attach",
        name = "Debug R source in console",
        backend = "classic",
        program = "${file}",
      })
    end
  end
end

local function source_window_switchbuf(bufnr, line, column)
  local function valid_source_win(win)
    if not vim.api.nvim_win_is_valid(win) then
      return false
    end

    local config = vim.api.nvim_win_get_config(win)
    if config.relative ~= "" then
      return false
    end

    local buf = vim.api.nvim_win_get_buf(win)
    local filetype = vim.bo[buf].filetype
    if vim.bo[buf].buftype ~= "" then
      return false
    end
    if filetype:match("^dap") or filetype:match("^dapui_") then
      return false
    end

    return true
  end

  local function add_candidate(candidates, seen, win)
    if win ~= 0 and valid_source_win(win) and not seen[win] then
      seen[win] = true
      table.insert(candidates, win)
    end
  end

  local candidates = {}
  local seen = {}
  add_candidate(candidates, seen, vim.api.nvim_get_current_win())
  add_candidate(candidates, seen, vim.fn.win_getid(vim.fn.winnr("#")))

  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    add_candidate(candidates, seen, win)
  end

  local win = candidates[1] or vim.api.nvim_get_current_win()
  vim.api.nvim_set_current_win(win)
  vim.api.nvim_win_set_buf(win, bufnr)
  vim.api.nvim_win_set_cursor(win, { line, math.max((column or 1) - 1, 0) })
end

local function setup_source_window(dap)
  local opts = state.opts.source_window
  local listener_key = "dap-r-source-window"
  local r_defaults = dap.defaults.r

  local function clear_source_window_switchbuf()
    if rawget(r_defaults, "switchbuf") == state.source_window_switchbuf then
      r_defaults.switchbuf = nil
    end
    state.source_window_switchbuf = nil
  end

  if opts == false or (type(opts) == "table" and opts.enabled == false) then
    clear_source_window_switchbuf()
    dap.listeners.after.event_stopped[listener_key] = nil
    return
  end
  if type(opts) ~= "table" then
    opts = defaults.source_window
  end

  local configured_switchbuf = opts.switchbuf
  if configured_switchbuf == false then
    clear_source_window_switchbuf()
  else
    local current_switchbuf = rawget(r_defaults, "switchbuf")
    if
      configured_switchbuf ~= nil
      or current_switchbuf == nil
      or current_switchbuf == state.source_window_switchbuf
    then
      r_defaults.switchbuf = configured_switchbuf or source_window_switchbuf
      state.source_window_switchbuf = r_defaults.switchbuf
    end
  end

  if opts.focus_on_stop == false then
    dap.listeners.after.event_stopped[listener_key] = nil
    return
  end

  dap.listeners.after.event_stopped[listener_key] = function(session)
    if not session.config or session.config.type ~= "r" then
      return
    end

    local first_stop = not state.source_window_seen_sessions[session]
    state.source_window_seen_sessions[session] = true

    vim.defer_fn(function()
      if not session.current_frame then
        return
      end

      local current_buf = vim.api.nvim_get_current_buf()
      if
        not first_stop
        and vim.bo[current_buf].filetype == "rarr_console"
      then
        return
      end

      if type(dap.set_session) == "function" then
        dap.set_session(session)
      end
      if type(dap.focus_frame) == "function" then
        dap.focus_frame()
      end
    end, opts.focus_delay_ms or 30)
  end
end

function M.current_session(backend)
  if backend then
    return state.current_sessions[backend]
  end

  return state.current_session
end

function M.is_active(backend)
  local ok, dap = pcall(require, "dap")
  if not ok then
    return false
  end

  return active_r_session(dap, backend) ~= nil
end

function M.start(opts)
  opts = opts or {}

  local dap = load_dap()
  local active = active_r_session(dap, "rarr")
  if active then
    if active.stopped_thread_id then
      dap.continue()
    end
    return active
  end

  if resolve_session(opts) then
    return M.attach(opts)
  end

  if state.opts.rarr.mode == "attach" then
    error("no active rarr DAP session found")
  end

  return M.launch(opts)
end

function M.attach(opts)
  local dap = load_dap()
  local active = active_r_session(dap, "rarr")
  if active then
    return active
  end

  local session = resolve_session(opts)
  if not session then
    error("no active rarr DAP session found")
  end

  state.current_session = session
  state.current_sessions.rarr = session
  dap.run(vim.tbl_extend("force", {
    type = "r",
    request = "attach",
    name = "Attach to rarr",
    backend = "rarr",
  }, opts or {}))
end

function M.launch(opts)
  local dap = load_dap()
  dap.run(vim.tbl_extend("force", {
    type = "r",
    request = "launch",
    name = "Launch rarr",
    backend = "rarr",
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

function M.classic_start(opts)
  return require("dap-r.classic").start(opts)
end

function M.classic_attach(opts)
  local dap = load_dap()
  return dap.run(vim.tbl_extend("force", {
    type = "r",
    request = "attach",
    name = "Attach to R console",
    backend = "classic",
  }, opts or {}))
end

function M.classic_debug_source(opts)
  opts = opts or {}
  local current_file = vim.api.nvim_buf_get_name(0)
  local program = opts.program or (current_file ~= "" and current_file or nil)
  if not program then
    error("classic_debug_source requires a file-backed buffer or opts.program")
  end

  return require("dap-r.classic").debug_source(program, opts)
end

function M.setup(opts)
  local dap = load_dap()
  state.opts = vim.tbl_deep_extend("force", defaults, opts or {})
  require("dap-r.classic").setup(state.opts.classic)

  dap.adapters.r = function(callback, config)
    local backend = config.backend or state.opts.backend or "rarr"

    if backend == "classic" then
      require("dap-r.classic").adapter(callback, config)
      return
    end
    if backend ~= "rarr" then
      error("unsupported dap-r backend: " .. tostring(backend))
    end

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
    state.current_sessions.rarr = session
    callback(server_adapter(session))
  end

  setup_source_window(dap)
  register_configurations(dap)
  if state.opts.commands then
    M.create_user_commands()
  else
    M.delete_user_commands()
  end
  if state.opts.keymaps then
    M.setup_keymap_autocmds(state.opts.keymaps)
  else
    vim.api.nvim_create_augroup("DapRKeymaps", { clear = true })
  end
  if state.opts.debug_keymaps then
    M.setup_debug_keymap_autocmds(state.opts.debug_keymaps)
  else
    vim.api.nvim_create_augroup("DapRDebugKeymaps", { clear = true })
  end
end

function M.setup_keymaps(bufnr, keymaps)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  keymaps = vim.tbl_extend("force", {
    start = "<leader>dc",
    breakpoint = "<leader>db",
  }, keymaps or {})

  if keymaps.start then
    vim.keymap.set("n", keymaps.start, function()
      M.start()
    end, {
      buffer = bufnr,
      desc = "R DAP start",
      silent = true,
    })
  end

  if keymaps.breakpoint then
    vim.keymap.set("n", keymaps.breakpoint, function()
      load_dap().toggle_breakpoint()
    end, {
      buffer = bufnr,
      desc = "R DAP breakpoint",
      silent = true,
    })
  end
end

function M.setup_debug_keymaps(bufnr, keymaps)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  keymaps = vim.tbl_extend("force", defaults.debug_keymaps, keymaps or {})
  if keymaps.enabled == false then
    return
  end

  local function dap_action_or_key(lhs, callback)
    return function()
      local ok, dap = pcall(require, "dap")
      if ok and stopped_r_session(dap) then
        vim.schedule(function()
          callback(dap)
        end)
        return "<Ignore>"
      end

      return lhs
    end
  end

  local debug_maps = {
    {
      name = "step_over",
      desc = "R DAP step over",
      callback = function(dap)
        dap.step_over()
      end,
    },
    {
      name = "step_into",
      desc = "R DAP step into",
      callback = function(dap)
        dap.step_into()
      end,
    },
    {
      name = "step_out",
      desc = "R DAP step out",
      callback = function(dap)
        dap.step_out()
      end,
    },
    {
      name = "continue",
      desc = "R DAP continue",
      callback = function(dap)
        dap.continue()
      end,
    },
  }

  for _, map in ipairs(debug_maps) do
    local lhs = keymaps[map.name]
    if lhs then
      vim.keymap.set("n", lhs, dap_action_or_key(lhs, map.callback), {
        buffer = bufnr,
        desc = map.desc,
        expr = true,
        silent = true,
      })
    end
  end
end

function M.setup_keymap_autocmds(keymaps)
  local group = vim.api.nvim_create_augroup("DapRKeymaps", { clear = true })
  local maps = type(keymaps) == "table" and keymaps or {}

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = state.opts.filetypes,
    callback = function(event)
      M.setup_keymaps(event.buf, maps)
    end,
  })
end

function M.setup_debug_keymap_autocmds(keymaps)
  local group = vim.api.nvim_create_augroup("DapRDebugKeymaps", { clear = true })
  local maps = type(keymaps) == "table" and keymaps or {}

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = state.opts.filetypes,
    callback = function(event)
      M.setup_debug_keymaps(event.buf, maps)
    end,
  })
end

function M.delete_user_commands()
  if not vim.api.nvim_del_user_command then
    return
  end

  for _, name in ipairs({
    "DapRStart",
    "DapRAttach",
    "DapRLaunch",
    "DapRDebugSource",
    "DapRClassicStart",
    "DapRClassicAttach",
    "DapRClassicDebugSource",
  }) do
    pcall(vim.api.nvim_del_user_command, name)
  end
end

function M.create_user_commands()
  if not vim.api.nvim_create_user_command then
    return
  end

  local function command(callback)
    return function()
      local ok, err = pcall(callback)
      if not ok then
        vim.notify(err, vim.log.levels.ERROR)
      end
    end
  end

  vim.api.nvim_create_user_command(
    "DapRStart",
    command(function()
      M.start()
    end),
    {
      desc = "Attach to active rarr or launch rarr for DAP",
      nargs = 0,
      force = true,
    }
  )

  vim.api.nvim_create_user_command(
    "DapRAttach",
    command(function()
      M.attach()
    end),
    {
      desc = "Attach nvim-dap to the active rarr session",
      nargs = 0,
      force = true,
    }
  )

  vim.api.nvim_create_user_command(
    "DapRLaunch",
    command(function()
      M.launch()
    end),
    {
      desc = "Launch rarr and attach nvim-dap",
      nargs = 0,
      force = true,
    }
  )

  vim.api.nvim_create_user_command(
    "DapRDebugSource",
    command(function()
      M.debug_source()
    end),
    {
      desc = "Attach nvim-dap to rarr using the current source file",
      nargs = 0,
      force = true,
    }
  )

  vim.api.nvim_create_user_command(
    "DapRClassicStart",
    command(function()
      M.classic_start()
    end),
    {
      desc = "Start the daptadap helper in the active R.nvim console",
      nargs = 0,
      force = true,
    }
  )

  vim.api.nvim_create_user_command(
    "DapRClassicAttach",
    command(function()
      M.classic_attach()
    end),
    {
      desc = "Attach nvim-dap to the active R.nvim classic session",
      nargs = 0,
      force = true,
    }
  )

  vim.api.nvim_create_user_command(
    "DapRClassicDebugSource",
    command(function()
      M.classic_debug_source()
    end),
    {
      desc = "Source the current file through daptadap",
      nargs = 0,
      force = true,
    }
  )
end

return M

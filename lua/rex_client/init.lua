local agents = require("rex_client.agents")
local claude = require("rex_client.claude")
local control = require("rex_client.control")
local ghostty = require("rex_client.ghostty")
local session = require("rex_client.session")
local sidebar = require("rex_client.sidebar")
local view = require("rex_client.view")

local M = {}

local SHELL_FLAVOR = "com.superlogical.terminal.shell"

local connection, socket_path, last_blocked
local neovim_focused = true

local function notify_error(message)
  vim.notify("Rex: " .. message, vim.log.levels.ERROR)
end

local function is_looking_at(block_id)
  return neovim_focused and vim.b.rex_block == block_id
end

local function notify_blocked(agent)
  if is_looking_at(agent.block_id) then
    return
  end
  local title = ("%s in %s needs you"):format(agent.app, agent.session)
  local message = agent.message:gsub("%c+", " ")
  if not neovim_focused and vim.env.SSH_TTY then
    -- notify-send would show the popup on the remote computer. OSC 9 asks your own terminal.
    return vim.api.nvim_ui_send(("\27]9;%s: %s\27\\"):format(title:gsub("%c+", " "), message))
  end
  if neovim_focused or vim.fn.executable("notify-send") == 0 then
    local detail = message ~= "" and ": " .. message or ""
    return vim.notify(title .. detail, vim.log.levels.WARN)
  end
  local body = message:gsub("&", "&amp;"):gsub("<", "&lt;")
  vim.system(
    { "notify-send", "--app-name=Neovim", "--", title, body },
    { text = true },
    vim.schedule_wrap(function(result)
      if result.code ~= 0 then
        notify_error("couldn't show a desktop popup: " .. result.stderr)
      end
    end)
  )
end

local function visit_current()
  if vim.b.rex_block and is_looking_at(vim.b.rex_block) then
    agents.visit(vim.b.rex_block)
  end
end

local function watch_agents()
  agents.setup({
    on_blocked = notify_blocked,
    on_change = function()
      visit_current()
      sidebar.render()
      session.update_names()
    end,
  })
  local group = vim.api.nvim_create_augroup("RexClientAgents", { clear = true })
  vim.api.nvim_create_autocmd({ "FocusGained", "FocusLost" }, {
    group = group,
    callback = function(event)
      neovim_focused = event.event == "FocusGained"
      visit_current()
    end,
  })
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter" }, {
    group = group,
    callback = visit_current,
  })
end

local function find_socket()
  local server = vim.env.REX_SERVER
  if server and server ~= "" then
    local path = server:match("^unix://(.+)") or server:match("^/.+")
    return path and vim.uri_decode(path)
  end
  return (vim.env.XDG_RUNTIME_DIR or "/run/user/" .. vim.uv.getuid()) .. "/rex/server.sock"
end

local function with_connection(action)
  if connection then
    if not connection.connected then
      return notify_error("still reconnecting")
    end
    return action()
  end
  local problem = ghostty.check()
  if problem then
    return notify_error(problem)
  end
  socket_path = find_socket()
  if not socket_path then
    return notify_error("REX_SERVER must be a unix socket, not " .. vim.env.REX_SERVER)
  end
  watch_agents()
  local first = true
  connection = control.connect(socket_path, {
    on_connect = function(welcome)
      agents.sync(connection, notify_error)
      if first then
        first = false
        claude.install()
        action()
      else
        if not welcome.resumed then
          view.reattach_all()
        end
        session.attach_all()
      end
    end,
    on_event = function(event)
      session.on_event(event)
      agents.on_event(event)
    end,
    on_error = function(message)
      connection = nil
      notify_error(message)
    end,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("RexClientExit", { clear = true }),
    callback = function()
      view.close_all()
      if connection then
        connection.close()
      end
    end,
  })
end

local function call(method, payload, action)
  connection.call(method, payload, function(err, result)
    if err then
      return notify_error(err.message)
    end
    action(result)
  end)
end

local function shell()
  return { block = { flavor = SHELL_FLAVOR, options = { cwd = vim.fn.getcwd() } } }
end

local function create(label)
  local windows = { { layout = shell() } }
  call("session.create", { label = label, initial_windows = windows }, function(created)
    session.open(connection, socket_path, created.session_id, label)
  end)
end

local function in_pane(action)
  local current, block_id = session.current()
  if not current then
    return notify_error("this isn't a Rex terminal")
  end
  action(current, block_id)
end

local function split(direction)
  in_pane(function(current, block_id)
    current.command("session.new_split", {
      anchor_id = block_id,
      direction = direction,
      side = "after",
      layout = shell(),
      focus = true,
    }, true)
  end)
end

function M.sessions(callback)
  with_connection(function()
    call("session.list", {}, function(result)
      callback(result.sessions or {})
    end)
  end)
end

function M.open(label)
  M.sessions(function(sessions)
    for _, listed in ipairs(sessions) do
      if listed.label == label then
        return session.open(connection, socket_path, listed.session_id, label)
      end
    end
    create(label)
  end)
end

function M.pick()
  M.sessions(function(sessions)
    local choices = vim.list_extend({}, sessions)
    choices[#choices + 1] = { new = true, label = "+ New session" }
    vim.ui.select(choices, {
      prompt = "Rex sessions (:RexHelp for help)",
      format_item = function(choice)
        return choice.label
      end,
    }, function(choice)
      if not choice then
        return
      end
      if not choice.new then
        return session.open(connection, socket_path, choice.session_id, choice.label)
      end
      local default = vim.fs.basename(vim.fn.getcwd())
      vim.ui.input({ prompt = "Session name: ", default = default }, function(label)
        if label and label ~= "" then
          M.open(label)
        end
      end)
    end)
  end)
end

function M.new_tab()
  in_pane(function(current)
    current.command("session.new_window", { layout = shell() }, true)
  end)
end

function M.split_right()
  split("horizontal")
end

function M.split_below()
  split("vertical")
end

function M.zoom()
  in_pane(function(current, block_id)
    current.command("session.zoom_block", { block_id = block_id })
  end)
end

function M.end_program()
  in_pane(function(current, block_id)
    current.command("block.close", { block_id = block_id, undoable = true })
  end)
end

function M.undo()
  with_connection(function()
    call("client.undo_close", {}, function(restored)
      if not session.is_open(restored.session_id) then
        session.open(connection, socket_path, restored.session_id, "session", true)
      end
    end)
  end)
end

local function switch_session(step)
  M.sessions(function(sessions)
    local current = session.recent()
    local position = 0
    for index, listed in ipairs(sessions) do
      if current and listed.session_id == current.session_id then
        position = index
      end
    end
    local target = sessions[(position - 1 + step) % #sessions + 1]
    if target then
      session.switch(connection, socket_path, target.session_id, target.label)
    end
  end)
end

function M.next_session()
  switch_session(1)
end

function M.previous_session()
  switch_session(-1)
end

local function go_to_agent(agent)
  session.go_to(connection, socket_path, agent)
end

function M.toggle_agents()
  with_connection(function()
    sidebar.toggle(go_to_agent)
  end)
end

function M.next_blocked()
  with_connection(function()
    local blocked = vim.tbl_filter(function(agent)
      return agent.state == "blocked"
    end, agents.list())
    if #blocked == 0 then
      return vim.notify("Rex: No agent is blocked")
    end
    local position = 0
    for index, agent in ipairs(blocked) do
      if agent.block_id == vim.b.rex_block then
        position = index
        break
      elseif agent.block_id == last_blocked then
        position = index
      end
    end
    local agent = blocked[position % #blocked + 1]
    last_blocked = agent.block_id
    go_to_agent(agent)
  end)
end

function M.connection()
  return connection
end

return M

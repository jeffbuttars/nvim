local agents = require("rex_client.agents")
local session = require("rex_client.session")

local M = {}

local CLAUDE = "claude"
local CLAUDE_APP = "claude-code"
local PASTE_START, PASTE_END = "\27[200~", "\27[201~"

local installed, starting = false, false

local function notify(message, level)
  vim.notify("Rex: " .. message, level or vim.log.levels.WARN)
end

local function prefer_tab(current, found)
  local tab_blocks = current.tab_blocks(vim.api.nvim_get_current_tabpage())
  local in_tab = vim.tbl_filter(function(agent)
    return vim.list_contains(tab_blocks, agent.block_id)
  end, found)
  return #in_tab > 0 and in_tab or found
end

-- A finished Claude leaves its status behind, and its terminal may be a plain shell by now.
local function find(current, callback)
  local candidates = vim.tbl_filter(function(agent)
    return agent.app == CLAUDE_APP and agent.session_id == current.session_id
  end, agents.list())
  local waiting, running, problem = #candidates, {}, nil
  local function finish()
    if problem then
      return notify(problem, vim.log.levels.ERROR)
    end
    callback(prefer_tab(
      current,
      vim.tbl_filter(function(agent)
        return running[agent.block_id]
      end, candidates)
    ))
  end
  if waiting == 0 then
    return finish()
  end
  for _, agent in ipairs(candidates) do
    current.running_pids(agent.block_id, function(err, pids)
      if err and err.code ~= "not_found" then
        problem = err.message
      elseif not err then
        running[agent.block_id] = agent.starting or pids[agent.owner_pid or 0]
      end
      waiting = waiting - 1
      if waiting == 0 then
        finish()
      end
    end)
  end
end

local function pick(found, on_none, action)
  if #found == 0 then
    return on_none()
  elseif #found == 1 then
    return action(found[1])
  end
  vim.ui.select(found, {
    prompt = "Which Claude?",
    format_item = function(agent)
      local number = 1
      for index, other in ipairs(found) do
        if other.block_id == agent.block_id then
          number = index
        end
      end
      return ("%d. %s  %s"):format(number, agent.state, agent.message)
    end,
  }, function(agent)
    if agent then
      action(agent)
    end
  end)
end

local function choose(current, on_none, action)
  find(current, function(found)
    pick(found, on_none, action)
  end)
end

local function start(current)
  if starting then
    return
  end
  local path = vim.fn.exepath(CLAUDE)
  if path == "" then
    return notify("the claude command wasn't found", vim.log.levels.ERROR)
  end
  local shell_command = { vim.o.shell, "-ic", "exec " .. vim.fn.shellescape(path) }
  starting = true
  current.command(
    "session.new_split",
    {
      anchor_id = current.anchor(vim.api.nvim_get_current_tabpage()),
      direction = "horizontal",
      side = "after",
      layout = {
        block = {
          flavor = "com.superlogical.terminal.shell",
          options = { command = shell_command, cwd = vim.fn.getcwd() },
        },
      },
      focus = true,
    },
    true,
    function(result)
      starting = false
      if result then
        -- Claude takes a second or two to report itself.
        agents.expect(current.session_id, result.block_ids[1], CLAUDE_APP)
      end
    end
  )
end

local function toggle(current)
  choose(current, function()
    start(current)
  end, function(agent)
    if not current.is_visible(agent.block_id) then
      current.go_to(agent.block_id)
    elseif not current.hide(agent.block_id) then
      notify("Claude is the only window open, so it stays")
    end
  end)
end

local function send(current, options)
  local cli = require("sidekick.cli")
  local message, text = "", options.text
  if not text then
    if not options.msg and not options.prompt and vim.fn.mode():match("[vV\22]") then
      options.msg = "{selection}"
    end
    message, text = cli.render(options)
    if message == "" or not text then
      return notify("nothing to send")
    end
  end
  message = require("sidekick.config").get_tool(CLAUDE):format(text)
  choose(current, function()
    notify("there's no Claude in this session yet, start one first")
  end, function(agent)
    if vim.fn.mode():match("[vV\22]") then
      vim.cmd.normal({ vim.fn.mode(), bang = true })
    end
    -- Without the escape character, the text can't end the paste early.
    local pasted = PASTE_START .. message:gsub("\27", "") .. PASTE_END
    current.write(agent.block_id, pasted .. (options.submit and "\r" or " "))
    if options.focus ~= false then
      current.go_to(agent.block_id)
    end
  end)
end

function M.install()
  local ok, cli = pcall(require, "sidekick.cli")
  if installed or not ok then
    return
  end
  installed = true
  local sidekick_toggle, sidekick_send = cli.toggle, cli.send
  cli.toggle = function(options)
    local name = type(options) == "string" and options or (options or {}).name
    local current = session.recent()
    if name == CLAUDE and current then
      return toggle(current)
    end
    return sidekick_toggle(options)
  end
  cli.send = function(options)
    options = type(options) == "string" and { msg = options } or options or {}
    local name = options.name or (options.filter or {}).name
    local current = session.recent()
    if (name == nil or name == CLAUDE) and current then
      return send(current, options)
    end
    return sidekick_send(options)
  end
end

return M

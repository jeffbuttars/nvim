local ghostty = require("rex_client.ghostty")
local prefix = require("rex_client.prefix")
local stream = require("rex_client.stream")

local M = {}

local HISTORY_LINES = 10000
local CLEAR_TERMINAL = "\27[?1049l\27c\27[3J"
local TERMINAL = "com.superlogical.terminal."

local views = {}

local function hex(color)
  return color and ("#%06x"):format(color)
end

local function theme()
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  local palette = {}
  for index = 0, 15 do
    local color = vim.g["terminal_color_" .. index]
    if type(color) == "string" and color:match("^#%x%x%x%x%x%x$") then
      palette[#palette + 1] = index .. "=" .. color
    end
  end
  return {
    foreground = hex(normal.fg),
    background = hex(normal.bg),
    palette = #palette > 0 and palette or nil,
    scheme = vim.o.background,
  }
end

local function text_area(window)
  local info = vim.fn.getwininfo(window)[1]
  return { columns = math.max(info.width - info.textoff, 1), rows = math.max(info.height, 1) }
end

local function hide_columns(window)
  local options = { scope = "local", win = window }
  for _, name in ipairs({ "number", "relativenumber", "cursorline", "cursorcolumn" }) do
    vim.api.nvim_set_option_value(name, false, options)
  end
  vim.api.nvim_set_option_value("signcolumn", "no", options)
end

local function without_answers(data)
  return (
    data
      :gsub("\27P.-\27\\", "")
      :gsub("\27%].-\27\\", "")
      :gsub("\27%[[?>=][%d;:]*%$?[%a]", "")
      :gsub("\27%[%d+;%d+R", "")
      :gsub("\27%[0n", "")
  )
end

local function create(connection, path, target)
  local view = { target = target }
  local buffer = vim.api.nvim_create_buf(false, true)
  view.buffer = buffer
  vim.bo[buffer].bufhidden = "hide"
  vim.b[buffer].rex_block = target.block_id
  vim.b[buffer].term_title = target.label
  local channel, feeding, answering_late, sent_size, warned
  local queue, flush_scheduled, attached = {}, false, false

  local function set_state(state)
    if vim.api.nvim_buf_is_valid(buffer) then
      vim.b[buffer].rex_state = state
      vim.cmd.redrawstatus()
    end
  end

  local function call(method, args, callback)
    connection.call(TERMINAL .. method, {
      session_id = target.session_id,
      block_id = target.block_id,
      args = args,
    }, callback)
  end

  local function type_text(data)
    if feeding or vim.b[buffer].rex_state == "exited" then
      return
    end
    if answering_late then
      data = without_answers(data)
      if data == "" then
        return
      end
    end
    if not connection.connected then
      if not warned then
        warned = true
        vim.notify("Rex: not connected, so typing is ignored", vim.log.levels.WARN)
      end
      return
    end
    warned = false
    -- client.action runs in order. Calling terminal.write directly scrambles fast typing.
    connection.call("client.action", {
      action = TERMINAL .. "write",
      session_id = target.session_id,
      block_id = target.block_id,
      args = { data = data },
    })
  end

  local function show(output)
    if not vim.api.nvim_buf_is_valid(buffer) then
      return
    end
    -- Neovim answers terminal queries through on_input while it reads output. Rex answers them
    -- too, so `feeding` drops Neovim's copy.
    feeding = true
    local ok, err = pcall(vim.api.nvim_chan_send, channel, output)
    feeding = false
    if not ok then
      error(err, 0)
    end
  end

  local function flush()
    flush_scheduled = false
    local output = table.concat(queue)
    queue = {}
    if output ~= "" then
      show(output)
    end
  end

  local function queue_output(output)
    queue[#queue + 1] = output
    if not flush_scheduled then
      flush_scheduled = true
      vim.schedule(flush)
    end
  end

  local function resize(callback)
    local window = vim.fn.win_findbuf(buffer)[1]
    if not window then
      return callback and callback()
    end
    local size = text_area(window)
    local key = size.columns .. "x" .. size.rows
    if key == sent_size and not callback then
      return
    end
    sent_size = key
    call("resize", size, callback)
  end

  local function attach(callback)
    local session = { session_id = target.session_id }
    connection.call("session.attach", session, function(attach_error)
      if attach_error then
        return callback(attach_error)
      end
      local blocks = { session_id = target.session_id, block_ids = { target.block_id } }
      connection.call("session.own_block", blocks, function(own_error)
        if own_error then
          return callback(own_error)
        end
        attached = true
        call("set_theme", theme())
        resize(callback)
      end)
    end)
  end

  local function request_ticket(callback)
    attach(function(err)
      if err then
        return callback(err)
      end
      connection.call("data.connect", {
        session_id = target.session_id,
        block_id = target.block_id,
        data_ref_id = "terminal",
        subprotocol = "rex.data.terminal.v1",
      }, function(ticket_error, result)
        callback(ticket_error, result and result.ticket)
      end)
    end)
  end

  local function on_end(reason)
    view.ended = true
    flush()
    if vim.b[buffer].rex_state ~= "exited" then
      set_state("exited")
      show("\r\n[" .. (reason or "Terminal closed") .. "]")
    end
  end

  -- After an OSC sequence, Neovim holds its answers until right after this event, when `feeding`
  -- is already off. Keys typed meanwhile arrive in the same piece of text.
  vim.api.nvim_create_autocmd("TermRequest", {
    buffer = buffer,
    callback = function()
      answering_late = true
      vim.schedule(function()
        answering_late = false
      end)
    end,
  })

  prefix.attach(buffer, type_text)

  function view.start()
    channel = vim.api.nvim_open_term(buffer, {
      force_crlf = false,
      on_input = function(_, _, _, data)
        type_text(data)
      end,
    })
    view.stream = stream.open(path, {
      request_ticket = request_ticket,
      on_live = vim.schedule_wrap(function()
        if vim.api.nvim_buf_is_valid(buffer) and vim.b[buffer].rex_state ~= "exited" then
          set_state("live")
        end
      end),
      on_lost = function()
        if vim.api.nvim_buf_is_valid(buffer) and vim.b[buffer].rex_state ~= "exited" then
          set_state("reconnecting")
        end
      end,
      on_snapshot = function(snapshot)
        queue_output(CLEAR_TERMINAL .. ghostty.to_vt(snapshot, HISTORY_LINES))
      end,
      on_output = queue_output,
      on_message = function(message)
        if message.type == "resize" then
          view.taken = message.owner ~= nil and message.owner ~= connection.client_id
        elseif message.type == "child_exited" then
          queue_output(("\r\n[Process exited %d]"):format(message.exit_code or -1))
          vim.schedule(function()
            set_state("exited")
          end)
        end
      end,
      on_end = function(reason)
        if vim.api.nvim_buf_is_valid(buffer) then
          on_end(reason)
        end
      end,
    })
  end

  function view.reattach()
    if attached and vim.b[buffer].rex_state ~= "exited" then
      attach(function(err)
        if err and err.code ~= "disconnected" then
          vim.notify("Rex: " .. err.message, vim.log.levels.ERROR)
        end
      end)
    end
  end

  function view.take_back()
    if view.taken then
      view.taken = false
      view.reattach()
    end
  end

  function view.refresh_size()
    if attached and vim.b[buffer].rex_state ~= "exited" then
      resize()
    end
  end

  function view.refresh_theme()
    if attached then
      call("set_theme", theme())
    end
  end

  function view.close()
    if view.stream then
      view.stream.close()
    end
    views[buffer] = nil
  end

  return view
end

local function setup_autocmds()
  local group = vim.api.nvim_create_augroup("RexClient", { clear = true })
  local function each_view(action)
    return vim.schedule_wrap(function()
      for buffer, view in pairs(views) do
        if vim.api.nvim_buf_is_valid(buffer) then
          view[action]()
        end
      end
    end)
  end
  vim.api.nvim_create_autocmd(
    { "WinResized", "VimResized", "OptionSet", "BufWinEnter", "ModeChanged", "TabEnter" },
    { group = group, callback = each_view("refresh_size") }
  )
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = each_view("refresh_theme"),
  })
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "FocusGained" }, {
    group = group,
    callback = vim.schedule_wrap(function()
      if views[vim.api.nvim_get_current_buf()] then
        hide_columns(vim.api.nvim_get_current_win())
      end
    end),
  })
  vim.api.nvim_create_autocmd({ "TermEnter", "BufEnter", "FocusGained" }, {
    group = group,
    callback = function()
      for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local view = views[vim.api.nvim_win_get_buf(window)]
        if view then
          view.take_back()
        end
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(event)
      if views[event.buf] then
        views[event.buf].close()
      end
    end,
  })
end

function M.create(connection, path, target)
  if next(views) == nil then
    setup_autocmds()
  end
  local view = create(connection, path, target)
  views[view.buffer] = view
  return view
end

function M.show(view, window)
  vim.api.nvim_win_set_buf(window, view.buffer)
  hide_columns(window)
  if not view.stream then
    view.start()
  end
end

function M.current()
  return views[vim.api.nvim_get_current_buf()]
end

function M.reattach_all()
  for _, view in pairs(views) do
    view.reattach()
  end
end

function M.close_all()
  for _, view in ipairs(vim.tbl_values(views)) do
    view.close()
  end
end

return M

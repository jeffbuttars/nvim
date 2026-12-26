local websocket = require("rex_client.websocket")

local M = {}

local API_REVISION = 31
local MAX_REQUEST_BYTES = 1024 * 1024
local FIRST_RETRY_MS, LAST_RETRY_MS = 100, 5000

local function is_utf8(text)
  local rest = text
    :gsub("[\194-\223][\128-\191]", ".")
    :gsub("[\224-\236\238\239][\128-\191][\128-\191]", ".")
    :gsub("\237[\128-\159][\128-\191]", ".")
    :gsub("[\240-\244][\128-\191][\128-\191][\128-\191]", ".")
  return not rest:find("[\128-\255]")
end

function M.connect(path, handlers)
  local connection = { connected = false }
  local waiting, last_id = {}, 0
  local socket, reconnect_token, ever_connected, closed, refused
  local retry_ms = FIRST_RETRY_MS
  local open

  local function fail_waiting(reason)
    local abandoned = waiting
    waiting = {}
    for _, callback in pairs(abandoned) do
      callback({ code = "disconnected", message = reason })
    end
  end

  local function on_welcome(welcome)
    connection.connected, ever_connected, retry_ms = true, true, FIRST_RETRY_MS
    refused = false
    reconnect_token = welcome.client and welcome.client.reconnect_token
    connection.client_id = welcome.client and welcome.client.id
    handlers.on_connect({ resumed = welcome.client ~= nil and welcome.client.resumed == true })
  end

  local function on_response(response)
    local callback = waiting[response.id]
    waiting[response.id] = nil
    if callback then
      callback(response.error, response.payload)
    end
  end

  local function on_close(code, reason)
    if closed then
      return
    end
    local was_connected = connection.connected
    connection.connected = false
    fail_waiting("lost the connection to Rex")
    if not ever_connected then
      closed = true
      if reason:match("ENOENT") or reason:match("ECONNREFUSED") then
        reason = "Rex isn't running at " .. path .. " (start it with: rex server start)"
      elseif code == 1008 then
        reason = "this Rex version isn't supported: " .. reason
      end
      return handlers.on_error(reason)
    end
    if was_connected and handlers.on_lost then
      handlers.on_lost()
    end
    if code == 1008 and not refused then
      refused = true
      vim.notify("Rex refused the connection, still trying: " .. reason, vim.log.levels.ERROR)
    end
    vim.defer_fn(open, retry_ms)
    retry_ms = math.min(retry_ms * 2, LAST_RETRY_MS)
  end

  function open()
    if closed then
      return
    end
    socket = websocket.connect(path, "/api/control", "rex.control.v1", {
      on_open = function()
        socket.send_text(vim.json.encode({
          type = "hello",
          api_revision = API_REVISION,
          api_min_revision = API_REVISION,
          reconnect_token = reconnect_token,
          client = { kind = "other", platform = "linux", name = "rex_client.nvim" },
        }))
      end,
      on_message = vim.schedule_wrap(function(text)
        if closed then
          return
        end
        local message = vim.json.decode(text, { luanil = { object = true, array = true } })
        if message.type == "welcome" then
          on_welcome(message)
        elseif message.type == "response" then
          on_response(message)
        elseif message.type == "event" and handlers.on_event then
          handlers.on_event(message.payload)
        end
      end),
      on_close = vim.schedule_wrap(on_close),
    })
  end

  function connection.call(method, payload, callback)
    callback = callback
      or function(err)
        if err and err.code ~= "disconnected" then
          vim.notify("Rex: " .. err.message, vim.log.levels.ERROR)
        end
      end
    if not connection.connected then
      return callback({ code = "disconnected", message = "not connected to Rex" })
    end
    if next(payload) == nil then
      payload = vim.empty_dict()
    end
    last_id = last_id + 1
    local id = tostring(last_id)
    local request = { type = "request", id = id, method = method, payload = payload }
    local text = vim.json.encode(request)
    -- Rex closes the whole connection over either of these.
    if #text > MAX_REQUEST_BYTES then
      return callback({ code = "too_large", message = "that's too much text to send at once" })
    elseif not is_utf8(text) then
      return callback({ code = "invalid_text", message = "can't send text that isn't UTF-8" })
    end
    waiting[id] = callback
    socket.send_text(text)
  end

  function connection.drop()
    socket.drop()
  end

  function connection.close()
    closed, connection.connected = true, false
    socket.close()
  end

  open()
  return connection
end

return M

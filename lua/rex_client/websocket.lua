local bit = require("bit")
local ffi = require("ffi")
local string_buffer = require("string.buffer")

local M = {}

local CONTINUATION, TEXT, BINARY, CLOSE, PING, PONG = 0, 1, 2, 8, 9, 10
local NORMAL_CLOSURE = "\3\232"

local function big_endian(value, width)
  local bytes = {}
  for index = width, 1, -1 do
    bytes[index] = string.char(value % 256)
    value = math.floor(value / 256)
  end
  return table.concat(bytes)
end

local function encode(opcode, payload)
  local size = #payload
  local head = string.char(0x80 + opcode)
  if size < 126 then
    head = head .. string.char(0x80 + size)
  elseif size < 65536 then
    head = head .. string.char(0x80 + 126) .. big_endian(size, 2)
  else
    head = head .. string.char(0x80 + 127) .. big_endian(size, 8)
  end
  local mask = assert(vim.uv.random(4))
  local mask_bytes = { mask:byte(1, 4) }
  local masked = ffi.new("uint8_t[?]", size)
  ffi.copy(masked, payload, size)
  for index = 0, size - 1 do
    masked[index] = bit.bxor(masked[index], mask_bytes[index % 4 + 1])
  end
  return head .. mask .. ffi.string(masked, size)
end

function M.decoder(on_message, on_control)
  local pending = string_buffer.new()
  local message = string_buffer.new()

  local function next_frame()
    local bytes, available = pending:ref()
    if available < 2 then
      return
    end
    local size, header = bit.band(bytes[1], 127), 2
    local extended = size == 126 and 2 or size == 127 and 8 or 0
    if available < header + extended then
      return
    end
    if extended > 0 then
      size = 0
      for index = header, header + extended - 1 do
        size = size * 256 + bytes[index]
      end
      header = header + extended
    end
    if available < header + size then
      return
    end
    local opcode, finished = bit.band(bytes[0], 15), bytes[0] >= 128
    pending:skip(header)
    return opcode, finished, pending:get(size)
  end

  return {
    feed = function(chunk)
      pending:put(chunk)
      while true do
        local opcode, finished, payload = next_frame()
        if not opcode then
          return
        end
        if opcode == CONTINUATION or opcode == TEXT or opcode == BINARY then
          message:put(payload)
          if finished then
            on_message(message:get())
          end
        else
          on_control(opcode, payload)
        end
      end
    end,
  }
end

function M.connect(path, resource, protocol, handlers)
  local pipe = assert(vim.uv.new_pipe(false))
  local socket = {}

  local function write(bytes)
    if not pipe:is_closing() then
      pipe:write(bytes)
    end
  end

  local function finish(code, reason)
    if not pipe:is_closing() then
      pipe:close()
      handlers.on_close(code, reason)
    end
  end

  function socket.send_text(payload)
    write(encode(TEXT, payload))
  end

  function socket.send_binary(payload)
    write(encode(BINARY, payload))
  end

  function socket.close()
    if not pipe:is_closing() then
      pipe:try_write(encode(CLOSE, NORMAL_CLOSURE))
      pipe:close()
    end
  end

  function socket.drop()
    finish(1006, "connection dropped")
  end

  local decoder = M.decoder(handlers.on_message, function(opcode, payload)
    if opcode == PING then
      write(encode(PONG, payload))
    elseif opcode == CLOSE then
      local code = #payload >= 2 and payload:byte(1) * 256 + payload:byte(2) or 1005
      finish(code, payload:sub(3))
    end
  end)

  local handshake, upgraded = "", false
  local function on_bytes(chunk)
    if upgraded then
      return decoder.feed(chunk)
    end
    handshake = handshake .. chunk
    local _, stop = handshake:find("\r\n\r\n", 1, true)
    if not stop then
      return
    end
    if not handshake:match("^HTTP/1%.1 101") then
      return finish(1002, "connection refused: " .. handshake:match("^[^\r]*"))
    end
    upgraded = true
    handlers.on_open()
    decoder.feed(handshake:sub(stop + 1))
  end

  pipe:connect(path, function(connect_error)
    if connect_error then
      return finish(1006, connect_error)
    end
    write(table.concat({
      "GET " .. resource .. " HTTP/1.1",
      "Host: localhost",
      "Upgrade: websocket",
      "Connection: Upgrade",
      "Sec-WebSocket-Key: " .. vim.base64.encode(assert(vim.uv.random(16))),
      "Sec-WebSocket-Version: 13",
      "Sec-WebSocket-Protocol: " .. protocol,
      "\r\n",
    }, "\r\n"))
    pipe:read_start(function(read_error, chunk)
      if chunk then
        on_bytes(chunk)
      else
        finish(1006, read_error or "connection lost")
      end
    end)
  end)

  return socket
end

return M

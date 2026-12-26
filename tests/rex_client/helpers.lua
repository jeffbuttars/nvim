local bit = require("bit")

local M = {}

M.config_root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

function M.wait(what, condition, timeout)
  assert(vim.wait(timeout or 5000, condition, 5), "timed out waiting for " .. what)
end

function M.server_frame(opcode, payload, unfinished)
  local size = #payload
  local head = string.char((unfinished and 0 or 0x80) + opcode)
  if size < 126 then
    head = head .. string.char(size)
  elseif size < 65536 then
    head = head .. string.char(126, bit.rshift(size, 8), bit.band(size, 255))
  else
    local high, low = math.floor(size / 65536), size % 65536
    head = head
      .. string.char(127, 0, 0, 0, 0, bit.rshift(high, 8), bit.band(high, 255))
      .. string.char(bit.rshift(low, 8), bit.band(low, 255))
  end
  return head .. payload
end

function M.read_client_frame(bytes)
  if #bytes < 6 then
    return nil, bytes
  end
  local size, header = bit.band(bytes:byte(2), 127), 2
  if size == 126 then
    size, header = bytes:byte(3) * 256 + bytes:byte(4), 4
  end
  if #bytes < header + 4 + size then
    return nil, bytes
  end
  local mask = { bytes:byte(header + 1, header + 4) }
  local plain = {}
  for index = 1, size do
    local byte = bytes:byte(header + 4 + index)
    plain[index] = string.char(bit.bxor(byte, mask[(index - 1) % 4 + 1]))
  end
  local frame = { opcode = bit.band(bytes:byte(1), 15), payload = table.concat(plain) }
  return frame, bytes:sub(header + 5 + size)
end

function M.fake_server(on_frame, status_line)
  local path = vim.fn.tempname()
  local listener = assert(vim.uv.new_pipe(false))
  assert(listener:bind(path))
  local clients = {}
  listener:listen(8, function()
    local client = assert(vim.uv.new_pipe(false))
    listener:accept(client)
    clients[#clients + 1] = client
    local received, upgraded = "", false
    local function send(opcode, payload)
      client:write(M.server_frame(opcode, payload))
    end
    client:read_start(function(_, chunk)
      if not chunk then
        return
      end
      received = received .. chunk
      if not upgraded then
        local _, stop = received:find("\r\n\r\n", 1, true)
        if not stop then
          return
        end
        upgraded, received = true, received:sub(stop + 1)
        client:write((status_line or "HTTP/1.1 101 Switching Protocols") .. "\r\n\r\n")
      end
      while true do
        local frame
        frame, received = M.read_client_frame(received)
        if not frame then
          return
        end
        on_frame(send, frame)
      end
    end)
  end)
  return {
    path = path,
    stop = function()
      for _, handle in ipairs(vim.list_extend({ listener }, clients)) do
        if not handle:is_closing() then
          handle:close()
        end
      end
    end,
  }
end

function M.fake_rex(on_request)
  return M.fake_server(function(send, frame)
    if frame.opcode ~= 1 then
      return
    end
    local message = vim.json.decode(frame.payload)
    if message.type == "hello" then
      local client = { id = "client:1", reconnect_token = "token" }
      send(1, vim.json.encode({ type = "welcome", protocol = "rex.control.v1", client = client }))
    else
      on_request(message, function(reply)
        reply.type = "response"
        send(1, vim.json.encode(reply))
      end)
    end
  end)
end

return M

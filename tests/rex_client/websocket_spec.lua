local helpers = require("tests.rex_client.helpers")
local websocket = require("rex_client.websocket")

local function collecting_decoder()
  local messages, controls = {}, {}
  local decoder = websocket.decoder(function(message)
    messages[#messages + 1] = message
  end, function(opcode, payload)
    controls[#controls + 1] = { opcode, payload }
  end)
  return decoder, messages, controls
end

describe("websocket.decoder", function()
  it("reads a message that arrives in several pieces", function()
    local decoder, messages = collecting_decoder()
    local bytes = helpers.server_frame(2, "hel", true) .. helpers.server_frame(0, "lo")
    for index = 1, #bytes do
      decoder.feed(bytes:sub(index, index))
    end
    assert.are.same({ "hello" }, messages)
  end)

  it("reads two messages that arrive together", function()
    local decoder, messages = collecting_decoder()
    decoder.feed(helpers.server_frame(2, "one") .. helpers.server_frame(2, "two"))
    assert.are.same({ "one", "two" }, messages)
  end)

  it("handles small, medium and large messages", function()
    local decoder, messages = collecting_decoder()
    local sizes = { 0, 125, 126, 65535, 65536, 200000 }
    for _, size in ipairs(sizes) do
      decoder.feed(helpers.server_frame(2, ("x"):rep(size)))
    end
    assert.are.same(sizes, vim.tbl_map(string.len, messages))
  end)
end)

describe("websocket.connect", function()
  local server, socket

  after_each(function()
    socket.close()
    server.stop()
  end)

  it("answers the server's pings", function()
    local pong
    server = helpers.fake_server(function(send, frame)
      if frame.opcode == 1 then
        send(9, "still there?")
      elseif frame.opcode == 10 then
        pong = frame.payload
      end
    end)
    socket = websocket.connect(server.path, "/", "test", {
      on_open = function()
        socket.send_text("hi")
      end,
      on_message = function() end,
      on_close = function() end,
    })
    helpers.wait("pong", function()
      return pong
    end)
    assert.are.equal("still there?", pong)
  end)

  it("reports an error if the server refuses the connection", function()
    local reason
    server = helpers.fake_server(function() end, "HTTP/1.1 403 Forbidden")
    socket = websocket.connect(server.path, "/", "test", {
      on_open = function() end,
      on_message = function() end,
      on_close = function(_, message)
        reason = message
      end,
    })
    helpers.wait("refusal", function()
      return reason
    end)
    assert.matches("403 Forbidden", reason)
  end)
end)

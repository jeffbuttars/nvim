local ghostty = require("rex_client.ghostty")
local stream = require("rex_client.stream")

local function parse(chunks, nonce)
  local seen = { snapshots = {}, output = "", messages = {} }
  local parser = stream.parser(nonce or "42", {
    on_snapshot = function(bytes)
      seen.snapshots[#seen.snapshots + 1] = bytes
    end,
    on_output = function(bytes)
      seen.output = seen.output .. bytes
    end,
    on_message = function(message)
      seen.messages[#seen.messages + 1] = message
    end,
  })
  for _, chunk in ipairs(chunks) do
    parser.feed(chunk)
  end
  return seen
end

local function bytes_of(text)
  return vim.split(text, "")
end

describe("stream.parser", function()
  local snapshot = ghostty.encode(20, 5, "hello")
  local resize = '\27_rex1;42;{"type":"resize","cols":80,"rows":24}\27\\'

  it("finds the end of a snapshot split across messages", function()
    local seen = parse(bytes_of(snapshot .. "after"))
    assert.are.same({ snapshot }, seen.snapshots)
    assert.are.equal("after", seen.output)
  end)

  it("removes Rex's own messages even when split", function()
    local seen = parse(bytes_of(snapshot .. "before" .. resize .. "after\27[0m"))
    assert.are.equal("beforeafter\27[0m", seen.output)
    assert.are.same({ { type = "resize", cols = 80, rows = 24 } }, seen.messages)
  end)

  it("leaves lookalikes printed by a program alone", function()
    local lookalike = resize:gsub("42", "43", 1)
    local seen = parse({ snapshot .. "a" .. lookalike .. "b" })
    assert.are.equal("a" .. lookalike .. "b", seen.output)
    assert.are.same({}, seen.messages)
  end)
end)

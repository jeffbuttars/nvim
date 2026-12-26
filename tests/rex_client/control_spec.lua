local control = require("rex_client.control")
local helpers = require("tests.rex_client.helpers")

describe("control", function()
  local server, connection

  local function connect(path)
    local outcome = {}
    connection = control.connect(path, {
      on_connect = function()
        outcome.connected = true
      end,
      on_error = function(message)
        outcome.error = message
      end,
    })
    helpers.wait("connection outcome", function()
      return outcome.connected or outcome.error
    end)
    return outcome
  end

  after_each(function()
    connection.close()
    if server then
      server.stop()
      server = nil
    end
  end)

  it("matches answers to requests even out of order", function()
    local held
    server = helpers.fake_rex(function(request, respond)
      if request.method == "first" then
        held = request.id
      else
        respond({ id = request.id, payload = { answer = "second" } })
        respond({ id = held, payload = { answer = "first" } })
      end
    end)
    connect(server.path)
    local answers = {}
    for _, method in ipairs({ "first", "second" }) do
      connection.call(method, {}, function(_, result)
        answers[method] = result.answer
      end)
    end
    helpers.wait("answers", function()
      return answers.first and answers.second
    end)
    assert.are.same({ first = "first", second = "second" }, answers)
  end)

  it("passes on Rex's error message when a request fails", function()
    server = helpers.fake_rex(function(request, respond)
      respond({ id = request.id, error = { code = "not_found", message = "block not found" } })
    end)
    connect(server.path)
    local failure
    connection.call("session.view", {}, function(err)
      failure = err
    end)
    helpers.wait("failure", function()
      return failure
    end)
    assert.are.equal("block not found", failure.message)
  end)

  it("says so if Rex isn't running", function()
    assert.matches("Rex isn't running", connect(vim.fn.tempname()).error)
  end)

  it("says so if the Rex version isn't supported", function()
    server = helpers.fake_server(function(send)
      send(8, "\3\240" .. "client supports 31 to 31, server supports 0 to 30")
    end)
    assert.matches("server supports 0 to 30", connect(server.path).error)
  end)
end)

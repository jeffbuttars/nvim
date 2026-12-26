local control = require("rex_client.control")
local helpers = require("tests.rex_client.helpers")

local M = {}

local BASH = {
  block = {
    flavor = "com.superlogical.terminal.shell",
    options = { command = { "bash", "--norc" } },
  },
}

function M.connect(server, label)
  local remote = { focus_changes = 0 }
  local connected, problem
  local connection = control.connect(server.socket, {
    on_connect = function()
      connected = true
    end,
    on_error = function(message)
      problem = message
    end,
  })
  helpers.wait("second Rex client", function()
    return connected or problem
  end)
  assert(connected, problem)

  function remote.call(method, payload)
    local finished, failure, result
    connection.call(method, payload, function(err, response)
      finished, failure, result = true, err, response
    end)
    helpers.wait(method, function()
      return finished
    end)
    assert(not failure, failure and method .. ": " .. failure.message)
    return result
  end

  for _, session in ipairs(remote.call("session.list", {}).sessions) do
    if session.label == label then
      remote.session_id = session.session_id
    end
  end

  function remote.act(method, payload)
    payload = vim.tbl_extend("keep", payload or {}, { session_id = remote.session_id })
    return remote.call(method, payload)
  end

  remote.act("session.attach")

  function remote.view()
    return remote.act("session.view")
  end

  function remote.window(index)
    return remote.view().windows[index]
  end

  function remote.blocks(index)
    return vim.tbl_map(function(block)
      return block.block_id
    end, remote.window(index or 1).layers[1].blocks)
  end

  function remote.split(anchor, direction, focus)
    return remote.act("session.new_split", {
      anchor_id = anchor,
      direction = direction or "horizontal",
      side = "after",
      layout = BASH,
      focus = focus or false,
    }).block_ids[1]
  end

  function remote.tab(label)
    return remote.act("session.new_window", { window_label = label, layout = BASH, focus = false })
  end

  function remote.type(block_id, text)
    remote.act("com.superlogical.terminal.write", { block_id = block_id, args = { data = text } })
  end

  function remote.assert_settled()
    vim.wait(400)
    local revision = remote.view().revision
    vim.wait(350)
    assert(remote.view().revision == revision, "Neovim keeps sending changes back to Rex")
  end

  remote.close = connection.close
  return remote
end

return M

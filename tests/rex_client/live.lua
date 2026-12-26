local helpers = require("tests.rex_client.helpers")

local M = {}

M.rex = vim.fn.exepath("rex")

function M.start_server()
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  local socket = root .. "/rex.sock"
  local config = root .. "/init.lua"
  vim.fn.writefile({}, config)
  local process

  local function start()
    local log = {}
    process = vim.system({
      M.rex,
      "server",
      "run",
      "--listen",
      "unix://" .. socket,
      "--state-dir",
      root .. "/state",
      "--config",
      config,
    }, {
      env = { SHELL = "/bin/bash", REX_SERVER = "", REX_BLOCK = "" },
      stderr = function(_, data)
        log[#log + 1] = data
      end,
    })
    local ready = vim.wait(5000, function()
      return vim.uv.fs_stat(socket) ~= nil
    end, 5)
    assert(ready, "private Rex server didn't start: " .. table.concat(log))
  end

  local function stop()
    process:kill("sigterm")
    if process:wait(5000).code == 124 then
      process:kill("sigkill")
    end
  end

  start()
  return {
    socket = socket,
    new_session = function(label)
      local command = { M.rex, "-S", "unix://" .. socket, "new", label, "--", "bash", "--norc" }
      local result = vim.system(command, { text = true }):wait(5000)
      assert(result.code == 0, result.stderr)
    end,
    start = start,
    halt = stop,
    stop = function()
      stop()
      vim.fn.delete(root, "rf")
    end,
  }
end

function M.start_nvim(socket, columns, rows)
  local address = vim.fn.tempname()
  local output = {}
  local pty = vim.fn.jobstart({
    "nvim",
    "--clean",
    "-n",
    "--cmd",
    "set runtimepath^=" .. helpers.config_root,
    "--listen",
    address,
  }, {
    pty = true,
    width = columns or 100,
    height = rows or 30,
    env = { TERM = "xterm-256color", COLORTERM = "truecolor", REX_SERVER = "unix://" .. socket },
    on_stdout = function(_, data)
      output[#output + 1] = table.concat(data, "\n")
    end,
  })
  helpers.wait("child Neovim", function()
    return vim.uv.fs_stat(address)
  end)
  local channel = vim.fn.sockconnect("pipe", address, { rpc = true })
  local child = {}

  function child.lua(code, ...)
    local result = vim.rpcrequest(channel, "nvim_exec_lua", code, { ... })
    return result ~= vim.NIL and result or nil
  end

  function child.wait(what, code, timeout)
    helpers.wait(what, function()
      return child.lua(code)
    end, timeout)
  end

  child.wait("child startup", "return vim.v.vim_did_enter == 1")

  function child.type(keys)
    vim.fn.chansend(pty, vim.keycode(keys))
  end

  function child.output()
    return table.concat(output)
  end

  function child.text()
    return child.lua("return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), '\\n')")
  end

  function child.wait_text(text, timeout)
    local ok = vim.wait(timeout or 5000, function()
      return child.text():find(text, 1, true) ~= nil
    end, 5)
    assert(ok, ("never saw %q in:\n%s"):format(text, child.text()))
  end

  function child.open(label)
    child.lua("require('rex_client').open(...)", label)
    child.wait("Rex terminal", "return vim.b.rex_state == 'live' and vim.fn.mode() == 't'")
  end

  function child.run(command)
    child.type(command .. "<CR>")
  end

  function child.panes()
    return child.lua([[
      local tabs = {}
      for index, tab in ipairs(vim.api.nvim_list_tabpages()) do
        local function describe(node)
          if node[1] ~= "leaf" then
            return { node[1], vim.tbl_map(describe, node[2]) }
          end
          local buffer = vim.api.nvim_win_get_buf(node[2])
          return vim.b[buffer].rex_block or "other"
        end
        tabs[index] = describe(vim.fn.winlayout(vim.api.nvim_tabpage_get_number(tab)))
      end
      return tabs
    ]])
  end

  function child.wait_panes(expected, what)
    local seen
    local ok = vim.wait(5000, function()
      seen = child.panes()
      return vim.deep_equal(seen, expected)
    end, 10)
    assert(ok, ("%s: wanted %s, got %s"):format(what, vim.inspect(expected), vim.inspect(seen)))
  end

  function child.width(block_id)
    return child.lua(
      [[
        for _, window in ipairs(vim.api.nvim_list_wins()) do
          if vim.b[vim.api.nvim_win_get_buf(window)].rex_block == ... then
            return vim.api.nvim_win_get_width(window)
          end
        end
      ]],
      block_id
    )
  end

  function child.focused()
    return child.lua("return vim.b.rex_block")
  end

  function child.rex(action)
    child.lua("require('rex_client')." .. action .. "()")
  end

  function child.wait_exit()
    assert(vim.fn.jobwait({ pty }, 5000)[1] ~= -1, "Neovim is still running")
  end

  function child.quit()
    pcall(vim.rpcnotify, channel, "nvim_command", "qall!")
    if vim.fn.jobwait({ pty }, 3000)[1] == -1 then
      vim.fn.jobstop(pty)
    end
  end

  return child
end

return M

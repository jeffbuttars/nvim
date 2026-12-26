local live = require("tests.rex_client.live")

if live.rex == "" then
  describe("live Rex server", function()
    pending("needs the rex command")
  end)
  return
end

local function occurrences(text, wanted)
  local count, position = 0, 1
  while true do
    local _, stop = text:find(wanted, position, true)
    if not stop then
      return count
    end
    count, position = count + 1, stop + 1
  end
end

describe("live Rex server", function()
  local server, child

  before_each(function()
    server = live.start_server()
    child = live.start_nvim(server.socket)
  end)

  after_each(function()
    child.quit()
    server.stop()
  end)

  local function open_new(label)
    server.new_session(label)
    child.open(label)
  end

  local function reopen(label)
    child.quit()
    child = live.start_nvim(server.socket)
    child.open(label)
  end

  local function ask_terminal(query)
    child.run(
      "clear; printf '" .. query .. "'; read -rs -d '' -t 0.5 answer; echo; echo \"<${answer@Q}>\""
    )
    child.wait_text("'>")
    return child.text():match("<(.-)>")
  end

  it("lists sessions and creates a new one", function()
    child.open("first")
    child.lua("require('rex_client').sessions(function(list) _G.sessions = list end)")
    child.wait("session list", "return _G.sessions ~= nil")
    local labels = child.lua("return vim.tbl_map(function(s) return s.label end, _G.sessions)")
    assert.are.same({ "first" }, labels)
  end)

  it("keeps fast typing in order", function()
    open_new("typing")
    local received = vim.fn.tempname()
    child.run("stty raw -echo; echo ready; dd bs=1 count=5000 of=" .. received .. " 2>/dev/null")
    child.wait_text("\nready")
    local sent = ("the quick brown fox 0123456789 "):rep(200):sub(1, 5000)
    for start = 1, #sent, 50 do
      child.type(sent:sub(start, start + 49))
    end
    vim.wait(10000, function()
      return vim.fn.getfsize(received) == #sent
    end, 20)
    assert.are.equal(sent, table.concat(vim.fn.readfile(received, "b"), "\n"))
    vim.fn.delete(received)
  end)

  it("sends one cursor position reply, not two", function()
    open_new("replies")
    local answer = ask_terminal("\\e[6n")
    assert.are.equal(1, occurrences(answer, "R"), answer)
  end)

  it("answers a program asking for the background color", function()
    child.lua("vim.api.nvim_set_hl(0, 'Normal', { fg = '#eeeeee', bg = '#112233' })")
    open_new("colors")
    local answer = ask_terminal("\\e]11;?\\a")
    assert.are.equal(1, occurrences(answer, "rgb:1111/2222/3333"), answer)
  end)

  it("matches the text area when line numbers are on", function()
    open_new("numbers")
    child.lua("vim.wo.number = true")
    vim.wait(300)
    child.run('clear; echo "size=$(stty size)="')
    child.wait_text("size=2")
    local expected = child.lua([[
      local info = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
      return info.height .. " " .. (info.width - info.textoff)
    ]])
    assert.matches("size=" .. expected .. "=", child.text())
    assert.is_true(tonumber(vim.split(expected, " ")[2]) < 100)
  end)

  it("keeps programs running after Neovim quits", function()
    open_new("work")
    child.run("echo started; sleep 1; echo finished-$((40 + 2))")
    child.wait_text("\nstarted")
    reopen("work")
    child.wait_text("finished-42")
    assert.matches("\nstarted", child.text())
  end)

  it("resumes a dropped connection without losing or repeating lines", function()
    open_new("drop")
    child.run(
      "clear; for i in $(seq 1 40); do echo tick-$i-; sleep 0.03; done; echo all-$((1 + 1))"
    )
    child.wait_text("tick-5-")
    child.lua("require('rex_client.view').current().stream.drop()")
    child.wait_text("all-2")
    assert.are.equal(1, child.lua("return require('rex_client.view').current().stream.resumes"))
    for index = 1, 40 do
      assert.are.equal(1, occurrences(child.text(), "tick-" .. index .. "-"), "tick " .. index)
    end
  end)

  it("reloads the terminal when it can no longer resume", function()
    open_new("reload")
    child.run("clear; echo before-$((1 + 1))")
    child.wait_text("before-2")
    child.lua("require('rex_client.view').current().stream.forget_token()")
    child.lua("require('rex_client.view').current().stream.drop()")
    child.wait("reload", "return require('rex_client.view').current().stream.reloads == 1")
    child.wait_text("before-2")
    child.run("echo after-$((2 + 2))")
    child.wait_text("after-4")
    assert.are.equal(1, occurrences(child.text(), "before-2"))
  end)

  it("says when the program exits and stops reconnecting", function()
    open_new("exit")
    child.run("exit 3")
    child.wait("exit", "return vim.b.rex_state == 'exited'")
    child.wait_text("[Process exited 3]")
    vim.wait(500)
    assert.are.equal("exited", child.lua("return vim.b.rex_state"))
  end)

  it("takes its size back after another Neovim resized the terminal", function()
    open_new("shared")
    local function wait_size(columns)
      child.run('clear; echo "size=$(stty size)="')
      return vim.wait(1000, function()
        return child.text():find("size=%d+ " .. columns .. "=") ~= nil
      end, 5)
    end
    assert.is_true(wait_size(100))
    local other = live.start_nvim(server.socket, 60, 20)
    local opened, problem = pcall(other.open, "shared")
    local shrunk = opened and wait_size(60)
    child.type("<Esc>[I")
    vim.wait(300)
    local restored = wait_size(100)
    other.quit()
    assert.is_true(opened, problem)
    assert.is_true(shrunk, "the other Neovim never resized the terminal")
    assert.is_true(restored, "the size never came back")
  end)

  it("brings the terminal back after the Rex server restarts", function()
    open_new("restart")
    server.halt()
    child.wait("disconnect", "return vim.b.rex_state == 'reconnecting'")
    server.start()
    child.wait("reconnect", "return vim.b.rex_state == 'live'", 10000)
    child.run("echo after-$((2 + 2))")
    child.wait_text("after-4")
  end)

  it("reopens a 10 MB history in under a second", function()
    open_new("history")
    child.run(
      "yes 'the quick brown fox jumps over the lazy dog 0123456789'"
        .. " | head -c 10485760; echo big-$((3 + 4))"
    )
    child.wait_text("big-7", 20000)
    child.quit()
    child = live.start_nvim(server.socket)
    local started = vim.uv.hrtime()
    child.open("history")
    child.wait_text("big-7")
    local elapsed = (vim.uv.hrtime() - started) / 1e6
    assert.is_true(elapsed < 1000, ("took %d ms"):format(elapsed))
  end)

  it("gives a program each terminal answer only once", function()
    open_new("work")
    local answer = ask_terminal("\\e]2;title\\a\\e[c")
    assert.are.equal(1, occurrences(answer, "[?"), answer)
  end)

  it("refuses text Rex can't take, and stays connected", function()
    open_new("work")
    child.lua([[
      _G.notes = {}
      vim.notify = function(message)
        table.insert(_G.notes, message)
      end
      local session, block_id = require("rex_client.session").current()
      session.write(block_id, "caf\233")
      session.write(block_id, ("x"):rep(1024 * 1024))
      session.write(block_id, "echo fine-$((1 + 1))\r")
    ]])
    child.wait_text("fine-2")
    local notes = child.lua("return _G.notes")
    assert.matches("isn't UTF%-8", notes[1])
    assert.matches("too much text", notes[2])
  end)
end)

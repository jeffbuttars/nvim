local helpers = require("tests.rex_client.helpers")
local live = require("tests.rex_client.live")
local remotes = require("tests.rex_client.remote")

if live.rex == "" then
  describe("prefix keys", function()
    pending("needs the rex command")
  end)
  return
end

describe("prefix keys", function()
  local server, child, remote, first

  before_each(function()
    server = live.start_server()
    server.new_session("work")
    remote = remotes.connect(server, "work")
    first = remote.blocks()[1]
    child = live.start_nvim(server.socket, 121, 30)
    child.open("work")
  end)

  after_each(function()
    child.quit()
    remote.close()
    server.stop()
  end)

  local function wait_focus(block_id)
    helpers.wait("focus", function()
      return child.focused() == block_id
    end)
  end

  local function wait_typing()
    child.wait("typing", "return vim.fn.mode() == 't'")
  end

  local function run_cat()
    child.run("clear; echo ready-$((1 + 1)); cat -v")
    child.wait_text("ready-2")
  end

  it("work while typing, and the program doesn't see them", function()
    run_cat()
    child.type("<C-b>v")
    helpers.wait("split", function()
      return #remote.blocks() == 2
    end)
    local right = remote.blocks()[2]
    wait_focus(right)
    wait_typing()
    child.type("<C-b>h")
    wait_focus(first)
    wait_typing()
    child.type("<C-b>c")
    helpers.wait("tab", function()
      return #remote.view().windows == 2 and child.focused() == remote.blocks(2)[1]
    end)
    wait_typing()
    child.type("<C-b>1")
    wait_focus(first)
    wait_typing()
    child.type("typed")
    child.wait_text("typed")
    assert.is_nil(child.text():find("^B", 1, true))
    assert.is_nil(child.text():find("vtyped", 1, true))
  end)

  it("send one Ctrl-b to the program when pressed twice", function()
    run_cat()
    child.type("<C-b><C-b>end")
    child.wait_text("^Bend")
    assert.is_nil(child.text():find("^B^B", 1, true))
  end)

  it("do nothing for an unknown key", function()
    run_cat()
    child.type("<C-b>~after")
    child.wait_text("after")
    assert.is_nil(child.text():find("~after", 1, true))
    assert.are.same({ first }, child.panes())
  end)

  it("wait for the next key, however slow you are", function()
    child.lua("vim.o.timeoutlen = 50")
    child.type("<C-b>")
    vim.wait(700)
    child.type("v")
    helpers.wait("split", function()
      return #remote.blocks() == 2
    end)
  end)

  it("leave Ctrl-b alone in normal files", function()
    child.lua([[
      vim.cmd.stopinsert()
      vim.cmd.tabnew()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.fn.map(vim.fn.range(1, 200), "string(v:val)"))
      vim.cmd("normal! G")
    ]])
    child.wait("normal mode", "return vim.fn.mode() == 'n'")
    child.type("<C-b>")
    child.wait("scrolling up", "return vim.fn.line('w0') < 160")
  end)

  it("switch between sessions, opening them and wrapping around", function()
    server.new_session("second")
    local second_remote = remotes.connect(server, "second")
    local second = second_remote.blocks()[1]
    second_remote.close()
    child.type("<C-b>L")
    wait_focus(second)
    wait_typing()
    child.type("<C-b>L")
    wait_focus(first)
    child.type("<C-b>H")
    wait_focus(second)
    assert.are.equal(2, #child.panes())
  end)

  it("let programs have Ctrl-j, Ctrl-k and Ctrl-/ despite your global maps", function()
    child.lua([[
      vim.keymap.set("t", "<C-j>", "<C-n>")
      vim.keymap.set("t", "<C-k>", "<C-p>")
      vim.keymap.set("t", "<C-_>", "hijacked")
    ]])
    child.run("clear; stty -icanon; echo ready-$((1 + 1)); cat > /dev/null")
    child.wait_text("ready-2")
    child.type("a<C-k>b<C-_>c<C-j>d")
    child.wait_text("a^Kb^_c^Jd")
  end)

  it("all reach a program that keeps changing its title", function()
    local script, received = vim.fn.tempname(), vim.fn.tempname()
    vim.fn.writefile({
      "import os, select, sys, tty",
      "tty.setraw(0)",
      "os.write(1, b'started')",
      "got, count = b'', 0",
      "while b'!' not in got:",
      "    count += 1",
      "    os.write(1, b'\\x1b]2;title %d\\x07' % count * 5)",
      "    if select.select([0], [], [], 0.0005)[0]:",
      "        got += os.read(0, 999)",
      "open(sys.argv[1], 'wb').write(got)",
    }, script)
    child.run(("python3 -I %s %s"):format(script, received))
    child.wait_text("started")
    local typed = {}
    for index = 1, 800 do
      typed[index] = string.char(97 + index % 26)
      child.type(typed[index])
      vim.wait(2)
    end
    child.type("!")
    helpers.wait("the program's copy", function()
      return vim.fn.getfsize(received) > 0
    end)
    assert.are.equal(table.concat(typed) .. "!", vim.fn.readfile(received)[1])
  end)
end)

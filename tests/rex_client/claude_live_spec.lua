local helpers = require("tests.rex_client.helpers")
local live = require("tests.rex_client.live")
local remotes = require("tests.rex_client.remote")

local sidekick = vim.fn.stdpath("data") .. "/lazy/sidekick.nvim"

if live.rex == "" or vim.fn.isdirectory(sidekick) == 0 then
  describe("Claude in Rex", function()
    pending("needs the rex command and sidekick.nvim")
  end)
  return
end

describe("Claude in Rex", function()
  local server, child, remote, first, folder

  before_each(function()
    folder = vim.fn.tempname()
    vim.fn.mkdir(folder)
    vim.fn.writefile({
      "#!/bin/bash",
      "printf '\\e]7501;state=idle:app=claude-code\\e\\\\\\e[?2004h'",
      "stty -icrnl",
      "exec cat -v",
    }, folder .. "/claude")
    vim.fn.setfperm(folder .. "/claude", "rwxr-xr-x")
    server = live.start_server()
    server.new_session("work")
    remote = remotes.connect(server, "work")
    first = remote.blocks()[1]
    child = live.start_nvim(server.socket, 121, 30)
    child.lua(
      [[
        local sidekick, folder = ...
        vim.o.shell = "/bin/bash"
        vim.env.PATH = folder .. ":" .. vim.env.PATH
        vim.opt.runtimepath:append(sidekick)
        require("sidekick").setup({ nes = { enabled = false } })
        _G.original_calls = {}
        for _, name in ipairs({ "toggle", "send" }) do
          require("sidekick.cli")[name] = function()
            table.insert(_G.original_calls, name)
          end
        end
      ]],
      sidekick,
      folder
    )
  end)

  after_each(function()
    child.quit()
    remote.close()
    server.stop()
    vim.fn.delete(folder, "rf")
  end)

  local function toggle()
    child.lua("require('sidekick.cli').toggle({ name = 'claude', focus = true })")
  end

  local function start_claude()
    local known = remote.blocks()
    toggle()
    helpers.wait("a Claude split", function()
      return #remote.blocks() == #known + 1
    end)
    local claude = vim.iter(remote.blocks()):find(function(block_id)
      return not vim.list_contains(known, block_id)
    end)
    helpers.wait("Claude's status", function()
      return child.lua(
        [[
          local block_id = ...
          return vim.iter(require("rex_client.agents").list()):any(function(agent)
            return agent.block_id == block_id
          end)
        ]],
        claude
      )
    end)
    helpers.wait("focus on Claude", function()
      return child.focused() == claude
    end)
    return claude
  end

  local function screen(block_id)
    return child.lua(
      [[
        for _, buffer in ipairs(vim.api.nvim_list_bufs()) do
          if vim.b[buffer].rex_block == ... then
            return table.concat(vim.api.nvim_buf_get_lines(buffer, 0, -1, false), "\n")
          end
        end
      ]],
      block_id
    )
  end

  local function wait_screen(block_id, text)
    local ok = vim.wait(5000, function()
      return screen(block_id):find(text, 1, true) ~= nil
    end, 10)
    assert(ok, ("never saw %q in:\n%s"):format(text, screen(block_id)))
  end

  local function open_file(lines)
    local file = folder .. "/notes.txt"
    vim.fn.writefile(lines, file)
    child.lua("vim.cmd.stopinsert(); vim.cmd('topleft vsplit ' .. ...)", file)
  end

  it("starts in a split when there isn't one", function()
    child.open("work")
    local claude = start_claude()
    child.wait_panes({ { "row", { first, claude } } }, "Claude beside the terminal")
  end)

  it("hides without ending, then shows the same one", function()
    child.open("work")
    local claude = start_claude()
    toggle()
    child.wait_panes({ first }, "hidden")
    assert.are.same({ first, claude }, remote.blocks())
    toggle()
    child.wait_panes({ { "row", { first, claude } } }, "shown again")
    assert.are.same({ first, claude }, remote.blocks())
  end)

  it("starts only once when you press the key twice quickly", function()
    child.open("work")
    child.lua([[
      for _ = 1, 2 do
        require("sidekick.cli").toggle({ name = "claude", focus = true })
      end
    ]])
    helpers.wait("a Claude split", function()
      return #remote.blocks() > 1
    end)
    vim.wait(500)
    assert.are.equal(2, #remote.blocks())
  end)

  it("is found before it reports, and forgotten once it exits", function()
    vim.fn.writefile({ "#!/bin/bash", "read -r", "exit 3" }, folder .. "/claude")
    child.open("work")
    local claude = start_claude()
    toggle()
    child.wait_panes({ first }, "hidden")
    assert.are.same({ first, claude }, remote.blocks())
    remote.type(claude, "\r")
    child.wait("no Claude", "return #require('rex_client.agents').list() == 0")
  end)

  it("prefers the one in the current tab", function()
    child.open("work")
    start_claude()
    child.rex("new_tab")
    helpers.wait("second tab", function()
      return #remote.view().windows == 2 and child.focused() == remote.blocks(2)[1]
    end)
    local shell = remote.blocks(2)[1]
    remote.type(shell, folder .. "/claude\r")
    helpers.wait("second Claude", function()
      return child.lua("return #require('rex_client.agents').list()") == 2
    end)
    open_file({ "for the second" })
    child.lua("vim.ui.select = function() _G.asked = true end")
    child.lua("require('sidekick.cli').send({ msg = 'hello from here' })")
    wait_screen(shell, "hello from here")
    assert.is_nil(child.lua("return _G.asked"))
  end)

  it("asks when there are several", function()
    child.open("work")
    start_claude()
    remote.type(first, folder .. "/claude\r")
    helpers.wait("second Claude", function()
      return child.lua("return #require('rex_client.agents').list()") == 2
    end)
    child.lua([[
      vim.ui.select = function(items, options, choose)
        _G.asked = #items
        _G.labels = vim.tbl_map(options.format_item, items)
        choose(items[1])
      end
    ]])
    child.lua("require('sidekick.cli').send({ msg = 'which one' })")
    child.wait("question", "return _G.asked == 2 and _G.labels[1] ~= _G.labels[2]")
  end)

  it("receives a file reference", function()
    child.open("work")
    local claude = start_claude()
    open_file({ "one line" })
    child.lua("require('sidekick.cli').send({ msg = '{file}' })")
    wait_screen(claude, "notes.txt")
  end)

  it("receives a selection in one piece, without submitting it", function()
    child.open("work")
    local claude = start_claude()
    open_file({ "alpha", "beta", "gamma" })
    child.wait("normal mode", "return vim.fn.mode() == 'n'")
    child.type("ggVG")
    child.wait("selection", "return vim.fn.mode() == 'V'")
    child.lua("require('sidekick.cli').send({ msg = '{selection}' })")
    wait_screen(claude, "^[[201~")
    local text = screen(claude)
    local pasted = text:match("%^%[%[200~(.-)%^%[%[201~")
    assert.matches("alpha.*beta.*gamma", pasted)
    assert.is_nil(text:match("201~.*%^M"))
  end)

  it("leaves your keys with sidekick when Rex isn't used", function()
    toggle()
    child.lua("require('sidekick.cli').send({ msg = 'hi' })")
    assert.are.same({ "toggle", "send" }, child.lua("return _G.original_calls"))
    assert.are.same({ first }, remote.blocks())
  end)

  it("starts again after you end it", function()
    child.open("work")
    local ended = start_claude()
    child.rex("end_program")
    child.wait_panes({ first }, "ended")
    local claude = start_claude()
    assert.are_not.equal(ended, claude)
    child.wait_panes({ { "row", { first, claude } } }, "a new Claude")
  end)

  it("isn't mistaken for a shell where it has finished", function()
    child.open("work")
    remote.type(first, "printf '\\e]7501;state=done:app=claude-code\\e\\\\' | cat; clear\r")
    child.wait("finished Claude", "return #require('rex_client.agents').list() == 1")
    vim.wait(300)
    start_claude()
  end)

  it("shows up even when every terminal was hidden", function()
    child.open("work")
    child.lua("vim.cmd.stopinsert(); vim.cmd('topleft vnew'); vim.cmd('wincmd p | quit')")
    child.wait_panes({ "other" }, "hidden")
    vim.wait(300)
    local claude = start_claude()
    child.wait_panes({ { "row", { "other", claude } } }, "only Claude")
  end)

  it("leaves your keys with sidekick when no session is open", function()
    child.lua("require('rex_client').sessions(function() _G.listed = true end)")
    child.wait("connection", "return _G.listed")
    toggle()
    child.lua("require('sidekick.cli').send({ msg = 'hi' })")
    assert.are.same({ "toggle", "send" }, child.lua("return _G.original_calls"))
  end)
end)

local helpers = require("tests.rex_client.helpers")
local live = require("tests.rex_client.live")
local remotes = require("tests.rex_client.remote")

if live.rex == "" then
  describe("closing panes and staying safe", function()
    pending("needs the rex command")
  end)
  return
end

describe("closing panes and staying safe", function()
  local server, child, remote, first, right

  before_each(function()
    server = live.start_server()
    server.new_session("work")
    remote = remotes.connect(server, "work")
    first = remote.blocks()[1]
    right = remote.split(first)
    child = live.start_nvim(server.socket, 121, 30)
    child.open("work")
    child.wait_panes({ { "row", { first, right } } }, "both panes")
  end)

  after_each(function()
    child.quit()
    remote.close()
    server.stop()
  end)

  it("keeps the program running when you :q its split", function()
    child.lua("vim.cmd.stopinsert(); vim.cmd.quit()")
    child.wait_panes({ right }, "hidden split")
    remote.tab("another change")
    helpers.wait("the next change", function()
      return #child.panes() == 2
    end)
    assert.are.equal(right, child.panes()[1])
    assert.are.same({ first, right }, remote.blocks())
    child.lua("require('rex_client').open('work')")
    helpers.wait("the split after reopening", function()
      return vim.deep_equal(child.panes()[1], { "row", { first, right } })
    end)
  end)

  it("ends only the program you asked to end", function()
    child.rex("end_program")
    child.wait_panes({ right }, "ended pane")
    assert.are.same({ right }, remote.blocks())
  end)

  it("brings back a program you just ended", function()
    child.run("echo precious-$((1 + 1))")
    child.wait_text("precious-2")
    child.rex("end_program")
    child.wait_panes({ right }, "ended pane")
    child.rex("undo")
    child.wait_panes({ { "row", { first, right } } }, "undone")
    child.wait_text("precious-2")
    child.run("echo alive-$((2 + 2))")
    child.wait_text("alive-4")
  end)

  it("keeps the exit message until you close the pane", function()
    child.run("exit 3")
    child.wait_text("[Process exited 3]")
    child.wait_panes({ { "row", { first, right } } }, "still shown")
    child.rex("end_program")
    child.wait_panes({ right }, "closed")
  end)

  it("leaves a file window beside a terminal alone", function()
    local file = vim.fn.tempname()
    child.lua("vim.cmd.stopinsert(); vim.cmd('topleft 40vsplit ' .. ...)", file)
    child.wait_panes({ { "row", { "other", first, right } } }, "file window")
    local below = remote.split(right, "vertical")
    child.wait_panes(
      { { "row", { "other", first, { "col", { right, below } } } } },
      "split added beside the file"
    )
    remote.act("block.close", { block_id = first })
    child.wait_panes({ { "row", { "other", { "col", { right, below } } } } }, "pane closed")
    assert.are.equal(file, child.lua("return vim.api.nvim_buf_get_name(0)"))
    assert.are.equal(40, child.lua("return vim.api.nvim_win_get_width(0)"))
    remote.assert_settled()
  end)

  it("brings back the same tabs, splits and sizes after quitting", function()
    remote.act("session.resize_pane", {
      direction = "horizontal",
      before_block_id = first,
      after_block_id = right,
      ratio = 0.75,
    })
    local other = remote.tab("logs").block_ids[1]
    local expected = { { "row", { first, right } }, other }
    child.wait_panes(expected, "before quitting")
    child.quit()
    child = live.start_nvim(server.socket, 121, 30)
    child.open("work")
    child.wait_panes(expected, "after reopening")
    assert.are.equal(90, child.width(first))
  end)

  it("shows changes that were made while it was disconnected", function()
    child.lua("require('rex_client').connection().drop()")
    local below = remote.split(right, "vertical")
    child.wait_panes({ { "row", { first, { "col", { right, below } } } } }, "missed split")
  end)

  it("gives a message for a floating pane instead of breaking the layout", function()
    remote.act("session.float_block", { block_id = right, bounds = { 0.2, 0.2, 0.5, 0.5 } })
    child.wait_panes({ first }, "tiled pane only")
    child.wait(
      "message",
      "return vim.api.nvim_exec2('messages', { output = true }).output:find('floating') ~= nil"
    )
  end)

  it("doesn't change Rex's sizes when focus enters a narrow split", function()
    remote.act("session.focus_block", { block_id = right })
    helpers.wait("focus on the right", function()
      return child.focused() == right
    end)
    remote.act("session.resize_pane", {
      direction = "horizontal",
      before_block_id = first,
      after_block_id = right,
      ratio = 0.1,
    })
    helpers.wait("narrow split", function()
      return child.width(first) == 12
    end)
    remote.act("session.focus_block", { block_id = first })
    helpers.wait("focus on the narrow split", function()
      return child.focused() == first
    end)
    remote.assert_settled()
    assert.are.equal(0.1, remote.window(1).layers[1].layout.split.ratio)
    assert.are.equal(12, child.width(first))
  end)

  it("hides every pane when you close a zoomed tab", function()
    local other = remote.tab("logs").block_ids[1]
    child.wait_panes({ { "row", { first, right } }, other }, "two tabs")
    child.rex("zoom")
    child.wait_panes({ first, other }, "zoomed")
    child.lua("vim.cmd.stopinsert(); vim.cmd.tabclose()")
    remote.assert_settled()
    assert.are.same({ other }, child.panes())
    assert.are.same({ first, right }, remote.blocks())
  end)

  it("shows a session's last pane again after undo", function()
    remote.act("block.close", { block_id = right })
    child.wait_panes({ first }, "last pane")
    child.rex("end_program")
    child.wait_panes({ "other" }, "ended session")
    child.rex("undo")
    helpers.wait("the undone pane", function()
      return child.focused() == first
    end)
  end)

  it("keeps the open file when undo brings back the last pane", function()
    remote.act("block.close", { block_id = right })
    child.wait_panes({ first }, "last pane")
    child.lua("vim.cmd.stopinsert(); vim.cmd('topleft vsplit ' .. ...)", vim.fn.tempname())
    child.lua("vim.cmd.wincmd('l')")
    child.rex("end_program")
    child.wait_panes({ "other" }, "only the file")
    child.rex("undo")
    child.wait_panes({ "other", first }, "file and undone pane")
  end)
end)

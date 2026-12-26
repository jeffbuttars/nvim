local helpers = require("tests.rex_client.helpers")
local live = require("tests.rex_client.live")
local remotes = require("tests.rex_client.remote")

if live.rex == "" then
  describe("matching Rex and Neovim layouts", function()
    pending("needs the rex command")
  end)
  return
end

describe("matching Rex and Neovim layouts", function()
  local server, child, remote, first

  before_each(function()
    server = live.start_server()
    server.new_session("work")
    remote = remotes.connect(server, "work")
    first = remote.blocks()[1]
    child = live.start_nvim(server.socket, 121, 30)
  end)

  after_each(function()
    child.quit()
    remote.close()
    server.stop()
  end)

  describe("from Rex", function()
    it("shows every tab and split of a session", function()
      local right = remote.split(first)
      local other = remote.tab("logs").block_ids[1]
      child.open("work")
      child.wait_panes({ { "row", { first, right } }, other }, "tabs and splits")
    end)

    it("adds a split that was made elsewhere", function()
      child.open("work")
      local right = remote.split(first)
      local below = remote.split(right, "vertical")
      child.wait_panes({ { "row", { first, { "col", { right, below } } } } }, "new splits")
      remote.assert_settled()
    end)

    it("removes a pane that was closed elsewhere and keeps the others connected", function()
      local right = remote.split(first)
      child.open("work")
      child.wait_panes({ { "row", { first, right } } }, "both panes")
      remote.act("block.close", { block_id = right })
      child.wait_panes({ first }, "one pane")
      child.run("echo still-$((1 + 1))")
      child.wait_text("still-2")
      remote.assert_settled()
    end)

    it("follows tabs that are added, renamed and closed elsewhere", function()
      child.open("work")
      local tab = remote.tab("logs")
      child.wait_panes({ first, tab.block_ids[1] }, "new tab")
      local names =
        "return vim.tbl_map(function(t) return vim.t[t].name end, vim.api.nvim_list_tabpages())"
      assert.are.equal("logs", child.lua(names)[2])
      remote.act("session.set_window_label", { window_id = tab.window_id, label = "build" })
      child.wait("new tab name", "return vim.t[vim.api.nvim_list_tabpages()[2]].name == 'build'")
      remote.act("session.close_window", { window_id = tab.window_id })
      child.wait_panes({ first }, "closed tab")
      remote.assert_settled()
    end)

    it("moves a border that was moved elsewhere", function()
      local right = remote.split(first)
      child.open("work")
      child.wait_panes({ { "row", { first, right } } }, "both panes")
      remote.act("session.resize_pane", {
        direction = "horizontal",
        before_block_id = first,
        after_block_id = right,
        ratio = 0.25,
      })
      helpers.wait("moved border", function()
        return child.width(first) == 30
      end)
      remote.assert_settled()
      assert.are.equal(30, child.width(first))
    end)

    it("follows focus and zoom that changed elsewhere", function()
      local right = remote.split(first)
      child.open("work")
      child.wait_panes({ { "row", { first, right } } }, "both panes")
      remote.act("session.focus_block", { block_id = right })
      helpers.wait("focus", function()
        return child.focused() == right
      end)
      remote.act("session.zoom_block", { block_id = right, zoom = true })
      child.wait_panes({ right }, "zoomed")
      remote.act("session.zoom_block", { block_id = right, zoom = false })
      child.wait_panes({ { "row", { first, right } } }, "restored")
      assert.are.equal(right, child.focused())
      remote.assert_settled()
    end)
  end)

  describe("from Neovim", function()
    it("makes a new Rex tab", function()
      child.open("work")
      child.rex("new_tab")
      helpers.wait("Rex tab", function()
        return #remote.view().windows == 2
      end)
      child.wait_panes({ first, remote.blocks(2)[1] }, "new tab")
      helpers.wait("focus on the new tab", function()
        return child.focused() == remote.blocks(2)[1]
      end)
    end)

    it("splits to the right and below", function()
      child.open("work")
      child.rex("split_right")
      helpers.wait("right split", function()
        return #remote.blocks() == 2
      end)
      local right = remote.blocks()[2]
      helpers.wait("focus on the right split", function()
        return child.focused() == right
      end)
      child.rex("split_below")
      helpers.wait("lower split", function()
        return #remote.blocks() == 3
      end)
      local below = remote.blocks()[3]
      child.wait_panes({ { "row", { first, { "col", { right, below } } } } }, "both splits")
    end)

    it("sends a dragged border to Rex once", function()
      local right = remote.split(first)
      child.open("work")
      child.wait_panes({ { "row", { first, right } } }, "both panes")
      remote.assert_settled()
      local revision = remote.view().revision
      for width = 70, 90, 5 do
        child.lua(
          [[
            local block_id, width = ...
            for _, window in ipairs(vim.api.nvim_list_wins()) do
              if vim.b[vim.api.nvim_win_get_buf(window)].rex_block == block_id then
                vim.api.nvim_win_set_width(window, width)
              end
            end
          ]],
          first,
          width
        )
      end
      helpers.wait("Rex's new ratio", function()
        return remote.window(1).layers[1].layout.split.ratio == 0.75
      end)
      remote.assert_settled()
      assert.are.equal(revision + 1, remote.view().revision)
      assert.are.equal(90, child.width(first))
    end)

    it("tells Rex when you switch split or tab", function()
      local right = remote.split(first)
      local tab = remote.tab("logs")
      child.open("work")
      child.wait_panes({ { "row", { first, right } }, tab.block_ids[1] }, "layout")
      child.lua("vim.cmd.stopinsert(); vim.cmd.wincmd('l')")
      helpers.wait("split focus", function()
        return remote.window(1).focused_block_id == right
      end)
      child.lua("vim.cmd.tabnext()")
      helpers.wait("tab focus", function()
        return remote.view().active_window_id == tab.window_id
      end)
      remote.assert_settled()
    end)

    it("zooms a pane and restores the layout", function()
      local right = remote.split(first)
      child.open("work")
      local both = { { "row", { first, right } } }
      child.wait_panes(both, "both panes")
      child.rex("zoom")
      child.wait_panes({ first }, "zoomed")
      assert.are.equal(first, remote.window(1).tiled_zoomed_block_id)
      child.rex("zoom")
      child.wait_panes(both, "restored")
      assert.are.equal(60, child.width(first))
      remote.assert_settled()
    end)
  end)

  describe("with other windows around", function()
    it("shows a terminal once after you switch its window to a file and back", function()
      local right = remote.split(first)
      child.open("work")
      child.wait_panes({ { "row", { first, right } } }, "both panes")
      child.lua("vim.cmd.stopinsert(); _G.terminal = vim.api.nvim_get_current_buf()")
      local shown = child.focused()
      child.lua("vim.cmd.enew()")
      vim.wait(300)
      child.lua("vim.cmd.buffer(_G.terminal)")
      vim.wait(300)
      child.wait_panes({ { "row", { first, right } } }, "both panes once")
      assert.are.equal(shown, child.focused())
    end)

    it("shows a terminal once when you open it from a floating window", function()
      child.lua([[
        vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, {
          relative = "editor", row = 2, col = 2, width = 60, height = 15,
        })
      ]])
      child.open("work")
      local count = child.lua([[
        return #vim.tbl_filter(function(window)
          return vim.b[vim.api.nvim_win_get_buf(window)].rex_block ~= nil
        end, vim.api.nvim_list_wins())
      ]])
      assert.are.equal(1, count)
    end)

    it("keeps Rex's split sizes when another window closes", function()
      local right = remote.split(first)
      local below = remote.split(right, "vertical")
      remote.act("session.resize_pane", {
        direction = "vertical",
        before_block_id = right,
        after_block_id = below,
        ratio = 0.25,
      })
      child.open("work")
      child.wait_panes({ { "row", { first, { "col", { right, below } } } } }, "three panes")
      child.lua("vim.o.equalalways = true; vim.cmd.stopinsert(); vim.cmd('wincmd t | new')")
      vim.wait(300)
      child.lua("vim.cmd.close()")
      vim.wait(300)
      remote.assert_settled()
      local tiled = remote.window(1).layers[1].layout
      assert.are.equal(0.25, tiled.split.after.split.ratio)
    end)
  end)
end)

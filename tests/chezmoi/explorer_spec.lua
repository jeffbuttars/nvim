local plugins = vim.fn.stdpath("data") .. "/lazy/"
vim.opt.runtimepath:append({ plugins .. "codediff.nvim", plugins .. "nui.nvim" })

local helpers = require("tests.chezmoi.helpers")
local explorer = require("chezmoi_explorer")
local status = require("chezmoi_status")

describe("chezmoi explorer", function()
  local home

  local function open(path)
    explorer.open(path)
    local ready = vim.wait(5000, function()
      return vim.bo.filetype == "chezmoi-status" and vim.fn.maparg("]f", "n") ~= ""
    end)
    assert(ready, "the status tab did not open")
  end

  before_each(function()
    home = helpers.new_home()
  end)

  after_each(function()
    vim.cmd("tabclose")
    home.close()
  end)

  it("does not apply a file that is open in the status tab", function()
    home.track(".file", "old")
    open(home.path .. "/.file")
    helpers.write(home.source .. "/dot_file", "new")

    status.apply_on_save(home.source, home.source .. "/dot_file")

    assert.equal("old", helpers.read(home.path .. "/.file"))
  end)

  it("skips folders with ]f", function()
    helpers.write(home.source .. "/dot_a", "text")
    helpers.write(home.source .. "/dot_b/file", "text")
    open()

    vim.api.nvim_feedkeys("]f", "x", false)

    assert.matches("file", vim.api.nvim_get_current_line())
  end)

  it("runs a shortcut on the file under the cursor in the tree", function()
    home.track(".a", "old")
    home.track(".b", "old")
    helpers.write(home.path .. "/.a", "new")
    helpers.write(home.path .. "/.b", "new")
    open()
    vim.fn.search([[\.b$]])

    status.current("re_add")

    assert.equal("old", helpers.read(home.source .. "/dot_a"))
    assert.equal("new", helpers.read(home.source .. "/dot_b"))
  end)

  it("updates the tree after a shortcut in a diff pane", function()
    home.track(".a", "old")
    helpers.write(home.path .. "/.a", "new")
    open()
    local tree = vim.api.nvim_get_current_buf()
    vim.cmd("wincmd l")

    status.current("re_add")

    assert.same({ "No files are out of step" }, vim.api.nvim_buf_get_lines(tree, 0, -1, false))
  end)
end)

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
end)

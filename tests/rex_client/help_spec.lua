local help = require("rex_client.help")

local function help_text()
  return table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
end

describe("help window", function()
  local original_leader, original_columns, original_lines

  before_each(function()
    original_leader = vim.g.mapleader
    original_columns, original_lines = vim.o.columns, vim.o.lines
    vim.g.mapleader = " "
  end)

  after_each(function()
    vim.cmd("silent! only!")
    vim.g.mapleader = original_leader
    vim.o.columns, vim.o.lines = original_columns, original_lines
  end)

  it("lists the Rex keys that are really set", function()
    vim.keymap.set("n", "<leader>rq", "<Nop>", { desc = "A brand new key" })
    help.open()
    assert.matches("Space r q +A brand new key", help_text())
    vim.keymap.del("n", "<leader>rq")
    vim.api.nvim_win_close(0, true)
    help.open()
    assert.is_nil(help_text():find("A brand new key", 1, true))
  end)

  it("closes with q and puts you back where you were", function()
    vim.cmd.vsplit()
    local window = vim.api.nvim_get_current_win()
    local windows = vim.api.nvim_list_wins()
    help.open()
    assert.are_not.equal(window, vim.api.nvim_get_current_win())
    vim.api.nvim_feedkeys("q", "xt", false)
    assert.are.equal(window, vim.api.nvim_get_current_win())
    assert.are.same(windows, vim.api.nvim_list_wins())
  end)

  it("fits in a small Neovim window", function()
    vim.o.columns, vim.o.lines = 40, 12
    help.open()
    local config = vim.api.nvim_win_get_config(0)
    local border = 2
    assert.is_true(config.row >= 0 and config.col >= 0)
    assert.is_true(config.row + config.height + border <= vim.o.lines)
    assert.is_true(config.col + config.width + border <= vim.o.columns)
  end)
end)

local plugins = vim.fn.stdpath("data") .. "/lazy/"
vim.opt.runtimepath:append({ plugins .. "codediff.nvim", plugins .. "nui.nvim" })

local helpers = require("tests.chezmoi.helpers")
local explorer = require("chezmoi_explorer")
local lifecycle = require("codediff.ui.lifecycle")
local status = require("chezmoi_status")

describe("chezmoi explorer", function()
  local home

  local function open(path)
    explorer.open(path)
    local ready = vim.wait(5000, function()
      local original, modified = lifecycle.get_windows(vim.api.nvim_get_current_tabpage())
      return vim.bo.filetype == "chezmoi-status" and original and modified
    end)
    assert(ready, "the status tab did not open")
  end

  before_each(function()
    home = helpers.new_home()
  end)

  after_each(function()
    if #vim.api.nvim_list_tabpages() > 1 then
      vim.cmd("tabclose")
    end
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
    assert.is_false(home.said("could not show"))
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

  local function wait_for_diff(source)
    local shown = vim.wait(5000, function()
      return vim.fn.bufwinid(source) > 0
    end)
    assert(shown, "the diff did not open")
  end

  local function edit(path, text)
    local buf = vim.fn.bufnr(path)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text })
    return buf
  end

  it("saves both panes before a shortcut in the diff", function()
    home.track(".file", "old")
    helpers.write(home.path .. "/.file", "new")
    open()
    wait_for_diff(home.source .. "/dot_file")
    edit(home.source .. "/dot_file", "moved")
    vim.api.nvim_set_current_win(vim.fn.bufwinid(home.path .. "/.file"))

    status.current("apply")

    assert.equal("moved", helpers.read(home.path .. "/.file"))
  end)

  it("asks before r replaces an edited chezmoi copy", function()
    home.track(".file", "old")
    helpers.write(home.path .. "/.file", "new")
    open()
    wait_for_diff(home.source .. "/dot_file")
    vim.api.nvim_buf_call(edit(home.source .. "/dot_file", "edited"), vim.cmd.write)
    home.answer = 2

    vim.api.nvim_feedkeys("r", "x", false)

    assert.equal(1, home.questions)
    assert.equal("edited", helpers.read(home.source .. "/dot_file"))
  end)

  for _, command in ipairs({ "bdelete", "bwipeout" }) do
    it("still protects the home file after :" .. command .. " on the tree", function()
      home.track(".file", "old")
      open(home.path .. "/.file")
      wait_for_diff(home.source .. "/dot_file")
      vim.cmd(command)
      vim.cmd("tabnew")
      vim.cmd("tabclose")
      helpers.write(home.source .. "/dot_file", "new")

      status.apply_on_save(home.source, home.source .. "/dot_file")

      assert.equal("old", helpers.read(home.path .. "/.file"))
      explorer.open()
      assert.equal("chezmoi-status", vim.bo.filetype)
      assert.not_equal("", vim.fn.maparg("r", "n"))
    end)
  end

  for _, place in ipairs({ "a diff pane", "a normal window" }) do
    it("locks a copy forgotten from " .. place, function()
      home.track(".file", "old")
      helpers.write(home.path .. "/.file", "new")
      local source = home.source .. "/dot_file"
      if place == "a diff pane" then
        open()
        wait_for_diff(source)
        vim.api.nvim_set_current_win(vim.fn.bufwinid(source))
      else
        vim.cmd("tabnew " .. source)
      end
      local buf = vim.api.nvim_get_current_buf()

      status.current("forget")

      assert.is_nil(helpers.read(source))
      assert.is_false(vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].modifiable)
    end)
  end

  it("keeps the diff on the same file after an action", function()
    for _, name in ipairs({ ".a", ".b" }) do
      home.track(name, "old")
      helpers.write(home.path .. "/" .. name, "new")
    end
    open(home.path .. "/.b")
    wait_for_diff(home.source .. "/dot_b")
    vim.api.nvim_set_current_win(vim.fn.bufwinid(home.path .. "/.b"))

    status.current("re_add")
    vim.wait(500)
    status.current("re_add")

    assert.equal(home.path .. "/.b", vim.api.nvim_buf_get_name(0))
    assert.equal("old", helpers.read(home.source .. "/dot_a"))
  end)

  it("closes with q when it is the only tab", function()
    home.track(".file", "old")
    helpers.write(home.path .. "/.file", "new")
    open()
    vim.cmd("tabonly")

    vim.api.nvim_feedkeys("q", "x", false)

    assert.equal(1, #vim.api.nvim_list_tabpages())
    assert.not_equal("chezmoi-status", vim.bo.filetype)
  end)
end)

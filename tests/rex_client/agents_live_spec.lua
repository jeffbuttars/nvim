local helpers = require("tests.rex_client.helpers")
local live = require("tests.rex_client.live")
local remotes = require("tests.rex_client.remote")

if live.rex == "" then
  describe("agent sidebar", function()
    pending("needs the rex command")
  end)
  return
end

describe("agent sidebar", function()
  local server, child, work, other, work_pane, other_pane, popups

  local function report(remote, block_id, state, message)
    local encoded = message and ":msg=" .. vim.base64.encode(message) or ""
    remote.type(
      block_id,
      ("clear; printf '\\e]7501;state=%s:app=claude-code%s\\e\\\\'\r"):format(state, encoded)
    )
  end

  local function sidebar_text()
    return child.lua([[
      for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local buffer = vim.api.nvim_win_get_buf(window)
        if vim.bo[buffer].filetype == "rex-agents" then
          return table.concat(vim.api.nvim_buf_get_lines(buffer, 0, -1, false), "\n")
        end
      end
      return ""
    ]])
  end

  local function wait_sidebar(wanted, missing)
    local ok = vim.wait(5000, function()
      return (sidebar_text():find(wanted, 1, true) ~= nil) ~= (missing or false)
    end, 10)
    local problem = missing and "still shows" or "never showed"
    assert(ok, ("sidebar %s %q:\n%s"):format(problem, wanted, sidebar_text()))
  end

  local function wait_focus(block_id)
    helpers.wait("focus", function()
      return child.focused() == block_id
    end)
  end

  local function messages(pattern)
    local text = child.lua("return vim.api.nvim_exec2('messages', { output = true }).output")
    return select(2, text:gsub(pattern, ""))
  end

  local function sidebars()
    return child.lua([[
      return vim.tbl_map(function(tab)
        return #vim.tbl_filter(function(window)
          return vim.bo[vim.api.nvim_win_get_buf(window)].filetype == "rex-agents"
        end, vim.api.nvim_tabpage_list_wins(tab))
      end, vim.api.nvim_list_tabpages())
    ]])
  end

  before_each(function()
    server = live.start_server()
    server.new_session("work")
    server.new_session("other")
    work, other = remotes.connect(server, "work"), remotes.connect(server, "other")
    work_pane, other_pane = work.blocks()[1], other.blocks()[1]
    popups = vim.fn.tempname()
    local folder = vim.fn.tempname()
    vim.fn.mkdir(folder)
    vim.fn.writefile(
      { "#!/bin/sh", ('printf "%%s\\n" "$*" >> %s'):format(popups) },
      folder .. "/notify-send"
    )
    vim.fn.setfperm(folder .. "/notify-send", "rwxr-xr-x")
    child = live.start_nvim(server.socket, 121, 30)
    child.lua("vim.env.PATH = ... .. ':' .. vim.env.PATH; vim.env.SSH_TTY = nil", folder)
    child.open("work")
  end)

  after_each(function()
    child.quit()
    work.close()
    other.close()
    server.stop()
  end)

  it("lists agents from every session, even ones you haven't opened", function()
    report(work, work_pane, "working")
    report(other, other_pane, "blocked", "Approve this?")
    child.rex("toggle_agents")
    wait_sidebar("work")
    wait_sidebar("other")
    wait_sidebar("Approve this?")
  end)

  it("updates when a status changes", function()
    child.rex("toggle_agents")
    report(other, other_pane, "working", "Reading files")
    wait_sidebar("Reading files")
    report(other, other_pane, "done", "All finished")
    wait_sidebar("All finished")
    wait_sidebar("Reading files", true)
  end)

  it("removes an agent when its program or terminal ends", function()
    child.rex("toggle_agents")
    other.type(
      other_pane,
      "clear; bash --norc -c 'printf \"\\e]7501;state=done:app=short\\e\\\\\"'\r"
    )
    wait_sidebar("short")
    other.type(other_pane, "printf '\\e]7501;state=clear\\e\\\\'\r")
    wait_sidebar("short", true)
    report(other, other_pane, "working")
    wait_sidebar("claude-code")
    other.act("block.close", { block_id = other_pane })
    wait_sidebar("claude-code", true)
  end)

  it("shows on every tab and hides from all of them", function()
    child.rex("toggle_agents")
    work.tab("logs")
    helpers.wait("sidebar on both tabs", function()
      return vim.deep_equal(sidebars(), { 1, 1 })
    end)
    child.rex("toggle_agents")
    assert.are.same({ 0, 0 }, sidebars())
  end)

  it("doesn't change Rex's splits or sizes", function()
    local right = work.split(work_pane)
    child.wait_panes({ { "row", { work_pane, right } } }, "both panes")
    work.assert_settled()
    local before = work.window(1).layers[1].layout
    child.rex("toggle_agents")
    child.wait_panes({ { "row", { "other", work_pane, right } } }, "sidebar beside the panes")
    work.assert_settled()
    assert.are.same(before, work.window(1).layers[1].layout)
    assert.are.equal(1, math.abs(child.width(work_pane) - child.width(right)) <= 1 and 1 or 0)
    child.rex("toggle_agents")
    work.assert_settled()
    assert.are.same(before, work.window(1).layers[1].layout)
    assert.are.equal(60, child.width(work_pane))
  end)

  it("goes to the agent under the cursor and opens its session", function()
    report(other, other_pane, "blocked", "Approve this?")
    child.rex("toggle_agents")
    wait_sidebar("Approve this?")
    child.lua([[
      vim.cmd.stopinsert()
      for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.bo[vim.api.nvim_win_get_buf(window)].filetype == "rex-agents" then
          vim.api.nvim_set_current_win(window)
          vim.fn.search("Approve this?")
        end
      end
    ]])
    child.type("<CR>")
    wait_focus(other_pane)
    assert.are.equal(2, #child.panes())
  end)

  it("is right again after a dropped connection", function()
    report(other, other_pane, "working", "Before the drop")
    child.rex("toggle_agents")
    wait_sidebar("Before the drop")
    server.halt()
    child.wait("disconnect", "return vim.b.rex_state == 'reconnecting'")
    server.start()
    child.wait("reconnect", "return vim.b.rex_state == 'live'", 10000)
    wait_sidebar("Before the drop", true)
    other.close()
    other = remotes.connect(server, "other")
    report(other, other_pane, "working", "After the drop")
    wait_sidebar("After the drop")
  end)

  it("goes to the next blocked agent each time", function()
    local right = work.split(work_pane)
    child.wait_panes({ { "row", { work_pane, right } } }, "both panes")
    child.rex("toggle_agents")
    report(work, right, "blocked", "First question")
    report(other, other_pane, "blocked", "Second question")
    wait_sidebar("First question")
    wait_sidebar("Second question")
    local visited = {}
    for index = 1, 2 do
      child.rex("next_blocked")
      helpers.wait("jump " .. index, function()
        local focused = child.focused()
        return (focused == right or focused == other_pane) and not visited[focused]
      end)
      visited[child.focused()] = true
    end
    child.rex("next_blocked")
    helpers.wait("back to the first one", function()
      return child.focused() ~= nil and visited[child.focused()]
    end)
  end)

  it("says so when no agent is blocked", function()
    child.rex("next_blocked")
    child.wait(
      "message",
      "return vim.api.nvim_exec2('messages', { output = true }).output:find('No agent') ~= nil"
    )
  end)

  it("notifies once when an agent becomes blocked", function()
    report(other, other_pane, "working")
    report(other, other_pane, "blocked", "Need a hand")
    helpers.wait("notification", function()
      return messages("Need a hand") == 1
    end)
    report(other, other_pane, "blocked", "Need a hand")
    vim.wait(500)
    assert.are.equal(1, messages("Need a hand"))
  end)

  it("doesn't notify for the terminal you're looking at", function()
    child.rex("toggle_agents")
    report(work, work_pane, "blocked", "Right in front of you")
    wait_sidebar("Right in front")
    vim.wait(200)
    assert.are.equal(0, messages("Right in front of you"))
  end)

  it("uses a desktop popup when Neovim isn't focused", function()
    child.type("<Esc>[O")
    vim.wait(200)
    report(other, other_pane, "blocked", "Need a hand")
    helpers.wait("popup", function()
      return vim.fn.filereadable(popups) == 1
    end)
    assert.matches("Need a hand", table.concat(vim.fn.readfile(popups), "\n"))
    assert.are.equal(0, messages("Need a hand"))
  end)

  it("sends the popup to your own terminal over SSH", function()
    child.lua("vim.env.SSH_TTY = '/dev/pts/0'")
    child.type("<Esc>[O")
    vim.wait(200)
    report(other, other_pane, "blocked", "Approve this?")
    helpers.wait("popup sequence", function()
      return child.output():find("\27]9;[^\27]*Approve this%?\27\\") ~= nil
    end)
    assert.are.equal(0, vim.fn.filereadable(popups))
  end)

  it("leaves an empty window beside the list when you end the last terminal", function()
    child.rex("toggle_agents")
    child.wait_panes({ { "row", { "other", work_pane } } }, "list and terminal")
    child.rex("end_program")
    child.wait_panes({ { "row", { "other", "other" } } }, "list and empty window")
    vim.wait(300)
    assert.are.same({ 1 }, sidebars())
  end)

  it("quits Neovim when you :q the last terminal", function()
    child.rex("toggle_agents")
    child.wait_panes({ { "row", { "other", work_pane } } }, "list and terminal")
    child.lua("vim.cmd.stopinsert(); vim.schedule(vim.cmd.quit)")
    child.wait_exit()
    assert.are.same({ work_pane }, work.blocks())
  end)

  it("closes a tab when you end its last terminal", function()
    child.rex("toggle_agents")
    child.rex("new_tab")
    helpers.wait("list on both tabs", function()
      return vim.deep_equal(sidebars(), { 1, 1 }) and child.focused() ~= work_pane
    end)
    child.rex("end_program")
    child.wait_panes({ { "row", { "other", work_pane } } }, "only the first tab")
  end)
end)

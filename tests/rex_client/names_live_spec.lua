local helpers = require("tests.rex_client.helpers")
local live = require("tests.rex_client.live")
local remotes = require("tests.rex_client.remote")

if live.rex == "" then
  describe("tab names and clipboard", function()
    pending("needs the rex command")
  end)
  return
end

describe("tab names and clipboard", function()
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

  local function set_title(block_id, title)
    remote.type(block_id, ("clear; printf '\\e]2;%%s\\a' '%s'\r"):format(title))
  end

  local function wait_name(index, name)
    local seen
    local ok = vim.wait(5000, function()
      seen = child.lua("return vim.t[vim.api.nvim_list_tabpages()[...]].name", index)
      return seen == name
    end, 10)
    assert(ok, ("wanted tab name %q, got %q"):format(name, tostring(seen)))
  end

  it("shows the terminal's title on an unnamed tab", function()
    child.open("work")
    set_title(first, "Fix the login bug")
    wait_name(1, "Fix the login bug")
    set_title(first, "Write the docs")
    wait_name(1, "Write the docs")
  end)

  it("keeps the name of a tab you named", function()
    local tab = remote.tab("logs")
    child.open("work")
    set_title(tab.block_ids[1], "something else")
    set_title(first, "first title")
    wait_name(1, "first title")
    wait_name(2, "logs")
  end)

  it("keeps strange characters in a title from breaking the tab line", function()
    child.open("work")
    set_title(first, "50%#Error# done %{1+1} " .. ("long "):rep(30))
    helpers.wait("title", function()
      return (child.lua("return vim.t.name") or ""):find("50") ~= nil
    end)
    local shown =
      child.lua("return vim.api.nvim_eval_statusline(vim.t.name, { maxwidth = 200 }).str")
    assert.are.equal("50%#Error# done %{1+1} ", shown:sub(1, 23))
    assert.is_true(vim.fn.strdisplaywidth(shown) <= 30, shown)
  end)

  it("lets Neovim inside a Rex terminal copy to your clipboard", function()
    child.lua([[
      _G.copied = {}
      local function copy(lines)
        table.insert(_G.copied, table.concat(lines, "\n"))
      end
      local function paste()
        return {}
      end
      vim.g.clipboard = {
        name = "test",
        copy = { ["+"] = copy, ["*"] = copy },
        paste = { ["+"] = paste, ["*"] = paste },
      }
    ]])
    child.open("work")
    local options = helpers.config_root .. "/lua/config/options.lua"
    child.run(
      "clear; env -u SSH_TTY -u HERDR_ENV nvim --clean -n -c 'luafile "
        .. options
        .. '\' -c \'call setreg("+", "from the inside")\''
    )
    child.wait("copied text", "return vim.list_contains(_G.copied, 'from the inside')")
  end)
end)

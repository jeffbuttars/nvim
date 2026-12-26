local ghostty = require("rex_client.ghostty")

local function render(text, columns, rows)
  local buffer = vim.api.nvim_create_buf(false, true)
  local window = vim.api.nvim_open_win(buffer, true, {
    relative = "editor",
    row = 0,
    col = 0,
    width = columns,
    height = rows,
  })
  local channel = vim.api.nvim_open_term(buffer, { force_crlf = false })
  vim.api.nvim_chan_send(channel, text)
  local function lines()
    vim.wait(30)
    return vim.tbl_map(vim.trim, vim.api.nvim_buf_get_lines(buffer, 0, -1, false))
  end
  return channel, lines, function()
    vim.api.nvim_win_close(window, true)
  end
end

describe("ghostty.to_vt", function()
  it("restores the shell screen behind a full-screen app", function()
    local snapshot = ghostty.encode(30, 5, "shell prompt\27[?1049h\27[Hfull screen app")
    local channel, lines, close = render(ghostty.to_vt(snapshot, 1000), 30, 5)
    assert.are.equal("full screen app", lines()[1])
    vim.api.nvim_chan_send(channel, "\27[?1049l")
    assert.are.equal("shell prompt", lines()[1])
    close()
  end)

  it("limits how much history is loaded", function()
    local output = {}
    for index = 1, 20000 do
      output[index] = "line " .. index
    end
    local snapshot = ghostty.encode(80, 24, table.concat(output, "\r\n"))
    local text = ghostty.to_vt(snapshot, 1000)
    local _, count = text:gsub("line %d+", "")
    assert.is_true(count >= 1000 and count < 2500, "kept " .. count .. " lines")
    assert.matches("line 20000", text)
  end)
end)

describe("ghostty.check", function()
  it("explains a missing or mismatched library", function()
    assert.matches("libghostty%-vt.*not found", ghostty.check("libghostty-missing.so.0"))
    local newer = "GHOSTSNP\2\0" .. ghostty.encode(20, 5, "x"):sub(11)
    local ok, message = pcall(ghostty.to_vt, newer, 1000)
    assert.is_false(ok)
    assert.matches("snapshot.*version", message)
    assert.is_nil(ghostty.check())
  end)
end)

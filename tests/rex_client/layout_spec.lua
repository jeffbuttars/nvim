local layout = require("rex_client.layout")

local function split(direction, ratio, before, after)
  return { split = { direction = direction, ratio = ratio, before = before, after = after } }
end

local function leaf(block_id)
  return { block_id = block_id }
end

local function everything()
  return true
end

describe("layout", function()
  local panes, buffers

  local function show(node)
    vim.cmd("silent! tabonly | silent! only")
    vim.o.columns, vim.o.lines = 121, 42
    panes, buffers = {}, {}
    local tree = layout.prune(node, everything)
    layout.build(tree, vim.api.nvim_get_current_win(), function(window, block_id)
      buffers[block_id] = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_win_set_buf(window, buffers[block_id])
      panes[block_id] = window
    end)
    layout.resize(tree, panes)
    return tree
  end

  it("turns nested Rex splits into the right Neovim splits", function()
    show(
      split("horizontal", 0.25, leaf("left"), split("vertical", 0.5, leaf("top"), leaf("bottom")))
    )
    local expected = {
      "row",
      {
        { "leaf", panes.left },
        { "col", { { "leaf", panes.top }, { "leaf", panes.bottom } } },
      },
    }
    assert.are.same(expected, vim.fn.winlayout())
    assert.are.equal(30, vim.api.nvim_win_get_width(panes.left))
  end)

  it("works out the Rex size of a border moved in Neovim", function()
    local tree = show(split("horizontal", 0.5, leaf("left"), leaf("right")))
    local before = layout.sizes(tree, panes)
    vim.api.nvim_win_set_width(panes.left, 90)
    assert.are.same({
      {
        direction = "horizontal",
        before_block_id = "left",
        after_block_id = "right",
        ratio = 0.75,
      },
    }, layout.moved_borders(before, layout.sizes(tree, panes)))
  end)

  it("ignores a layout update that arrives late", function()
    local newest = layout.newest()
    assert.is_true(newest.accept(5))
    assert.is_false(newest.accept(4))
    assert.is_true(newest.accept(6))
  end)
end)

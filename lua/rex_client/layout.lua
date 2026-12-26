local M = {}

local HORIZONTAL = "horizontal"

function M.prune(node, is_shown)
  if not node then
    return nil
  end
  if not node.split then
    return node.block_id and is_shown(node.block_id) and { block_id = node.block_id } or nil
  end
  local before = M.prune(node.split.before, is_shown)
  local after = M.prune(node.split.after, is_shown)
  if not (before and after) then
    return before or after
  end
  return {
    direction = node.split.direction,
    ratio = node.split.ratio,
    before = before,
    after = after,
  }
end

function M.leaves(node, found)
  found = found or {}
  if node and node.block_id then
    found[#found + 1] = node.block_id
  elseif node then
    M.leaves(node.before, found)
    M.leaves(node.after, found)
  end
  return found
end

local function same_shape(one, other)
  if one.block_id or other.block_id then
    return one.block_id == other.block_id
  end
  return one.direction == other.direction
    and same_shape(one.before, other.before)
    and same_shape(one.after, other.after)
end

function M.build(node, window, place)
  if node.block_id then
    return place(window, node.block_id)
  end
  local sideways = node.direction == HORIZONTAL
  local added = vim.api.nvim_open_win(vim.api.nvim_win_get_buf(window), false, {
    win = window,
    split = sideways and "right" or "below",
    width = sideways and math.max(math.floor(vim.api.nvim_win_get_width(window) / 2), 1) or nil,
    height = not sideways and math.max(math.floor(vim.api.nvim_win_get_height(window) / 2), 1)
      or nil,
  })
  M.build(node.before, window, place)
  M.build(node.after, added, place)
end

local function filter(node, is_shown)
  if not node then
    return nil
  end
  if node.block_id then
    return is_shown(node.block_id) and node or nil
  end
  local before = filter(node.before, is_shown)
  local after = filter(node.after, is_shown)
  if not (before and after) then
    return before or after
  end
  return vim.tbl_extend("force", node, { before = before, after = after })
end

function M.filter(tree, block_ids)
  return filter(tree, function(block_id)
    return vim.list_contains(block_ids, block_id)
  end)
end

-- Rebuilds only the smallest part of the tree that differs, so other windows stay as they are.
function M.update(old, new, panes, place, close)
  if same_shape(old, new) then
    return
  end
  if old.direction and old.direction == new.direction then
    local old_before = M.filter(old, M.leaves(new.before))
    local old_after = M.filter(old, M.leaves(new.after))
    if
      old_before
      and old_after
      and same_shape(old_before, old.before)
      and same_shape(old_after, old.after)
    then
      M.update(old.before, new.before, panes, place, close)
      M.update(old.after, new.after, panes, place, close)
      return
    end
  end
  local leaves = M.leaves(old)
  local anchor = panes[leaves[1]]
  for index = 2, #leaves do
    close(panes[leaves[index]])
  end
  M.build(new, anchor, place)
end

local function measure(node, panes, axis)
  if node.block_id then
    local window = panes[node.block_id]
    return axis == HORIZONTAL and vim.api.nvim_win_get_width(window)
      or vim.api.nvim_win_get_height(window)
  end
  local before, after = measure(node.before, panes, axis), measure(node.after, panes, axis)
  return node.direction == axis and before + 1 + after or math.max(before, after)
end

function M.resize(tree, panes)
  local targets = {}
  local function assign(node, width, height)
    if node.block_id then
      targets[#targets + 1] = { window = panes[node.block_id], width = width, height = height }
      return
    end
    local sideways = node.direction == HORIZONTAL
    local total = (sideways and width or not sideways and height)
      or measure(node, panes, node.direction)
    local cells = total - 1
    local before = math.max(math.min(math.floor(node.ratio * cells + 0.5), cells - 1), 1)
    if sideways then
      assign(node.before, before, height)
      assign(node.after, cells - before, height)
    else
      assign(node.before, width, before)
      assign(node.after, width, cells - before)
    end
  end
  assign(tree)
  -- Setting one window's size also changes its neighbor, so one pass isn't enough.
  for _ = 1, 3 do
    for _, target in ipairs(targets) do
      if target.width and vim.api.nvim_win_get_width(target.window) ~= target.width then
        vim.api.nvim_win_set_width(target.window, target.width)
      end
      if target.height and vim.api.nvim_win_get_height(target.window) ~= target.height then
        vim.api.nvim_win_set_height(target.window, target.height)
      end
    end
  end
end

function M.sizes(tree, panes)
  local borders = {}
  local function visit(node)
    if node.block_id then
      return
    end
    local before = measure(node.before, panes, node.direction)
    local after = measure(node.after, panes, node.direction)
    borders[#borders + 1] = {
      direction = node.direction,
      before_block_id = M.leaves(node.before)[1],
      after_block_id = M.leaves(node.after)[1],
      before = before,
      total = before + after,
    }
    visit(node.before)
    visit(node.after)
  end
  visit(tree)
  return {
    width = measure(tree, panes, HORIZONTAL),
    height = measure(tree, panes, "vertical"),
    borders = borders,
  }
end

function M.moved_borders(old, new)
  local moved = {}
  for index, border in ipairs(new.borders) do
    if border.before ~= old.borders[index].before then
      moved[#moved + 1] = {
        direction = border.direction,
        before_block_id = border.before_block_id,
        after_block_id = border.after_block_id,
        ratio = border.before / border.total,
      }
    end
  end
  return moved
end

function M.newest()
  local newest = { revision = 0 }
  function newest.accept(revision)
    if revision < newest.revision then
      return false
    end
    newest.revision = revision
    return true
  end
  return newest
end

return M

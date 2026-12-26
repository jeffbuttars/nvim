local status = require("chezmoi_status")

local M = {}

-- chezmoi copies shown in the diff; saving one must not apply it over the home file
M.guarded = {}

local ns = vim.api.nvim_create_namespace("chezmoi_explorer")
local state

local help = {
  "<CR> show diff     m edit in diff     ]f [f next/prev file",
  "a add   r re-add   f forget   A apply   R refresh",
  "<leader>b toggle tree   <leader>e focus tree   q close",
  "In the diff: ]c [c next/prev change, do dp move a change",
}

local panel_keymaps

local function alive()
  return state ~= nil and vim.api.nvim_tabpage_is_valid(state.tab)
end

-- :bdelete and :bwipeout can remove the tree while its tab stays open
local function tree_loaded()
  return state.buf ~= nil and vim.api.nvim_buf_is_loaded(state.buf)
end

function M.is_current()
  return alive() and vim.api.nvim_get_current_tabpage() == state.tab
end

local function panel_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

local function files_in(items)
  return vim.tbl_filter(function(item)
    return item.status ~= nil and not item.folder
  end, items)
end

local function line_of(path)
  for index, item in ipairs(state.items) do
    if item.path == path then
      return index
    end
  end
end

local function icon_for(item, is_folder)
  if is_folder then
    return require("codediff.config").options.explorer.icons.folder_open, "Directory"
  end
  local ok, icons = pcall(require, "mini.icons")
  if ok then
    return icons.get("file", item.path)
  end
  return "", "Normal"
end

local function render()
  if not tree_loaded() then
    return
  end
  local folders = {}
  for _, item in ipairs(state.items) do
    if item.parent then
      folders[item.parent] = true
    end
  end

  local lines, marks = {}, {}
  for row, item in ipairs(state.items) do
    local indent = ""
    local node = item.parent
    while node and node.parent do
      indent = (node.last and "  " or "│ ") .. indent
      node = node.parent
    end
    if item.parent then
      indent = indent .. (item.last and "└ " or "├ ")
    end
    local icon, icon_group = icon_for(item, item.folder or folders[item])
    lines[row] = indent .. icon .. " " .. item.name
    table.insert(marks, { row - 1, 0, { end_col = #indent, hl_group = "Comment" } })
    table.insert(marks, { row - 1, #indent, { end_col = #indent + #icon, hl_group = icon_group } })
    if item.status then
      local group = item.status:find("D") and "DiagnosticError" or "DiagnosticWarn"
      local virt_text = { { item.status .. " ", group } }
      table.insert(marks, { row - 1, 0, { virt_text = virt_text, virt_text_pos = "right_align" } })
    end
    if item.path == state.selected then
      table.insert(marks, { row - 1, 0, { line_hl_group = "CodeDiffExplorerSelected" } })
    end
  end
  if #lines == 0 then
    lines = { "No files are out of step" }
  end

  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.bo[state.buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(state.buf, ns, mark[1], mark[2], mark[3])
  end
end

local function session_config(path)
  -- a file chezmoi wants to remove has no copy, so compare it with an empty one
  local source = status.find_source(path) or "/dev/null"
  M.guarded[source] = true
  return {
    original = { relative = "", absolute = path },
    modified = { relative = "", absolute = source },
    layout = "side-by-side",
  }
end

local function show(path)
  if not require("codediff.ui.view").update(state.tab, session_config(path), true) then
    vim.notify("CodeDiff could not show " .. path, vim.log.levels.ERROR)
    return
  end
  state.selected = path
  render()
end

local function cursor_item()
  if vim.api.nvim_get_current_buf() == state.buf then
    return state.items[vim.api.nvim_win_get_cursor(0)[1]]
  end
  return state.items[line_of(state.selected) or 0]
end

local open_panel, focus_panel

-- keep is a file to go on showing even if it is no longer out of step
local function refresh(keep)
  if not alive() then
    return
  end
  local row = panel_open() and vim.api.nvim_win_get_cursor(state.win)[1] or 1
  local items = status.items()
  if not items then
    return
  end
  state.items = items
  render()
  if panel_open() then
    vim.api.nvim_win_set_cursor(state.win, { math.min(row, math.max(#state.items, 1)), 0 })
  end
  if keep and vim.uv.fs_stat(keep) and status.find_source(keep) then
    show(keep)
    return
  elseif keep then
    -- the diff moves to another file, so the next shortcut must not act on it unseen
    focus_panel()
  end
  local files = files_in(state.items)
  if #files == 0 then
    require("codediff.ui.view").show_welcome(state.tab)
  elseif line_of(state.selected) then
    show(state.selected)
  else
    show(files[1].path)
  end
end

local function step(offset)
  local files = files_in(state.items)
  if #files == 0 then
    return
  end
  local index = 0
  for i, item in ipairs(files) do
    if item.path == state.selected then
      index = i
    end
  end
  local target = files[(index - 1 + offset) % #files + 1]
  show(target.path)
  if panel_open() then
    vim.api.nvim_win_set_cursor(state.win, { line_of(target.path), 0 })
  end
end

local function focus_diff()
  local _, modified = require("codediff.ui.lifecycle").get_windows(state.tab)
  if modified and vim.api.nvim_win_is_valid(modified) then
    vim.api.nvim_set_current_win(modified)
  end
end

function open_panel()
  if not tree_loaded() then
    state.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[state.buf].filetype = "chezmoi-status"
    panel_keymaps()
    render()
  end
  local width = require("codediff.config").options.explorer.width
  vim.cmd("topleft vertical " .. width .. "split")
  state.win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.win, state.buf)
  local options = {
    number = true,
    relativenumber = true,
    cursorline = true,
    wrap = false,
    signcolumn = "no",
    foldcolumn = "0",
    winfixwidth = true,
    diff = false,
    scrollbind = false,
    cursorbind = false,
    winbar = " Chezmoi status   g? help",
  }
  for name, value in pairs(options) do
    vim.api.nvim_set_option_value(name, value, { win = state.win, scope = "local" })
  end
  vim.cmd("wincmd =")
end

local function toggle_panel()
  if panel_open() then
    vim.api.nvim_win_close(state.win, false)
    vim.cmd("wincmd =")
  else
    open_panel()
  end
end

function focus_panel()
  if panel_open() then
    vim.api.nvim_set_current_win(state.win)
  else
    open_panel()
  end
end

local function select_line(then_focus)
  local item = cursor_item()
  if not item or not item.status or item.folder then
    vim.notify("Pick a file to see its diff")
    return
  end
  if then_focus then
    -- CodeDiff returns to the current window after switching files, so move there first
    focus_diff()
  end
  show(item.path)
end

local function operate(name)
  local item = cursor_item()
  if not item or not item.status then
    vim.notify("Pick a line that shows a status")
    return
  end
  local source = status.find_source(item.path)
  if not status.save_without_applying({ item.path, source }) then
    return
  end
  status.operations[name](item)
  vim.cmd("silent! checktime")
  refresh()
end

M.refresh = refresh

function M.in_tree()
  return alive() and vim.api.nvim_get_current_buf() == state.buf
end

-- runs an action on the file under the cursor in the tree
function M.run(action)
  if action == "merge" then
    select_line(true)
  else
    operate(action)
  end
end

local function diff_keymaps()
  local api = require("codediff.api")
  for lhs, rhs in pairs({
    ["]f"] = function()
      step(1)
    end,
    ["[f"] = function()
      step(-1)
    end,
    ["<leader>b"] = toggle_panel,
    ["<leader>e"] = focus_panel,
  }) do
    api.set_keymap(state.tab, "n", lhs, rhs)
  end
end

function panel_keymaps()
  local panel = {
    ["]f"] = function()
      step(1)
    end,
    ["[f"] = function()
      step(-1)
    end,
    ["<leader>b"] = toggle_panel,
    ["<leader>e"] = focus_panel,
    ["<CR>"] = function()
      select_line(false)
    end,
    ["<2-LeftMouse>"] = function()
      select_line(false)
    end,
    m = function()
      select_line(true)
    end,
    a = function()
      operate("add")
    end,
    r = function()
      operate("re_add")
    end,
    f = function()
      operate("forget")
    end,
    A = function()
      operate("apply")
    end,
    R = function()
      refresh()
    end,
    q = function()
      if #vim.api.nvim_list_tabpages() == 1 then
        vim.cmd("tabnew | tabprevious")
      end
      vim.cmd.tabclose()
    end,
    ["g?"] = function()
      vim.notify(table.concat(help, "\n"))
    end,
  }
  for lhs, rhs in pairs(panel) do
    vim.keymap.set("n", lhs, rhs, { buffer = state.buf, nowait = true })
  end
end

function M.open(path)
  if alive() then
    vim.api.nvim_set_current_tabpage(state.tab)
    if not tree_loaded() then
      open_panel()
    end
    refresh()
    if path then
      show(path)
    end
    return
  end

  local items = status.items()
  if not items then
    return
  end
  local first = files_in(items)[1]
  path = path or (first and first.path)
  if not path then
    local message = #items > 0 and "Only folders are out of step, run chezmoi apply"
      or "No files are out of step (scripts are not shown)"
    vim.notify(message)
    return
  end

  -- CodeDiff takes extra keys only once its panes have rendered, and leaves the cursor in them
  require("codediff.ui.view").create(session_config(path), "", function()
    vim.schedule(function()
      diff_keymaps()
      focus_panel()
    end)
  end)
  state = { tab = vim.api.nvim_get_current_tabpage(), items = items, selected = path }
  open_panel()
  if line_of(path) then
    vim.api.nvim_win_set_cursor(state.win, { line_of(path), 0 })
  end

  local group = vim.api.nvim_create_augroup("ChezmoiExplorer", {})
  vim.api.nvim_create_autocmd("TabClosed", {
    group = group,
    callback = function()
      if alive() then
        return
      end
      if tree_loaded() then
        vim.api.nvim_buf_delete(state.buf, { force = true })
      end
      state, M.guarded = nil, {}
      vim.api.nvim_del_augroup_by_id(group)
    end,
  })
end

return M

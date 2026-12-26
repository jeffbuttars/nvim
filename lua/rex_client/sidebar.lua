local agents = require("rex_client.agents")

local M = {}

local WIDTH = 32
local FILETYPE = "rex-agents"
local ICONS = { blocked = "●", error = "✗", done = "✓", working = "◐", idle = "○" }
local HIGHLIGHTS = {
  blocked = "DiagnosticWarn",
  error = "DiagnosticError",
  done = "DiagnosticOk",
  working = "DiagnosticInfo",
  idle = "Comment",
}

local namespace = vim.api.nvim_create_namespace("rex_client_agents")
local buffer, on_choose, shown
local rows = {}

function M.fit(text, width)
  text = vim.fn.strtrans((text:gsub("%c+", " ")))
  if vim.fn.strdisplaywidth(text) <= width then
    return text
  end
  while vim.fn.strdisplaywidth(text) > width - 1 do
    text = vim.fn.strcharpart(text, 0, vim.fn.strcharlen(text) - 1)
  end
  return text .. "…"
end

function M.lines(list, width)
  if #list == 0 then
    return { { text = M.fit("No agents yet", width), highlight = "Comment" } }
  end
  local lines = {}
  for _, agent in ipairs(list) do
    lines[#lines + 1] = {
      text = M.fit(("%s %s  %s"):format(ICONS[agent.state], agent.session, agent.app), width),
      highlight = HIGHLIGHTS[agent.state],
      agent = agent,
    }
    local message = agent.message ~= "" and ": " .. agent.message or ""
    lines[#lines + 1] = {
      text = M.fit("  " .. agent.state .. message, width),
      highlight = "Comment",
      agent = agent,
    }
  end
  return lines
end

function M.is_sidebar(window)
  return vim.bo[vim.api.nvim_win_get_buf(window)].filetype == FILETYPE
end

local function find(tab)
  return vim.iter(vim.api.nvim_tabpage_list_wins(tab)):find(M.is_sidebar)
end

local function style(window)
  local options = { scope = "local", win = window }
  for _, name in ipairs({ "number", "relativenumber", "cursorcolumn", "wrap", "list" }) do
    vim.api.nvim_set_option_value(name, false, options)
  end
  vim.api.nvim_set_option_value("signcolumn", "no", options)
  vim.api.nvim_set_option_value("winfixwidth", true, options)
end

function M.render()
  if not shown then
    return
  end
  rows = M.lines(agents.list(), WIDTH - 1)
  vim.bo[buffer].modifiable = true
  vim.api.nvim_buf_set_lines(
    buffer,
    0,
    -1,
    false,
    vim.tbl_map(function(row)
      return row.text
    end, rows)
  )
  vim.bo[buffer].modifiable = false
  vim.api.nvim_buf_clear_namespace(buffer, namespace, 0, -1)
  for index, row in ipairs(rows) do
    vim.api.nvim_buf_set_extmark(buffer, namespace, index - 1, 0, { line_hl_group = row.highlight })
  end
end

local function show_everywhere()
  if not shown then
    return
  end
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    if not find(tab) then
      vim.api.nvim_win_call(vim.api.nvim_tabpage_get_win(tab), function()
        style(vim.api.nvim_open_win(buffer, false, { split = "left", win = -1, width = WIDTH }))
      end)
    end
  end
end

local function close_lonely()
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local windows = vim.tbl_filter(function(window)
      return vim.api.nvim_win_get_config(window).relative == ""
    end, vim.api.nvim_tabpage_list_wins(tab))
    if #windows == 1 and M.is_sidebar(windows[1]) then
      if #vim.api.nvim_list_tabpages() > 1 then
        vim.api.nvim_win_close(windows[1], true)
      else
        vim.cmd("confirm quit")
      end
    end
  end
end

local function hide()
  shown = false
  for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
    local window = find(tab)
    if window then
      vim.api.nvim_win_close(window, true)
    end
  end
end

local function create()
  buffer = vim.api.nvim_create_buf(false, true)
  vim.bo[buffer].bufhidden = "hide"
  vim.bo[buffer].filetype = FILETYPE
  vim.keymap.set("n", "<CR>", function()
    local row = rows[vim.api.nvim_win_get_cursor(0)[1]]
    if row and row.agent then
      on_choose(row.agent)
    end
  end, { buffer = buffer, desc = "Go to this agent" })

  local group = vim.api.nvim_create_augroup("RexClientSidebar", { clear = true })
  vim.api.nvim_create_autocmd("TabNew", {
    group = group,
    callback = vim.schedule_wrap(show_everywhere),
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = vim.schedule_wrap(function()
      if shown then
        close_lonely()
      end
    end),
  })
  -- The autocmds in config/autocmds.lua turn line numbers on in the window you enter.
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "FocusGained", "InsertLeave" }, {
    group = group,
    callback = vim.schedule_wrap(function()
      if M.is_sidebar(0) then
        style(vim.api.nvim_get_current_win())
      end
    end),
  })
end

function M.toggle(choose)
  on_choose = choose
  if shown then
    return hide()
  end
  if not (buffer and vim.api.nvim_buf_is_valid(buffer)) then
    create()
  end
  shown = true
  M.render()
  show_everywhere()
end

return M

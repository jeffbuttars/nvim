local M = {}

local function key_lines()
  local leader = vim.g.mapleader or "\\"
  local prefix = leader .. "r"
  local lines = {}
  for _, map in ipairs(vim.api.nvim_get_keymap("n")) do
    if vim.startswith(map.lhs, prefix) and #map.lhs > #prefix and map.desc then
      local shown = (leader == " " and "Space" or leader) .. " r " .. map.lhs:sub(#prefix + 1)
      lines[#lines + 1] = ("  %-16s %s"):format(shown, map.desc)
    end
  end
  table.sort(lines)
  return lines
end

local function content()
  local lines = {
    "# Start here",
    "  :Rex             pick a session, or make a new one",
    "  :Rex work        open the session called work, or create it",
    "  :RexHelp         show this help",
    "",
    "  A session is a set of tabs, and each tab can hold several terminals.",
    "  They live in the Rex server, so they keep running when you quit Neovim.",
    "",
    "# Typing or moving around",
    "  Ctrl-\\ Ctrl-n    stop typing, so Neovim's keys work again",
    "  Ctrl-b           the prefix: works even while typing, see below",
    "  i                go back to typing in the terminal",
    "",
    "  When you aren't typing in the terminal:",
    "  Ctrl-w h/j/k/l   move to another split",
    "  gt / gT          next / previous tab",
    "  Ctrl-u / Ctrl-d  scroll up / down",
    "",
    "# Ctrl-b, then... (in a Rex terminal, like herdr)",
    "  c  n  p  1-9     new tab, next, previous, go to tab",
    "  v  -             split right, split below",
    "  h  j  k  l       move to another split",
    "  z  x             zoom, end program",
    "  b                show or hide agents",
    "  H  L             previous, next session",
    "  ?                this help",
    "  Ctrl-b           send a real Ctrl-b to the program",
    "",
    "# Rex keys (stop typing first)",
  }
  vim.list_extend(lines, key_lines())
  return vim.list_extend(lines, {
    "",
    "# Hide or end?",
    "  :q               hides one terminal, its program keeps running",
    "  :tabclose        hides the whole tab, its programs keep running",
    "  :qa              quits Neovim, everything keeps running",
    "  End program      really ends it, and undo works for about a minute",
    "",
    "  To bring back something you hid, open the same session again.",
    "",
    "# Agents",
    "  The agent list shows every terminal that reports a status, such as",
    "  Claude Code, from all sessions. Ones that need you come first.",
    "  Ctrl-w h         move to the list",
    "  Enter            go to the agent under the cursor",
    "",
    "  Done turns to idle once you visit the terminal. You get a message when",
    "  an agent becomes blocked, or a popup if Neovim isn't focused.",
    "",
    "# Claude",
    "  Once you've used Rex, your sidekick keys use a Claude in Rex:",
    "  <leader>ac       start, show or hide Claude",
    "  <leader>af       send the file",
    "  <leader>av       send the selection",
    "",
    "# If something looks wrong",
    "  Typing does nothing      Press i first. If Rex is disconnected, it",
    "                           reconnects by itself.",
    "  Rex isn't running        Run: rex server start",
    "  [Process exited 1]       The program stopped with an error. Use End",
    "                           program to close its split.",
    "  The size looks wrong     Another app is showing this terminal too.",
    "                           Leave the split and come back to fix it.",
    "  A pane is missing        Floating panes can't be shown yet.",
  })
end

function M.open()
  local lines = content()
  local buffer = vim.api.nvim_create_buf(false, true)
  vim.bo[buffer].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(buffer, 0, -1, false, lines)
  local namespace = vim.api.nvim_create_namespace("rex_client_help")
  for index, line in ipairs(lines) do
    if vim.startswith(line, "# ") then
      vim.api.nvim_buf_set_lines(buffer, index - 1, index, false, { line:sub(3) })
      vim.api.nvim_buf_set_extmark(buffer, namespace, index - 1, 0, { line_hl_group = "Title" })
    end
  end
  vim.bo[buffer].modifiable = false

  local width = math.min(74, vim.o.columns - 4)
  local height = math.min(#lines, vim.o.lines - 6)
  local window = vim.api.nvim_open_win(buffer, true, {
    relative = "editor",
    width = width,
    height = height,
    col = math.floor((vim.o.columns - width) / 2),
    row = math.floor((vim.o.lines - height) / 2) - 1,
    style = "minimal",
    border = "rounded",
    title = " Rex help ",
    footer = " j/k scroll, q close ",
    -- Without this, the autocmds in config/autocmds.lua turn line numbers on in this window.
    noautocmd = true,
  })
  for _, key in ipairs({ "q", "<Esc>" }) do
    vim.keymap.set("n", key, function()
      vim.api.nvim_win_close(window, true)
    end, { buffer = buffer, nowait = true, desc = "Close Rex help" })
  end
end

return M

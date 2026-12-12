-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- Whichkey goodness maps
local map = vim.keymap.set

local function is_quickfix_open()
  return vim.iter(vim.fn.getwininfo()):any(function(wininf)
    return wininf.quickfix == 1 and wininf.loclist == 0
  end)
end

-- vim.keymap.set("n", "<leader>sW", [[:%s/\<<C-r><C-w>\>/<C-r><C-w>/gI<Left><Left><Left>]])

-- Make current file executable
vim.keymap.set(
  "n",
  "<leader>fx",
  "<cmd>!chmod +x %<CR>",
  { silent = true, desc = "Make current file executable" }
)

vim.keymap.set("n", "<leader>qt", function()
  if is_quickfix_open() then
    vim.cmd("cclose")
  else
    vim.cmd("copen")
  end
end, { desc = "Toggle Quickfix list" })

vim.keymap.set("n", "<leader>qo", "<cmd>copen<CR>", { desc = "Quickfix open" })
vim.keymap.set("n", "<leader>qc", "<cmd>cclose<CR>", { desc = "Quickfix close" })

vim.keymap.set("v", "<leader>S", function()
  local start_line = vim.fn.line("v")
  local end_line = vim.fn.line(".")
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end
  vim.cmd(string.format("%d,%dsort", start_line, end_line))
end, { noremap = true, desc = "Sort selected lines" })

-- -- Enclosing/Surrounding character mappings, visually select then double tap the
-- -- character to enclose the selections
-- vim.keymap.set("v", "((", "<ESC>`<i(<ESC>`><right>a)<ESC>`<", { noremap = true })
-- vim.keymap.set("v", "))", "<ESC>`<i(<ESC>`><right>a)<ESC>", { noremap = true })
--
-- vim.api.nvim_set_keymap("v", "{{", "<ESC>`<i{<ESC>`><right>a}<ESC>`<", { noremap = true })
-- vim.api.nvim_set_keymap("v", "}}", "<ESC>`<i{<ESC>`><right>a}<ESC>", { noremap = true })
--
-- vim.api.nvim_set_keymap("v", "[[", "<ESC>`<i[<ESC>`><right>a]<ESC>`<", { noremap = true })
-- vim.api.nvim_set_keymap("v", "]]", "<ESC>`<i[<ESC>`><right>a]<ESC>", { noremap = true })
--
-- vim.api.nvim_set_keymap("v", '""', '<ESC>`<i"<ESC>`><right>a"<ESC>', { noremap = true })
-- vim.api.nvim_set_keymap("v", "''", "<ESC>`<i'<ESC>`><right>a'<ESC>", { noremap = true })
-- vim.api.nvim_set_keymap("v", "``", "<ESC>`<i`<ESC>`><right>a`<ESC>", { noremap = true })
--
-- vim.keymap.set("n", ";;", function()
--   local line = vim.api.nvim_get_current_line()
--   local trimmed = line:gsub("%s+$", "")
--   if trimmed:len() > 0 and string.sub(trimmed, -1) ~= ";" then
--     trimmed = trimmed .. ";"
--   end
--
--   vim.api.nvim_set_current_line(trimmed)
-- end, { noremap = true })
--
-- vim.keymap.set("n", ",,", function()
--   local line = vim.api.nvim_get_current_line()
--   local trimmed = line:gsub("%s+$", "")
--   if trimmed:len() > 0 and string.sub(trimmed, -1) ~= "," then
--     trimmed = trimmed .. ","
--   end
--
--   vim.api.nvim_set_current_line(trimmed)
-- end, { noremap = true })

-- Explicitly copy to system clipboard
vim.api.nvim_set_keymap("v", "<leader>y", '"+y', { noremap = true })
vim.api.nvim_set_keymap("n", "<leader>y", '"+yy', { noremap = true })

-- Explicitly paste from system clipboard
vim.api.nvim_set_keymap("n", "<leader>p", '"+p', { noremap = true })

-- Terminal Normal Mode
-- Add CTRL-K/J for up/down movement. This is mostly for UI selectors that use a terminal mode selector
vim.api.nvim_set_keymap("t", "<C-k>", "<C-p>", { noremap = true })
vim.api.nvim_set_keymap("t", "<C-j>", "<C-n>", { noremap = true })

vim.keymap.set("n", "c-]", function()
  vim.lsp.buf.definition()
end, { noremap = true })

-- buffers
-- vim.keymap.del("n", "[b")
-- vim.keymap.del("n", "]b")

-- Move Lines, remove these
vim.keymap.del("n", "<A-j>")
vim.keymap.del("n", "<A-k>")
vim.keymap.del("i", "<A-j>")
vim.keymap.del("i", "<A-k>")

-- save file
vim.keymap.del({ "i", "x", "n", "s" }, "<C-s>")
--
-- new file
vim.keymap.del("n", "<leader>fn")

-- quit
vim.keymap.del("n", "<leader>qq")

-- LazyVim's <C-l> window nav shadows nvim's CTRL-L-default, which clears multicursors
local multicursor_ns = vim.api.nvim_create_namespace("nvim.multicursor")
vim.keymap.set("n", "<C-l>", function()
  if #vim.api.nvim_buf_get_extmarks(0, multicursor_ns, 0, -1, { limit = 1 }) > 0 then
    return "<Cmd>nohlsearch|diffupdate|call nvim_buf_clear_namespace(0, "
      .. multicursor_ns
      .. ", 0, -1)|normal! <C-L><CR>"
  end
  return "<C-w>l"
end, { expr = true, remap = true, desc = "Clear multicursors, else go to right window" })

-- REMAPS --
-- ALT is used by my WM, so we remap things that use ALT that are useful
vim.keymap.del("v", "<A-j>")
vim.keymap.del("v", "<A-k>")

-- Various iterations of moving Visual stuff up/down and working with snippets and cmp as desired
-- vim.keymap.set("v", "<C-j>", ":m '>+1<cr>gv=gv", { desc = "Move down" })
-- vim.keymap.set("v", "<C-k>", ":m '<-2<cr>gv=gv", { desc = "Move up" })
-- map("v", "<C-j>", ":m '>+1<cr>gv=gv", { desc = "Move down" })
-- map("v", "<C-k>", ":m '<-2<cr>gv=gv", { desc = "Move up" })

local blink_cmp = require("blink.cmp")
map("v", "<C-j>", function()
  if blink_cmp.is_visible() then
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-j>", true, true, true), "m", true)
  else
    vim.api.nvim_feedkeys(
      vim.api.nvim_replace_termcodes(":m '>+1<cr>gv=gv", true, true, true),
      "m",
      true
    )
  end
end, { desc = "Move Visual down" })

map("v", "<C-k>", function()
  if blink_cmp.is_visible() then
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-k>", true, true, true), "m", true)
  else
    vim.api.nvim_feedkeys(
      vim.api.nvim_replace_termcodes(":m '<-2<cr>gv=gv", true, true, true),
      "m",
      true
    )
  end
end, { desc = "Move Visual up" })

-- Resolve every diff hunk in one direction. Works in a CodeDiff view and in plain diff mode
-- (git difftool/mergetool, :diffsplit). See lua/diff_all.lua.
-- AIDEV-NOTE: mapped here, not on codediff.nvim's `keys`, so a difftool session never loads it.
vim.keymap.set("n", "<leader>DP", function()
  require("diff_all").all("put")
end, { desc = "Diff put ALL (current → other)" })

vim.keymap.set("n", "<leader>DG", function()
  require("diff_all").all("get")
end, { desc = "Diff get ALL (other → current)" })

vim.keymap.set("n", "<leader><esc>", function()
  vim.cmd("noh")
  require("trouble").close()
  -- vim.diagnostic.hide()
  -- vim.diagnostic.reset()
end, { noremap = true, desc = "Escape and clear hlsearch" })

vim.keymap.set(
  "n",
  "<leader>qr",
  [[<cmd>restart lua vim.notify('Restarted session', 'info'); require('persistence').load({last = true}); vim.cmd('edit %')<CR>]],
  { noremap = true, desc = "Restart and load session" }
)

vim.keymap.set(
  "n",
  "<leader>qR",
  "<cmd>restart lua vim.notify('Restarted', 'warn')<CR>",
  { noremap = true, desc = "Restart" }
)

local M = {}

local PREFIX = "\2"
-- Your global terminal maps and LazyVim's turn these into something else.
local PASS_THROUGH = { "<C-j>", "<C-k>", "<C-/>", "<C-_>" }

local function move(command)
  return function()
    local was_typing = vim.fn.mode() == "t"
    vim.cmd(command)
    if was_typing and vim.b.rex_block then
      vim.cmd.startinsert()
    end
  end
end

local function rex(action)
  return function()
    require("rex_client")[action]()
  end
end

local ACTIONS = {
  c = rex("new_tab"),
  n = move("tabnext"),
  p = move("tabprevious"),
  v = rex("split_right"),
  ["-"] = rex("split_below"),
  h = move("wincmd h"),
  j = move("wincmd j"),
  k = move("wincmd k"),
  l = move("wincmd l"),
  z = rex("zoom"),
  x = rex("end_program"),
  b = rex("toggle_agents"),
  H = rex("previous_session"),
  L = rex("next_session"),
  ["?"] = function()
    require("rex_client.help").open()
  end,
}

function M.attach(buffer, type_text)
  for _, key in ipairs(PASS_THROUGH) do
    vim.keymap.set("t", key, key, { buffer = buffer, nowait = true })
  end
  vim.keymap.set({ "n", "t" }, "<C-b>", function()
    -- A plain mapping such as <C-b>v would give up after 'timeoutlen'.
    local ok, key = pcall(vim.fn.getcharstr)
    if not ok then
      return
    end
    if key == PREFIX then
      type_text(PREFIX)
    elseif key:match("^[1-9]$") then
      if tonumber(key) <= #vim.api.nvim_list_tabpages() then
        move("tabnext " .. key)()
      end
    elseif ACTIONS[key] then
      ACTIONS[key]()
    end
  end, { buffer = buffer, nowait = true, desc = "Rex prefix" })
end

return M

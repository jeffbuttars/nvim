local config = require("blade-runner.config")
local util = require("blade-runner.util")

local palette = {
  bg = "#EEF1F6",
  bg_dark = "#E3E8EF",
  bg_elevated = "#E6EBF2",
  bg_highlight = "#E2E8F0",
  border = "#B8C2CE",
  border_subtle = "#CDD5DF",
  indent = "#D5DCE5",

  fg = "#1A2233",
  fg_muted = "#5A6878",
  fg_dim = "#6E7884",
  fg_disabled = "#98A0A8",
  gutter = "#A0A8B4",
  white = "#FFFFFF",

  teal = "#007662",
  pink = "#D0215F",
  coral = "#C2441F",
  red = "#D31F3A",
  gold = "#A35A00",
  cream = "#5E7000",
  yellow = "#7F6600",
  blue = "#1E62CC",
  ice = "#2C6A90",

  cursor = "#E0185E",
  selection = "#BCCDEA",
  selection_solid = "#2563C8",
  accent = "#00876F",
  link = "#C21F58",
  amber = "#A86C00",
  crimson = "#C2003A",

  error = "#CC0030",
  warning = "#BF3A06",
  info = "#3A6CA4",
  hint = "#5A6878",

  diff_add_bg = "#CEE3E4",
  diff_del_bg = "#E7CDDA",
  diff_change_bg = "#E5E0D7",
  diff_word_add_bg = "#BADAD8",
  diff_word_del_bg = "#E3B5C7",
  diag_error_bg = "#EAD7E0",
  diag_warn_bg = "#E9DDDC",
  diag_info_bg = "#DAE2ED",
  diag_hint_bg = "#E6EBF2",
  search_bg = "#D2D7DE",
  search_active_bg = "#2563C8",
  doc_read_bg = "#D0E4E5",
  doc_write_bg = "#E8D7E2",
  match_paren_bg = "#C4D4EE",
  inline_code_bg = "#D4E5E7",
  heading_bg = "#DDEAEC",
  regex_bg = "#E5E6E1",
}

palette.rainbow = {
  palette.blue,
  palette.gold,
  palette.yellow,
  palette.red,
  palette.teal,
  palette.cream,
}

palette.ansi = {
  [0] = "#D5DCE5",
  [1] = "#C2003A",
  [2] = "#00876F",
  [3] = "#A35A00",
  [4] = "#1E62CC",
  [5] = "#D0215F",
  [6] = "#007A8A",
  [7] = palette.fg,
  [8] = palette.fg_dim,
  [9] = palette.coral,
  [10] = palette.teal,
  [11] = palette.yellow,
  [12] = "#2C7FD8",
  [13] = palette.pink,
  [14] = "#00899A",
  [15] = "#0A0F18",
}

local features = {
  rainbow_brackets = "blade-runner.features.rainbow",
  sql_strings = "blade-runner.features.sql_strings",
}
-- keyword_balance matches tokens against the dark palette's pink, so it can't work here
local keyword_balance = "blade-runner.features.keyword_balance"

if vim.g.colors_name then
  vim.cmd("hi clear")
end
if vim.fn.exists("syntax_on") == 1 then
  vim.cmd("syntax reset")
end

vim.o.background = "light"
vim.g.colors_name = "blade-runner-light"

for name, spec in pairs(require("blade-runner.groups").build(palette, config.options)) do
  if not spec.link then
    if spec.fg and not spec.ctermfg then
      spec.ctermfg = util.hex_to_cterm(spec.fg)
    elseif spec.sp and not spec.ctermfg then
      spec.ctermfg = util.hex_to_cterm(spec.sp)
    end
    if spec.bg and not spec.ctermbg then
      spec.ctermbg = util.hex_to_cterm(spec.bg)
    end
    if spec.undercurl and not spec.cterm then
      spec.cterm = { underline = true }
    end
  end
  vim.api.nvim_set_hl(0, name, spec)
end

if config.options.terminal_colors then
  for i = 0, 15 do
    vim.g["terminal_color_" .. i] = palette.ansi[i]
  end
end

for option, module in pairs(features) do
  if config.options[option] then
    require(module).enable()
  elseif package.loaded[module] then
    package.loaded[module].disable()
  end
end
if package.loaded[keyword_balance] then
  package.loaded[keyword_balance].disable()
end

-- The dark scheme's own lifecycle autocmd would disable our features once ColorScheme fires
pcall(vim.api.nvim_clear_autocmds, { group = "BladeRunnerLifecycle" })
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("BladeRunnerLightLifecycle", { clear = true }),
  callback = function()
    if vim.g.colors_name == "blade-runner-light" then
      return
    end
    if vim.g.colors_name ~= "blade-runner" then
      for _, module in pairs(features) do
        if package.loaded[module] then
          package.loaded[module].disable()
        end
      end
    end
    return true
  end,
})

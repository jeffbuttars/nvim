vim.g.color_light = "catppuccin-latte"
-- vim.g.color_dark = "catppuccin-mocha"
-- vim.g.color_dark = "thorn"
-- vim.cmd.colorscheme("kintsugi-dark") -- or "kintsugi-flared"
-- vim.g.color_dark = "catppuccin-nvim"
vim.g.color_dark = "onedark"
-- vim.g.color_dark = "blade-runner"

return {
  { "roobert/tailwindcss-colorizer-cmp.nvim", config = true, lazy = true, enabled = false },

  {
    "alibi85/blade-runner.nvim",
    lazy = false,
    priority = 1000,
    opts = {
      rainbow_brackets = false, -- Tree-sitter bracket colors
      sql_strings = true, -- bold SQL keywords inside strings
      transparent = false, -- keep false if using Ghostty bloom shader (#141A28 check)
      terminal_colors = true, -- set vim.g.terminal_color_0..15
      on_highlights = nil, -- function(highlights, palette) end
    },
    config = function(_, opts)
      require("blade-runner").setup(opts)
      -- vim.cmd.colorscheme("blade-runner")
    end,
  },

  { "rose-pine/neovim", name = "rose-pine" },
  {
    "jpwol/thorn.nvim",
    opts = {
      -- background = "warm",
      background = "cold",

      -- 'light' or 'dark' - theme defaults to vim.o.background if unset
      -- theme = "dark"
      -- theme = "light"
    },
  },
  {
    "folke/tokyonight.nvim",
    -- lazy = false,
    -- priority = 1000,
    opts = {
      transparent = true,
      styles = {
        sidebars = "transparent",
        floats = "transparent",
      },
    },
  },

  { "craftzdog/solarized-osaka.nvim" },
  {
    "LazyVim/LazyVim",
    opts = {
      -- colorscheme = vim.g.color_light,
      colorscheme = vim.g.color_dark,
    },
  },
  {
    "nvim-zh/colorful-winsep.nvim",
    config = true,
    event = { "WinNew" },
  },
  {
    "sainnhe/everforest",
    config = function()
      vim.g.everforest_background = "hard"
      -- vim.g.everforest_background = "soft"
      -- vim.g.everforest_background = "medium"

      -- choose light mode or dark mode
      -- -- vim.opt.background = "dark"
      -- -- vim.opt.background = "light"
    end,
  },
  {
    "navarasu/onedark.nvim",
  },
  {
    "projekt0n/github-nvim-theme",
  },
  {
    "RRethy/base16-nvim",
  },
  {

    "nvim-mini/mini.hipatterns",
    opts = {
      -- Table with highlighters (see |MiniHipatterns.config| for more details).
      -- Nothing is defined by default. Add manually for visible effect.
      highlighters = {
        hyprcolorhex = {
          pattern = "()rgba?%(%x%x%x%x%x%x%x?%x?%)()",
          group = function(_, _, data)
            local match = data.full_match
            -- Extract the first 6 hex values, ignore any beyond that (alpha channel)
            local hex = match:match(".*%((%x%x%x%x%x%x).*%)")

            return require("mini.hipatterns").compute_hex_color_group("#" .. hex)
          end,
        },
      },
    },
  },
}

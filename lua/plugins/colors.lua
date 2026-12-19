-- vim.g.color_dark = "catppuccin-mocha"
-- vim.g.color_dark = "thorn"
-- vim.g.color_dark = "catppuccin-nvim"
-- TERM_PROGRAM is overwritten by multiplexers (tmux, herdr); GHOSTTY_RESOURCES_DIR is inherited
local is_ghostty = vim.env.GHOSTTY_RESOURCES_DIR ~= nil or vim.env.TERM_PROGRAM == "ghostty"
-- vim.g.color_light = is_ghostty and "blade-runner-light" or "rose-pine-dawn"
vim.g.color_light = "rose-pine-dawn"
vim.g.color_dark = is_ghostty and "blade-runner" or "onedark"

local portal_target = {
  "--session",
  "--dest",
  "org.freedesktop.portal.Desktop",
  "--object-path",
  "/org/freedesktop/portal/desktop",
}

local function has_session_bus()
  return vim.fn.executable("gdbus") == 1 and vim.env.DBUS_SESSION_BUS_ADDRESS ~= nil
end

-- Portal color-scheme values: 0 = no preference, 1 = prefer dark, 2 = prefer light
local function apply_system_color_scheme(color_scheme_value)
  local is_light = color_scheme_value == 2
  vim.o.background = is_light and "light" or "dark"
  vim.cmd.colorscheme(is_light and vim.g.color_light or vim.g.color_dark)
end

local dms_mode_to_color_scheme = { light = 2, dark = 1 }

local function read_dms_color_scheme()
  if vim.fn.executable("dms") == 0 then
    return nil
  end
  local result = vim
    .system({ "dms", "ipc", "call", "theme", "getMode" }, { text = true })
    :wait(1000)
  if result.code ~= 0 then
    return nil
  end
  return dms_mode_to_color_scheme[vim.trim(result.stdout)]
end

local dms_state_dir =
  vim.fs.joinpath(vim.env.XDG_STATE_HOME or vim.fs.normalize("~/.local/state"), "DankMaterialShell")

local function follow_dms_color_scheme()
  local watcher, create_error = vim.uv.new_fs_event()
  if not watcher then
    vim.notify("Watching DMS theme failed: " .. create_error, vim.log.levels.WARN)
    return
  end
  local _, start_error = watcher:start(
    dms_state_dir,
    {},
    vim.schedule_wrap(function(watch_error, filename)
      if watch_error then
        vim.notify("Watching DMS theme failed: " .. watch_error, vim.log.levels.WARN)
        return
      end
      if filename ~= "session.json" then
        return
      end
      local dms_color_scheme = read_dms_color_scheme()
      if dms_color_scheme and (dms_color_scheme == 2) ~= (vim.o.background == "light") then
        apply_system_color_scheme(dms_color_scheme)
      end
    end)
  )
  if start_error then
    vim.notify("Watching DMS theme failed: " .. start_error, vim.log.levels.WARN)
  end
end

local function read_system_color_scheme()
  if not has_session_bus() then
    return 0
  end
  local command = vim.list_extend({ "gdbus", "call" }, portal_target)
  vim.list_extend(command, {
    "--method",
    "org.freedesktop.portal.Settings.ReadOne",
    "org.freedesktop.appearance",
    "color-scheme",
  })
  local result = vim.system(command, { text = true }):wait(1000)
  if result.code ~= 0 then
    vim.notify("Reading system color scheme failed: " .. (result.stderr or ""), vim.log.levels.WARN)
    return 0
  end
  return tonumber(result.stdout:match("uint32 (%d+)")) or 0
end

local function follow_system_color_scheme()
  if not has_session_bus() then
    return
  end
  local command = vim.list_extend({ "gdbus", "monitor" }, portal_target)
  local partial_line = ""
  vim.fn.jobstart(command, {
    on_stdout = function(_, lines)
      lines[1] = partial_line .. lines[1]
      partial_line = table.remove(lines)
      for _, line in ipairs(lines) do
        local value = line:match("'org%.freedesktop%.appearance', 'color%-scheme', <uint32 (%d+)>")
        if value then
          vim.schedule(function()
            apply_system_color_scheme(tonumber(value))
          end)
        end
      end
    end,
  })
end

return {
  { "roobert/tailwindcss-colorizer-cmp.nvim", config = true, lazy = true, enabled = false },

  {
    "alibi85/blade-runner.nvim",
    cond = is_ghostty,
    lazy = true,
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
      colorscheme = function()
        local dms_color_scheme = read_dms_color_scheme()
        if dms_color_scheme then
          apply_system_color_scheme(dms_color_scheme)
          follow_dms_color_scheme()
          return
        end
        apply_system_color_scheme(read_system_color_scheme())
        follow_system_color_scheme()
      end,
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

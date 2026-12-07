local nes = require("sidekick.nes")

local nes_toggle_maybe_update = function()
  nes.toggle()

  if nes.enabled then
    nes.update()
  end
end

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function()
    -- vim.keymap.set("i", "<c-j>", function()
    --   if not vim.lsp.inline_completion.get() then
    --     return "<c-j>"
    --   end
    -- end, { expr = true, desc = "Accept the current inline completion" })
    --
    vim.keymap.set("i", "<C-n>", function()
      vim.lsp.inline_completion.select({ count = 1 })
    end, { expr = true, desc = "Next Suggestion" })

    vim.keymap.set("i", "<C-p>", function()
      vim.lsp.inline_completion.select({ count = -1 })
    end, { expr = true, desc = "Previous Suggestion" })
  end,
})

return {
  {
    "jcarlos7121/herdr-sidekick-agents.nvim",
    cond = vim.env.HERDR_ENV == "1", -- only inside herdr
    main = "herdr-sidekick-agents",
    opts = {},
  },
  {
    "folke/sidekick.nvim",
    opts = {
      -- add any options here
      nes = {
        enabled = true,
        diff = {
          -- inline = "words",
          show = "always",
          inline = "chars",
        },
        -- debounce = 10,
      },
      cli = {
        win = {
          -- layout = "float",
          layout = "right",
          split = {
            width = 0.5,
          },
          float = {
            width = 0.9,
            height = 0.9,
          },
        },
      },
    },
    keys = {
      {
        "<leader>an",
        function()
          nes_toggle_maybe_update()
          vim.print("Sidekick NES " .. (nes.enabled and "Enabled" or "Disabled"))
        end,
        mode = { "n" },
        expr = true,
        desc = "NES toggle",
      },
      {
        "<leader>au",
        function()
          nes.update()
          --     local enabled = nes.enabled
          --     local timer = vim.loop.new_timer()
          --
          --     nes.enable(true)
          --     nes.setup()
          --     nes.update()
          --
          --     if not enabled then
          --       timer:start(
          --         5000,
          --         0,
          --         vim.schedule_wrap(function()
          --           vim.print("Sidekick NES Disabling")
          --           nes.disable()
          --         end)
          --       )
          --     end
        end,
        mode = { "n" },
        expr = true,
        desc = "NES Update",
      },
      --
      --     -- {
      --     --   "<leader>aN",
      --     --   function()
      --     --     require("sidekick.nes").disable()
      --     --     vim.print("Sidekick NES Disabled")
      --     --   end,
      --     --   mode = { "n" },
      --     --   expr = true,
      --     --   desc = "NES Disable",
      --     -- },
      --     -- {
      --     --   "<c-tab>",
      --     --   function()
      --     --     require("sidekick.cli").nes_jump_or_apply()
      --     --   end,
      --     --   desc = "NES Jump or apply",
      --     -- },
      --     -- {
      --     --   "<leader>aa",
      --     --   function()
      --     --     require("sidekick.cli").toggle({ filter = { installed = true } })
      --     --   end,
      --     --   desc = "Sidekick Toggle CLI",
      --     -- },
      {
        "<leader>ac",
        function()
          require("sidekick.cli").toggle({ name = "claude", focus = true })
        end,
        desc = "Sidekick Toggle Claude",
      },
      {
        "<leader>aR",
        function()
          require("sidekick.cli").send({ name = "claude", msg = "/pr-review-diff" })
        end,
        desc = "Sidekick PR Review",
      },
      {
        "<leader>aS",
        function()
          require("sidekick.cli").send({ name = "claude", msg = "/pr-sum-desc" })
        end,
        desc = "Sidekick PR Summary",
      },
      --     -- {
      --     --   "<leader>aw",
      --     --   function()
      --     --     require("sidekick.cli").toggle({ name = "claude", focus = true, layout = "float" })
      --     --   end,
      --     --   desc = "Sidekick Toggle Floating",
      --     -- },
      --     {
      --       "<leader>ao",
      --       function()
      --         require("sidekick.cli").toggle({ name = "opencode", focus = true })
      --       end,
      --       desc = "Sidekick Toggle OpenCode",
      --     },
    },
  },
  -- {
  --   "coder/claudecode.nvim",
  --   dependencies = { "folke/snacks.nvim" },
  --   config = true,
  --   opts = {
  --     terminal = {
  --       split_side = "right",
  --       split_width_percentage = 0.5,
  --     },
  --   },
  --
  --   -- `cmd` lets lazy.nvim create command stubs that load the plugin on first use,
  --   -- so `:ClaudeCode` and friends work on a fresh start. Without it, a keys-only
  --   -- spec defers loading until a <leader>a* mapping is pressed and the commands
  --   -- would not exist yet.
  --   cmd = {
  --     "ClaudeCode",
  --     "ClaudeCodeFocus",
  --     "ClaudeCodeSelectModel",
  --     "ClaudeCodeAdd",
  --     "ClaudeCodeSend",
  --     "ClaudeCodeTreeAdd",
  --     "ClaudeCodeStatus",
  --     "ClaudeCodeStart",
  --     "ClaudeCodeStop",
  --     "ClaudeCodeOpen",
  --     "ClaudeCodeClose",
  --     "ClaudeCodeDiffAccept",
  --     "ClaudeCodeDiffDeny",
  --     "ClaudeCodeCloseAllDiffs",
  --   },
  --   keys = {
  --     -- { "<leader>a", nil, desc = "AI/Claude Code" },
  --     { "<leader>aCc", "<cmd>ClaudeCode<cr>", desc = "Toggle Claude" },
  --     { "<leader>aCf", "<cmd>ClaudeCodeFocus<cr>", desc = "Focus Claude" },
  --     { "<leader>af", "<cmd>ClaudeCodeFocus<cr>", desc = "Focus Claude" },
  --     { "<leader>aCr", "<cmd>ClaudeCode --resume<cr>", desc = "Resume Claude" },
  --     { "<leader>aCC", "<cmd>ClaudeCode --continue<cr>", desc = "Continue Claude" },
  --     { "<leader>aCm", "<cmd>ClaudeCodeSelectModel<cr>", desc = "Select Claude model" },
  --     { "<leader>aCb", "<cmd>ClaudeCodeAdd %<cr>", desc = "Add current buffer" },
  --     { "<leader>aCs", "<cmd>ClaudeCodeSend<cr>", mode = "v", desc = "Send to Claude" },
  --     {
  --       "<leader>aCs",
  --       "<cmd>ClaudeCodeTreeAdd<cr>",
  --       desc = "Add file",
  --       ft = { "NvimTree", "neo-tree", "oil", "minifiles", "netrw", "snacks_picker_list" },
  --     },
  --     -- Diff management
  --     { "<leader>aa", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept diff" },
  --     { "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Deny diff" },
  --   },
  -- },
  -- {
  --   -- disable the auto complete in favor of Supermaven
  --   "zbirenbaum/copilot.lua",
  --   cmd = "Copilot",
  --   build = ":Copilot auth",
  --   event = "BufReadPost",
  --   opts = {
  --     suggestion = {
  --       enabled = false,
  --       auto_trigger = true,
  --     },
  --     panel = {
  --       enabled = true,
  --     },
  --   },
  -- },
  {
    "ThePrimeagen/99",
    dependencies = { "saghen/blink.compat", version = "2.*" },
    config = function()
      local _99 = require("99")

      -- For logging that is to a file if you wish to trace through requests
      -- for reporting bugs, i would not rely on this, but instead the provided
      -- logging mechanisms within 99.  This is for more debugging purposes
      local cwd = vim.uv.cwd()
      local basename = vim.fs.basename(cwd)
      _99.setup({
        provider = _99.Providers.ClaudeCodeProvider, -- default: OpenCodeProvider
        logger = {
          level = _99.DEBUG,
          path = "/tmp/" .. basename .. ".99.debug",
          print_on_error = true,
        },
        -- When setting this to something that is not inside the CWD tools
        -- such as claude code or opencode will have permission issues
        -- and generation will fail refer to tool documentation to resolve
        -- https://opencode.ai/docs/permissions/#external-directories
        -- https://code.claude.com/docs/en/permissions#read-and-edit
        tmp_dir = "./tmp",

        --- Completions: #rules and @files in the prompt buffer
        completion = {
          -- I am going to disable these until i understand the
          -- problem better.  Inside of cursor rules there is also
          -- application rules, which means i need to apply these
          -- differently
          -- cursor_rules = "<custom path to cursor rules>"

          --- A list of folders where you have your own SKILL.md
          --- Expected format:
          --- /path/to/dir/<skill_name>/SKILL.md
          ---
          --- Example:
          --- Input Path:
          --- "scratch/custom_rules/"
          ---
          --- Output Rules:
          --- {path = "scratch/custom_rules/vim/SKILL.md", name = "vim"},
          --- ... the other rules in that dir ...
          ---
          custom_rules = {
            "scratch/custom_rules/",
          },

          --- Configure @file completion (all fields optional, sensible defaults)
          -- files = {
          -- enabled = true,
          -- max_file_size = 102400,     -- bytes, skip files larger than this
          -- max_files = 5000,            -- cap on total discovered files
          -- exclude = { ".env", ".env.*", "node_modules", ".git", ... },
          -- },

          --- What autocomplete you use.
          -- source = "cmp" | "blink",
          source = "blink",
        },

        --- WARNING: if you change cwd then this is likely broken
        --- ill likely fix this in a later change
        ---
        --- md_files is a list of files to look for and auto add based on the location
        --- of the originating request.  That means if you are at /foo/bar/baz.lua
        --- the system will automagically look for:
        --- /foo/bar/AGENT.md
        --- /foo/AGENT.md
        --- assuming that /foo is project root (based on cwd)
        md_files = {
          "CLAUDE.md",
          "AGENT.md",
        },
      })

      -- take extra note that i have visual selection only in v mode
      -- technically whatever your last visual selection is, will be used
      -- so i have this set to visual mode so i dont screw up and use an
      -- old visual selection
      --
      -- likely ill add a mode check and assert on required visual mode
      -- so just prepare for it now
      vim.keymap.set("v", "<leader>9v", function()
        _99.visual()
      end)

      --- if you have a request you dont want to make any changes, just cancel it
      vim.keymap.set("n", "<leader>9x", function()
        _99.stop_all_requests()
      end)

      vim.keymap.set("n", "<leader>9s", function()
        _99.search()
      end)
    end,
  },
}
